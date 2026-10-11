import {
  ConflictException,
  Injectable,
  UnauthorizedException,
} from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { InjectRepository } from "@nestjs/typeorm";
import { DataSource, type EntityManager, type Repository } from "typeorm";

import { AuditService } from "../../audit/audit.service";
import { AUDIT_ACTIONS, type AuditAction } from "../../audit/audit-actions";
import type { ClientMetadata } from "../../common/request/client-metadata";
import {
  AccountStatus,
  ExternalIdentityProvider,
  RefreshTokenStatus,
} from "../auth.constants";
import type {
  AuthTokensDto,
  RevokeOtherSessionsResultDto,
  SessionDto,
  UserIdentityDto,
} from "../dto/auth.dto";
import { AuthSessionEntity } from "../entities/auth-session.entity";
import { ExternalIdentityEntity } from "../entities/external-identity.entity";
import { PasswordCredentialEntity } from "../entities/password-credential.entity";
import { RefreshTokenEntity } from "../entities/refresh-token.entity";
import { UserEntity } from "../entities/user.entity";
import type { AuthPrincipal } from "../guards/auth-principal";
import { AccessTokenService } from "./access-token.service";
import { OpaqueTokenService } from "./opaque-token.service";
import { RateLimitService } from "./rate-limit.service";
import { VoteOutboxEntity } from "../../vote-events/entities/vote-event.entity";

interface CreatedSession {
  session: AuthSessionEntity;
  refreshToken: string;
}

@Injectable()
export class SessionService {
  private readonly refreshTtlSeconds: number;

  constructor(
    private readonly dataSource: DataSource,
    private readonly accessTokens: AccessTokenService,
    private readonly opaqueTokens: OpaqueTokenService,
    private readonly audit: AuditService,
    private readonly rateLimits: RateLimitService,
    config: ConfigService,
    @InjectRepository(AuthSessionEntity)
    private readonly sessions: Repository<AuthSessionEntity>,
  ) {
    this.refreshTtlSeconds = config.getOrThrow<number>(
      "REFRESH_TOKEN_TTL_SECONDS",
    );
  }

  async createAuthenticatedSession(
    user: UserEntity,
    client: ClientMetadata,
    action: AuditAction,
    manager?: EntityManager,
  ): Promise<AuthTokensDto> {
    if (!user.emailVerifiedAt || user.status !== AccountStatus.Active) {
      throw this.invalidSession();
    }

    const persistence = manager ?? this.dataSource.manager;
    const created = await this.createSessionRecord(persistence, user, client);
    await this.audit.record({
      actorUserId: user.id,
      action,
      outcome: "success",
      client,
      manager: persistence,
      metadata: { sessionId: created.session.id },
    });
    return this.toAuthTokens(persistence, user, created);
  }

  async refresh(
    rawToken: string,
    client: ClientMetadata,
  ): Promise<AuthTokensDto> {
    await this.rateLimits.consume({
      scope: "refresh",
      subject: `${client.ipAddress}:${client.installationId}`,
      limit: 20,
      windowSeconds: 60,
    });

    const tokenId = this.opaqueTokens.parseId(rawToken);
    if (!tokenId) throw this.invalidSession();

    const result = await this.dataSource.transaction(async (manager) => {
      const tokenCandidate = await manager
        .getRepository(RefreshTokenEntity)
        .findOneBy({ id: tokenId });
      if (
        !tokenCandidate ||
        !this.opaqueTokens.matchesRefresh(rawToken, tokenCandidate.tokenHash)
      ) {
        return { kind: "invalid" } as const;
      }

      const session = await manager
        .getRepository(AuthSessionEntity)
        .createQueryBuilder("session")
        .setLock("pessimistic_write")
        .where("session.id = :sessionId", {
          sessionId: tokenCandidate.sessionId,
        })
        .getOne();
      if (!session) return { kind: "invalid" } as const;
      const token = await manager
        .getRepository(RefreshTokenEntity)
        .createQueryBuilder("token")
        .setLock("pessimistic_write")
        .where("token.id = :tokenId", { tokenId })
        .getOne();
      if (
        !token ||
        !this.opaqueTokens.matchesRefresh(rawToken, token.tokenHash)
      ) {
        return { kind: "invalid" } as const;
      }

      if (session.installationId !== client.installationId) {
        await this.revokeSessionRecord(
          manager,
          session,
          "installation_mismatch",
        );
        await this.audit.record({
          actorUserId: session.userId,
          action: AUDIT_ACTIONS.AuthRefreshInstallationMismatch,
          outcome: "denied",
          client,
          manager,
          metadata: { sessionId: session.id },
        });
        return { kind: "invalid" } as const;
      }

      if (token.status === RefreshTokenStatus.Rotated) {
        await this.revokeSessionRecord(manager, session, "refresh_replay");
        await this.audit.record({
          actorUserId: session.userId,
          action: AUDIT_ACTIONS.AuthRefreshReplay,
          outcome: "denied",
          client,
          manager,
          metadata: { sessionId: session.id },
        });
        return { kind: "replayed" } as const;
      }
      if (token.status === RefreshTokenStatus.Revoked) {
        return { kind: "invalid" } as const;
      }

      const now = new Date();
      const user = await manager.getRepository(UserEntity).findOneBy({
        id: session.userId,
      });
      if (
        session.revokedAt ||
        session.expiresAt <= now ||
        token.expiresAt <= now ||
        !user ||
        user.status !== AccountStatus.Active ||
        !user.emailVerifiedAt
      ) {
        await this.revokeSessionRecord(manager, session, "invalid_session");
        return { kind: "invalid" } as const;
      }

      token.status = RefreshTokenStatus.Rotated;
      token.rotatedAt = now;
      await manager.getRepository(RefreshTokenEntity).save(token);

      const issued = this.opaqueTokens.issueRefresh(this.refreshTtlSeconds);
      await manager.getRepository(RefreshTokenEntity).save(
        manager.getRepository(RefreshTokenEntity).create({
          id: issued.id,
          sessionId: session.id,
          tokenHash: issued.hash,
          status: RefreshTokenStatus.Active,
          expiresAt: session.expiresAt,
          rotatedAt: null,
        }),
      );
      session.lastUsedAt = now;
      await manager.getRepository(AuthSessionEntity).save(session);
      await this.audit.record({
        actorUserId: user.id,
        action: AUDIT_ACTIONS.AuthRefresh,
        outcome: "success",
        client,
        manager,
        metadata: { sessionId: session.id },
      });
      return {
        kind: "rotated",
        user,
        session,
        refreshToken: issued.raw,
      } as const;
    });

    if (result.kind === "replayed") {
      throw new UnauthorizedException({
        code: "REFRESH_TOKEN_REUSED",
        message: "This session has been revoked.",
      });
    }
    if (result.kind === "invalid") throw this.invalidSession();
    return this.toAuthTokens(this.dataSource.manager, result.user, result);
  }

  async logout(
    principal: AuthPrincipal,
    client: ClientMetadata,
  ): Promise<void> {
    await this.dataSource.transaction(async (manager) => {
      const session = await manager
        .getRepository(AuthSessionEntity)
        .createQueryBuilder("session")
        .setLock("pessimistic_write")
        .where("session.id = :id AND session.user_id = :userId", {
          id: principal.sessionId,
          userId: principal.userId,
        })
        .getOne();
      if (session && !session.revokedAt) {
        await this.revokeSessionRecord(manager, session, "logout");
      }
      await this.audit.record({
        actorUserId: principal.userId,
        action: AUDIT_ACTIONS.AuthLogout,
        outcome: "success",
        client,
        manager,
        metadata: { sessionId: principal.sessionId },
      });
    });
  }

  async logoutByRefresh(
    rawToken: string,
    client: ClientMetadata,
  ): Promise<void> {
    const tokenId = this.opaqueTokens.parseId(rawToken);
    if (!tokenId) return;

    await this.dataSource.transaction(async (manager) => {
      const tokenCandidate = await manager
        .getRepository(RefreshTokenEntity)
        .findOneBy({ id: tokenId });
      if (
        !tokenCandidate ||
        !this.opaqueTokens.matchesRefresh(rawToken, tokenCandidate.tokenHash)
      ) {
        return;
      }
      const session = await manager
        .getRepository(AuthSessionEntity)
        .createQueryBuilder("session")
        .setLock("pessimistic_write")
        .where("session.id = :sessionId", {
          sessionId: tokenCandidate.sessionId,
        })
        .getOne();
      if (!session) return;
      const token = await manager
        .getRepository(RefreshTokenEntity)
        .createQueryBuilder("token")
        .setLock("pessimistic_write")
        .where("token.id = :tokenId", { tokenId })
        .getOne();
      if (
        !token ||
        !this.opaqueTokens.matchesRefresh(rawToken, token.tokenHash)
      ) {
        return;
      }
      if (token.status === RefreshTokenStatus.Rotated) {
        await this.revokeSessionRecord(manager, session, "refresh_replay");
        await this.audit.record({
          actorUserId: session.userId,
          action: AUDIT_ACTIONS.AuthRefreshReplay,
          outcome: "denied",
          client,
          manager,
          metadata: { sessionId: session.id },
        });
        return;
      }
      if (token.status !== RefreshTokenStatus.Active || session.revokedAt) {
        return;
      }
      await this.revokeSessionRecord(manager, session, "logout");
      await this.audit.record({
        actorUserId: session.userId,
        action: AUDIT_ACTIONS.AuthLogout,
        outcome: "success",
        client,
        manager,
        metadata: { sessionId: session.id, via: "refresh" },
      });
    });
  }

  async list(principal: AuthPrincipal): Promise<SessionDto[]> {
    const sessions = await this.sessions.find({
      where: { userId: principal.userId },
      order: { createdAt: "DESC", id: "ASC" },
      take: 50,
    });
    const now = new Date();
    return sessions.map((session) =>
      this.toSessionDto(session, principal.sessionId, now),
    );
  }

  async revokeOthers(
    principal: AuthPrincipal,
    client: ClientMetadata,
  ): Promise<RevokeOtherSessionsResultDto> {
    return this.dataSource.transaction(async (manager) => {
      const sessions = await manager
        .getRepository(AuthSessionEntity)
        .createQueryBuilder("session")
        .setLock("pessimistic_write")
        .where("session.user_id = :userId", { userId: principal.userId })
        .andWhere("session.id != :currentSessionId", {
          currentSessionId: principal.sessionId,
        })
        .andWhere("session.revoked_at IS NULL")
        .orderBy("session.created_at", "ASC")
        .addOrderBy("session.id", "ASC")
        .getMany();
      for (const session of sessions) {
        await this.revokeSessionRecord(manager, session, "user_revoked_others");
      }
      await this.audit.record({
        actorUserId: principal.userId,
        action: AUDIT_ACTIONS.AuthSessionsRevokeOthers,
        outcome: "success",
        client,
        manager,
        metadata: {
          currentSessionId: principal.sessionId,
          revokedCount: sessions.length,
        },
      });
      return { revokedCount: sessions.length };
    });
  }

  async revoke(
    principal: AuthPrincipal,
    sessionId: string,
    client: ClientMetadata,
  ): Promise<void> {
    await this.dataSource.transaction(async (manager) => {
      const session = await manager
        .getRepository(AuthSessionEntity)
        .createQueryBuilder("session")
        .setLock("pessimistic_write")
        .where("session.id = :sessionId AND session.user_id = :userId", {
          sessionId,
          userId: principal.userId,
        })
        .getOne();
      if (!session) {
        throw new ConflictException({
          code: "SESSION_NOT_FOUND",
          message: "Session cannot be revoked.",
        });
      }
      if (!session.revokedAt) {
        await this.revokeSessionRecord(manager, session, "user_revoked");
      }
      await this.audit.record({
        actorUserId: principal.userId,
        action: AUDIT_ACTIONS.AuthSessionRevoke,
        outcome: "success",
        client,
        manager,
        metadata: { sessionId },
      });
    });
  }

  async revokeAllForUser(
    manager: EntityManager,
    userId: string,
    reason: string,
  ): Promise<number> {
    const sessions = await manager
      .getRepository(AuthSessionEntity)
      .createQueryBuilder("session")
      .setLock("pessimistic_write")
      .where("session.user_id = :userId", { userId })
      .andWhere("session.revoked_at IS NULL")
      .orderBy("session.created_at", "ASC")
      .addOrderBy("session.id", "ASC")
      .getMany();
    for (const session of sessions) {
      await this.revokeSessionRecord(manager, session, reason);
    }
    return sessions.length;
  }

  async describeUser(
    manager: EntityManager,
    user: UserEntity,
  ): Promise<UserIdentityDto> {
    const [credential, google] = await Promise.all([
      manager.getRepository(PasswordCredentialEntity).findOneBy({
        userId: user.id,
      }),
      manager.getRepository(ExternalIdentityEntity).findOneBy({
        userId: user.id,
        provider: ExternalIdentityProvider.Google,
      }),
    ]);
    return {
      id: user.id,
      email: user.email,
      emailVerified: Boolean(user.emailVerifiedAt),
      status: user.status,
      hasPassword: Boolean(credential),
      googleLinked: Boolean(google),
    };
  }

  private async createSessionRecord(
    manager: EntityManager,
    user: UserEntity,
    client: ClientMetadata,
  ): Promise<CreatedSession> {
    const now = new Date();
    const expiresAt = new Date(now.getTime() + this.refreshTtlSeconds * 1_000);
    const sessionRepository = manager.getRepository(AuthSessionEntity);
    const session = await sessionRepository.save(
      sessionRepository.create({
        userId: user.id,
        installationId: client.installationId,
        platform: client.platform,
        device: client.device,
        appVersion: client.appVersion,
        ipHash: this.audit.hashIp(client.ipAddress),
        authenticatedAt: now,
        lastUsedAt: now,
        expiresAt,
        revokedAt: null,
        revokedReason: null,
      }),
    );
    const issued = this.opaqueTokens.issueRefresh(this.refreshTtlSeconds);
    const tokenRepository = manager.getRepository(RefreshTokenEntity);
    await tokenRepository.save(
      tokenRepository.create({
        id: issued.id,
        sessionId: session.id,
        tokenHash: issued.hash,
        status: RefreshTokenStatus.Active,
        expiresAt,
        rotatedAt: null,
      }),
    );
    return { session, refreshToken: issued.raw };
  }

  private async toAuthTokens(
    manager: EntityManager,
    user: UserEntity,
    created: CreatedSession,
  ): Promise<AuthTokensDto> {
    return {
      accessToken: await this.accessTokens.sign(user.id, created.session.id),
      refreshToken: created.refreshToken,
      expiresIn: this.accessTokens.ttlSeconds,
      user: await this.describeUser(manager, user),
    };
  }

  private async revokeSessionRecord(
    manager: EntityManager,
    session: AuthSessionEntity,
    reason: string,
  ): Promise<boolean> {
    if (session.revokedAt) return false;
    session.revokedAt = new Date();
    session.revokedReason = reason;
    await manager.getRepository(AuthSessionEntity).save(session);
    await manager
      .getRepository(RefreshTokenEntity)
      .createQueryBuilder()
      .update()
      .set({ status: RefreshTokenStatus.Revoked })
      .where("session_id = :sessionId AND status = :active", {
        sessionId: session.id,
        active: RefreshTokenStatus.Active,
      })
      .execute();
    await manager.getRepository(VoteOutboxEntity).save(
      manager.getRepository(VoteOutboxEntity).create({
        topic: "auth.session_revoked",
        aggregateId: session.id,
        payload: { code: "AUTH_SESSION_REVOKED" },
        publishedAt: null,
      }),
    );
    return true;
  }

  private toSessionDto(
    session: AuthSessionEntity,
    currentSessionId: string,
    now: Date,
  ): SessionDto {
    return {
      id: session.id,
      installationId: session.installationId,
      platform: session.platform,
      device: session.device,
      appVersion: session.appVersion,
      createdAt: session.createdAt,
      lastUsedAt: session.lastUsedAt,
      expiresAt: session.expiresAt,
      revokedAt: session.revokedAt,
      current: session.id === currentSessionId,
      status: session.revokedAt
        ? "revoked"
        : session.expiresAt <= now
          ? "expired"
          : "active",
    };
  }

  private invalidSession(): UnauthorizedException {
    return new UnauthorizedException({
      code: "INVALID_REFRESH_TOKEN",
      message: "The session is invalid or expired.",
    });
  }
}
