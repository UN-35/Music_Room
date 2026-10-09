import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Inject,
  Injectable,
  UnauthorizedException,
} from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { InjectRepository } from "@nestjs/typeorm";
import { DataSource, type Repository } from "typeorm";

import { AuditService } from "../../audit/audit.service";
import { AUDIT_ACTIONS } from "../../audit/audit-actions";
import type { ClientMetadata } from "../../common/request/client-metadata";
import { AuthEmailService } from "../../notifications/auth-email.service";
import { AccountStatus, ExternalIdentityProvider } from "../auth.constants";
import {
  GoogleAuthIntent,
  type AuthTokensDto,
  type RegistrationResponseDto,
  type UserIdentityDto,
} from "../dto/auth.dto";
import { ExternalIdentityEntity } from "../entities/external-identity.entity";
import { PasswordCredentialEntity } from "../entities/password-credential.entity";
import { PasswordResetTokenEntity } from "../entities/password-reset-token.entity";
import { RegistrationAttemptEntity } from "../entities/registration-attempt.entity";
import { UserEntity } from "../entities/user.entity";
import type { AuthPrincipal } from "../guards/auth-principal";
import {
  GOOGLE_IDENTITY_VERIFIER,
  type GoogleIdentityVerifier,
} from "../google/google-identity-verifier";
import { OpaqueTokenService } from "./opaque-token.service";
import { PasswordHasherService } from "./password-hasher.service";
import { RateLimitService } from "./rate-limit.service";
import { SessionService } from "./session.service";

const GENERIC_EMAIL_MESSAGE =
  "If the account can be processed, an email will be sent.";

@Injectable()
export class AuthService {
  private readonly verificationTtlSeconds: number;
  private readonly resetTtlSeconds: number;
  private readonly recentAuthWindowSeconds: number;

  constructor(
    private readonly dataSource: DataSource,
    private readonly passwords: PasswordHasherService,
    private readonly opaqueTokens: OpaqueTokenService,
    private readonly sessions: SessionService,
    private readonly email: AuthEmailService,
    private readonly audit: AuditService,
    private readonly rateLimits: RateLimitService,
    @Inject(GOOGLE_IDENTITY_VERIFIER)
    private readonly google: GoogleIdentityVerifier,
    config: ConfigService,
    @InjectRepository(UserEntity)
    private readonly users: Repository<UserEntity>,
  ) {
    this.verificationTtlSeconds = config.getOrThrow<number>(
      "VERIFICATION_TOKEN_TTL_SECONDS",
    );
    this.resetTtlSeconds = config.getOrThrow<number>(
      "PASSWORD_RESET_TOKEN_TTL_SECONDS",
    );
    this.recentAuthWindowSeconds = config.getOrThrow<number>(
      "RECENT_AUTH_WINDOW_SECONDS",
    );
  }

  async register(
    email: string,
    password: string,
    client: ClientMetadata,
  ): Promise<RegistrationResponseDto> {
    const normalized = this.normalizeEmail(email);
    await this.rateLimits.consume({
      scope: "register",
      subject: `${client.ipAddress}:${normalized}`,
      limit: 5,
      windowSeconds: 3_600,
    });
    const passwordHash = await this.passwords.hash(password);
    let delivery: { email: string; token: string; proof: string } | null;

    const persistRegistration = async (): Promise<{
      email: string;
      token: string;
      proof: string;
    } | null> =>
      this.dataSource.transaction(async (manager) => {
        const existing = await manager.getRepository(UserEntity).findOneBy({
          emailNormalized: normalized,
        });
        if (existing?.emailVerifiedAt) return null;
        const proof = this.opaqueTokens.issueAction(
          this.verificationTtlSeconds,
        );
        const verification = this.opaqueTokens.issueAction(
          this.verificationTtlSeconds,
        );
        const attemptRepository = manager.getRepository(
          RegistrationAttemptEntity,
        );
        const attempt = await attemptRepository.save(
          attemptRepository.create({
            id: proof.id,
            email: email.trim(),
            emailNormalized: normalized,
            passwordHash,
            proofHash: proof.hash,
            verificationTokenId: verification.id,
            verificationTokenHash: verification.hash,
            expiresAt: verification.expiresAt,
            consumedAt: null,
          }),
        );
        await this.audit.record({
          actorUserId: existing?.id ?? null,
          action: AUDIT_ACTIONS.AuthRegister,
          outcome: "success",
          client,
          manager,
        });
        return {
          email: attempt.email,
          token: verification.raw,
          proof: proof.raw,
        };
      });

    try {
      delivery = await persistRegistration();
    } catch (error: unknown) {
      // A concurrent insert can win the unique email race. Retry against the
      // now-existing row so the losing request is handled by the same locked
      // replacement path instead of leaving an ambiguous credential behind.
      if (!this.isUniqueViolation(error)) throw error;
      delivery = await persistRegistration();
    }

    if (!delivery) {
      return {
        message: GENERIC_EMAIL_MESSAGE,
        registrationProof: this.opaqueTokens.issueAction(
          this.verificationTtlSeconds,
        ).raw,
      };
    }
    await this.sendVerificationSafely(delivery);
    return {
      message: GENERIC_EMAIL_MESSAGE,
      registrationProof: delivery.proof,
    };
  }

  async verifyEmail(
    rawToken: string,
    rawProof: string,
    client: ClientMetadata,
  ): Promise<string> {
    const tokenId = this.opaqueTokens.parseId(rawToken);
    const proofId = this.opaqueTokens.parseId(rawProof);
    if (!tokenId || !proofId) throw this.invalidActionToken();

    const user = await this.dataSource
      .transaction(async (manager) => {
        const attempt = await manager
          .getRepository(RegistrationAttemptEntity)
          .createQueryBuilder("token")
          .setLock("pessimistic_write")
          .where(
            "token.verification_token_id = :tokenId AND token.id = :proofId",
            { tokenId, proofId },
          )
          .getOne();
        if (
          !attempt ||
          attempt.consumedAt ||
          attempt.expiresAt <= new Date() ||
          !this.opaqueTokens.matchesAction(
            rawToken,
            attempt.verificationTokenHash,
          ) ||
          !this.opaqueTokens.matchesAction(rawProof, attempt.proofHash)
        ) {
          throw this.invalidActionToken();
        }
        const existing = await manager.getRepository(UserEntity).findOneBy({
          emailNormalized: attempt.emailNormalized,
        });
        if (existing) {
          attempt.consumedAt = new Date();
          await manager.getRepository(RegistrationAttemptEntity).save(attempt);
          throw this.invalidActionToken();
        }
        const userRepository = manager.getRepository(UserEntity);
        const user = await userRepository.save(
          userRepository.create({
            email: attempt.email,
            emailNormalized: attempt.emailNormalized,
            status: AccountStatus.Active,
            emailVerifiedAt: new Date(),
          }),
        );
        await manager.getRepository(PasswordCredentialEntity).save(
          manager.getRepository(PasswordCredentialEntity).create({
            userId: user.id,
            passwordHash: attempt.passwordHash,
            passwordChangedAt: new Date(),
          }),
        );
        const now = new Date();
        attempt.consumedAt = now;
        await manager.getRepository(RegistrationAttemptEntity).save(attempt);
        await manager
          .getRepository(RegistrationAttemptEntity)
          .createQueryBuilder()
          .update()
          .set({ consumedAt: now })
          .where(
            "email_normalized = :email AND id <> :attemptId AND consumed_at IS NULL",
            { email: attempt.emailNormalized, attemptId: attempt.id },
          )
          .execute();
        await this.audit.record({
          actorUserId: user.id,
          action: AUDIT_ACTIONS.AuthEmailVerify,
          outcome: "success",
          client,
          manager,
        });
        return user;
      })
      .catch((error: unknown) => {
        if (this.isUniqueViolation(error)) throw this.invalidActionToken();
        throw error;
      });
    return `Email verified for ${user.email}. You may return to Music Room.`;
  }

  async resendVerification(
    email: string,
    rawProof: string,
    client: ClientMetadata,
  ): Promise<string> {
    const normalized = this.normalizeEmail(email);
    await this.rateLimits.consume({
      scope: "verification-resend",
      subject: `${client.ipAddress}:${normalized}`,
      limit: 3,
      windowSeconds: 900,
    });
    const delivery = await this.dataSource.transaction(async (manager) => {
      const proofId = this.opaqueTokens.parseId(rawProof);
      if (!proofId) return null;
      const attempt = await manager
        .getRepository(RegistrationAttemptEntity)
        .createQueryBuilder("attempt")
        .setLock("pessimistic_write")
        .where("attempt.id = :proofId AND attempt.email_normalized = :email", {
          proofId,
          email: normalized,
        })
        .getOne();
      if (
        !attempt ||
        attempt.consumedAt ||
        attempt.expiresAt <= new Date() ||
        !this.opaqueTokens.matchesAction(rawProof, attempt.proofHash)
      ) {
        return null;
      }
      const verification = this.opaqueTokens.issueAction(
        this.verificationTtlSeconds,
      );
      attempt.verificationTokenId = verification.id;
      attempt.verificationTokenHash = verification.hash;
      attempt.expiresAt = verification.expiresAt;
      await manager.getRepository(RegistrationAttemptEntity).save(attempt);
      await this.audit.record({
        action: AUDIT_ACTIONS.AuthVerificationResend,
        outcome: "accepted",
        client,
        manager,
      });
      return {
        email: attempt.email,
        token: verification.raw,
        proof: rawProof,
      };
    });
    if (delivery) await this.sendVerificationSafely(delivery);
    return GENERIC_EMAIL_MESSAGE;
  }

  async login(
    email: string,
    password: string,
    client: ClientMetadata,
  ): Promise<AuthTokensDto> {
    const normalized = this.normalizeEmail(email);
    await this.rateLimits.consume({
      scope: "login",
      subject: `${client.ipAddress}:${normalized}`,
      limit: 5,
      windowSeconds: 60,
    });
    const user = await this.users.findOneBy({ emailNormalized: normalized });
    const credential = user
      ? await this.dataSource.manager
          .getRepository(PasswordCredentialEntity)
          .findOneBy({ userId: user.id })
      : null;
    const matches = await this.passwords.verify(
      credential?.passwordHash ?? null,
      password,
    );
    if (!matches || !user || user.status !== AccountStatus.Active) {
      await this.audit.record({
        action: AUDIT_ACTIONS.AuthLogin,
        outcome: "denied",
        client,
      });
      throw this.invalidCredentials();
    }
    if (!user.emailVerifiedAt) {
      await this.audit.record({
        actorUserId: user.id,
        action: AUDIT_ACTIONS.AuthLogin,
        outcome: "verification_required",
        client,
      });
      throw new ForbiddenException({
        code: "EMAIL_VERIFICATION_REQUIRED",
        message: "Verify your email before signing in.",
      });
    }
    return this.dataSource.transaction((manager) =>
      this.sessions.createAuthenticatedSession(
        user,
        client,
        AUDIT_ACTIONS.AuthLogin,
        manager,
      ),
    );
  }

  async requestPasswordReset(
    email: string,
    client: ClientMetadata,
  ): Promise<string> {
    const normalized = this.normalizeEmail(email);
    await this.rateLimits.consume({
      scope: "password-reset-request",
      subject: `${client.ipAddress}:${normalized}`,
      limit: 3,
      windowSeconds: 900,
    });
    const delivery = await this.dataSource.transaction(async (manager) => {
      const user = await manager.getRepository(UserEntity).findOneBy({
        emailNormalized: normalized,
      });
      if (!user || user.status !== AccountStatus.Active) return null;
      const credential = await manager
        .getRepository(PasswordCredentialEntity)
        .findOneBy({ userId: user.id });
      if (!credential) return null;

      const now = new Date();
      await manager
        .getRepository(PasswordResetTokenEntity)
        .createQueryBuilder()
        .update()
        .set({ usedAt: now })
        .where("user_id = :userId AND used_at IS NULL", { userId: user.id })
        .execute();
      const issued = this.opaqueTokens.issueAction(this.resetTtlSeconds);
      const repository = manager.getRepository(PasswordResetTokenEntity);
      await repository.save(
        repository.create({
          id: issued.id,
          userId: user.id,
          tokenHash: issued.hash,
          expiresAt: issued.expiresAt,
          usedAt: null,
        }),
      );
      await this.audit.record({
        actorUserId: user.id,
        action: AUDIT_ACTIONS.AuthPasswordResetRequest,
        outcome: "accepted",
        client,
        manager,
      });
      return { email: user.email, token: issued.raw };
    });
    if (delivery) await this.sendResetSafely(delivery);
    return GENERIC_EMAIL_MESSAGE;
  }

  async resetPassword(
    rawToken: string,
    newPassword: string,
    client: ClientMetadata,
  ): Promise<string> {
    await this.rateLimits.consume({
      scope: "password-reset-complete",
      subject: `${client.ipAddress}:${this.opaqueTokens.parseId(rawToken) ?? "invalid"}`,
      limit: 5,
      windowSeconds: 900,
    });
    const tokenId = this.opaqueTokens.parseId(rawToken);
    if (!tokenId) throw this.invalidActionToken();
    const passwordHash = await this.passwords.hash(newPassword);

    await this.dataSource.transaction(async (manager) => {
      const token = await manager
        .getRepository(PasswordResetTokenEntity)
        .createQueryBuilder("token")
        .setLock("pessimistic_write")
        .where("token.id = :tokenId", { tokenId })
        .getOne();
      if (
        !token ||
        token.usedAt ||
        token.expiresAt <= new Date() ||
        !this.opaqueTokens.matchesAction(rawToken, token.tokenHash)
      ) {
        throw this.invalidActionToken();
      }
      const credential = await manager
        .getRepository(PasswordCredentialEntity)
        .createQueryBuilder("credential")
        .setLock("pessimistic_write")
        .where("credential.user_id = :userId", { userId: token.userId })
        .getOne();
      if (!credential) throw this.invalidActionToken();

      const now = new Date();
      credential.passwordHash = passwordHash;
      credential.passwordChangedAt = now;
      await manager.getRepository(PasswordCredentialEntity).save(credential);
      await manager
        .getRepository(PasswordResetTokenEntity)
        .createQueryBuilder()
        .update()
        .set({ usedAt: now })
        .where("user_id = :userId AND used_at IS NULL", {
          userId: token.userId,
        })
        .execute();
      await this.sessions.revokeAllForUser(
        manager,
        token.userId,
        "password_reset",
      );
      await this.audit.record({
        actorUserId: token.userId,
        action: AUDIT_ACTIONS.AuthPasswordResetComplete,
        outcome: "success",
        client,
        manager,
      });
    });
    return "Password reset completed. Sign in with the new password.";
  }

  async me(principal: AuthPrincipal): Promise<UserIdentityDto> {
    const user = await this.users.findOneByOrFail({ id: principal.userId });
    return this.sessions.describeUser(this.dataSource.manager, user);
  }

  async authenticateGoogle(
    idToken: string,
    intent: GoogleAuthIntent,
    client: ClientMetadata,
  ): Promise<AuthTokensDto> {
    await this.rateLimits.consume({
      scope: "google-auth",
      subject: `${client.ipAddress}:${client.installationId}`,
      limit: 8,
      windowSeconds: 60,
    });
    const verified = await this.google.verify(idToken);
    const existing = await this.dataSource.manager
      .getRepository(ExternalIdentityEntity)
      .findOneBy({
        provider: ExternalIdentityProvider.Google,
        subject: verified.subject,
      });
    if (existing) {
      const user = await this.users.findOneByOrFail({ id: existing.userId });
      return this.dataSource.transaction((manager) =>
        this.sessions.createAuthenticatedSession(
          user,
          client,
          AUDIT_ACTIONS.AuthGoogleLogin,
          manager,
        ),
      );
    }
    if (intent !== GoogleAuthIntent.Register) {
      throw new UnauthorizedException({
        code: "GOOGLE_IDENTITY_NOT_REGISTERED",
        message: "No Music Room account is linked to this Google identity.",
      });
    }

    const normalized = this.normalizeEmail(verified.email);
    return this.dataSource.transaction(async (manager) => {
      if (
        await manager.getRepository(UserEntity).findOneBy({
          emailNormalized: normalized,
        })
      ) {
        throw new ConflictException({
          code: "EXPLICIT_LINK_REQUIRED",
          message:
            "Sign in with your existing account and link Google explicitly.",
        });
      }
      const userRepository = manager.getRepository(UserEntity);
      const user = await userRepository.save(
        userRepository.create({
          email: verified.email,
          emailNormalized: normalized,
          status: AccountStatus.Active,
          emailVerifiedAt: new Date(),
        }),
      );
      const identityRepository = manager.getRepository(ExternalIdentityEntity);
      await identityRepository.save(
        identityRepository.create({
          userId: user.id,
          provider: ExternalIdentityProvider.Google,
          subject: verified.subject,
          providerEmail: verified.email,
          providerEmailVerified: verified.emailVerified,
        }),
      );
      return this.sessions.createAuthenticatedSession(
        user,
        client,
        AUDIT_ACTIONS.AuthGoogleRegister,
        manager,
      );
    });
  }

  async linkGoogle(
    principal: AuthPrincipal,
    idToken: string,
    currentPassword: string,
    client: ClientMetadata,
  ): Promise<UserIdentityDto> {
    await this.rateLimits.consume({
      scope: "google-link",
      subject: `${principal.userId}:${client.ipAddress}`,
      limit: 5,
      windowSeconds: 60,
    });
    this.assertRecentAuthentication(principal);
    const credential = await this.dataSource.manager
      .getRepository(PasswordCredentialEntity)
      .findOneBy({ userId: principal.userId });
    if (
      !credential ||
      !(await this.passwords.verify(credential.passwordHash, currentPassword))
    ) {
      throw this.invalidCredentials();
    }
    const verified = await this.google.verify(idToken);

    return this.dataSource.transaction(async (manager) => {
      const identityRepository = manager.getRepository(ExternalIdentityEntity);
      const subjectOwner = await identityRepository.findOneBy({
        provider: ExternalIdentityProvider.Google,
        subject: verified.subject,
      });
      if (subjectOwner && subjectOwner.userId !== principal.userId) {
        throw new ConflictException({
          code: "GOOGLE_IDENTITY_ALREADY_LINKED",
          message: "This Google identity is linked to another account.",
        });
      }
      const ownIdentity = await identityRepository.findOneBy({
        userId: principal.userId,
        provider: ExternalIdentityProvider.Google,
      });
      if (!ownIdentity) {
        await identityRepository.save(
          identityRepository.create({
            userId: principal.userId,
            provider: ExternalIdentityProvider.Google,
            subject: verified.subject,
            providerEmail: verified.email,
            providerEmailVerified: verified.emailVerified,
          }),
        );
      } else if (ownIdentity.subject !== verified.subject) {
        throw new ConflictException({
          code: "GOOGLE_IDENTITY_ALREADY_LINKED",
          message: "A different Google identity is already linked.",
        });
      }
      await this.audit.record({
        actorUserId: principal.userId,
        action: AUDIT_ACTIONS.AuthGoogleLink,
        outcome: "success",
        client,
        manager,
      });
      const user = await manager.getRepository(UserEntity).findOneByOrFail({
        id: principal.userId,
      });
      return this.sessions.describeUser(manager, user);
    });
  }

  async unlinkGoogle(
    principal: AuthPrincipal,
    currentPassword: string,
    client: ClientMetadata,
  ): Promise<UserIdentityDto> {
    await this.rateLimits.consume({
      scope: "google-unlink",
      subject: `${principal.userId}:${client.ipAddress}`,
      limit: 5,
      windowSeconds: 60,
    });
    this.assertRecentAuthentication(principal);
    const credential = await this.dataSource.manager
      .getRepository(PasswordCredentialEntity)
      .findOneBy({ userId: principal.userId });
    if (!credential) {
      throw new ConflictException({
        code: "LAST_LOGIN_METHOD",
        message: "Add a password login method before unlinking Google.",
      });
    }
    if (
      !(await this.passwords.verify(credential.passwordHash, currentPassword))
    ) {
      throw this.invalidCredentials();
    }

    return this.dataSource.transaction(async (manager) => {
      await manager.getRepository(ExternalIdentityEntity).delete({
        userId: principal.userId,
        provider: ExternalIdentityProvider.Google,
      });
      await this.audit.record({
        actorUserId: principal.userId,
        action: AUDIT_ACTIONS.AuthGoogleUnlink,
        outcome: "success",
        client,
        manager,
      });
      const user = await manager.getRepository(UserEntity).findOneByOrFail({
        id: principal.userId,
      });
      return this.sessions.describeUser(manager, user);
    });
  }

  private async sendVerificationSafely(delivery: {
    email: string;
    token: string;
  }): Promise<void> {
    try {
      await this.email.sendVerification(delivery.email, delivery.token);
    } catch {
      // The generic response remains stable; resend provides a safe recovery path.
    }
  }

  private async sendResetSafely(delivery: {
    email: string;
    token: string;
  }): Promise<void> {
    try {
      await this.email.sendPasswordReset(delivery.email, delivery.token);
    } catch {
      // Avoid account enumeration through SMTP availability or account state.
    }
  }

  private assertRecentAuthentication(principal: AuthPrincipal): void {
    if (
      Date.now() - principal.authenticatedAt.getTime() >
      this.recentAuthWindowSeconds * 1_000
    ) {
      throw new ForbiddenException({
        code: "RECENT_AUTHENTICATION_REQUIRED",
        message: "Sign in again before changing linked identities.",
      });
    }
  }

  private normalizeEmail(email: string): string {
    return email.trim().toLowerCase();
  }

  private invalidCredentials(): UnauthorizedException {
    return new UnauthorizedException({
      code: "INVALID_CREDENTIALS",
      message: "Email or password is incorrect.",
    });
  }

  private invalidActionToken(): BadRequestException {
    return new BadRequestException({
      code: "INVALID_OR_EXPIRED_TOKEN",
      message: "The token is invalid, expired, or already used.",
    });
  }

  private isUniqueViolation(error: unknown): boolean {
    return (
      typeof error === "object" &&
      error !== null &&
      "code" in error &&
      error.code === "23505"
    );
  }
}
