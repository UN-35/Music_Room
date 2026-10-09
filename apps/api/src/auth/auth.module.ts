import { Module } from "@nestjs/common";
import { JwtModule } from "@nestjs/jwt";
import { TypeOrmModule } from "@nestjs/typeorm";

import { AuditModule } from "../audit/audit.module";
import { RedisModule } from "../infrastructure/redis/redis.module";
import { NotificationsModule } from "../notifications/notifications.module";
import { AuthController } from "./auth.controller";
import { AuthSessionEntity } from "./entities/auth-session.entity";
import { ExternalIdentityEntity } from "./entities/external-identity.entity";
import { PasswordCredentialEntity } from "./entities/password-credential.entity";
import { PasswordResetTokenEntity } from "./entities/password-reset-token.entity";
import { RefreshTokenEntity } from "./entities/refresh-token.entity";
import { RegistrationAttemptEntity } from "./entities/registration-attempt.entity";
import { UserEntity } from "./entities/user.entity";
import { AccessTokenGuard } from "./guards/access-token.guard";
import { RateLimitPolicyGuard } from "./guards/rate-limit-policy.guard";
import { GOOGLE_IDENTITY_VERIFIER } from "./google/google-identity-verifier";
import { GoogleTokenVerifierService } from "./google/google-token-verifier.service";
import { AccessTokenService } from "./services/access-token.service";
import { AuthService } from "./services/auth.service";
import { OpaqueTokenService } from "./services/opaque-token.service";
import { PasswordHasherService } from "./services/password-hasher.service";
import { RateLimitService } from "./services/rate-limit.service";
import { SessionService } from "./services/session.service";

const entities = [
  UserEntity,
  PasswordCredentialEntity,
  ExternalIdentityEntity,
  AuthSessionEntity,
  RefreshTokenEntity,
  RegistrationAttemptEntity,
  PasswordResetTokenEntity,
];

@Module({
  imports: [
    TypeOrmModule.forFeature(entities),
    JwtModule.register({}),
    RedisModule,
    AuditModule,
    NotificationsModule,
  ],
  controllers: [AuthController],
  providers: [
    AccessTokenGuard,
    AccessTokenService,
    AuthService,
    OpaqueTokenService,
    PasswordHasherService,
    RateLimitService,
    RateLimitPolicyGuard,
    SessionService,
    GoogleTokenVerifierService,
    {
      provide: GOOGLE_IDENTITY_VERIFIER,
      useExisting: GoogleTokenVerifierService,
    },
  ],
  exports: [
    AccessTokenGuard,
    AccessTokenService,
    RateLimitPolicyGuard,
    RateLimitService,
  ],
})
export class AuthModule {}
