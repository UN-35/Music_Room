import { Module } from "@nestjs/common";
import { APP_GUARD, APP_INTERCEPTOR } from "@nestjs/core";

import { AuditModule } from "./audit/audit.module";
import { ReadAuditInterceptor } from "./audit/read-audit.interceptor";
import { AuthModule } from "./auth/auth.module";
import { AccessTokenGuard } from "./auth/guards/access-token.guard";
import { RateLimitPolicyGuard } from "./auth/guards/rate-limit-policy.guard";
import { ConfigModule } from "./config/config.module";
import { HealthModule } from "./health/health.module";
import { DatabaseModule } from "./infrastructure/database/database.module";
import { RedisModule } from "./infrastructure/redis/redis.module";
import { SocialModule } from "./social/social.module";
import { ProvidersModule } from "./providers/providers.module";
import { VoteEventsModule } from "./vote-events/vote-events.module";
import { PlaylistsModule } from "./playlists/playlists.module";
import { ControlModule } from "./control/control.module";
import { TelemetryModule } from "./telemetry/telemetry.module";

@Module({
  imports: [
    ConfigModule,
    DatabaseModule,
    RedisModule,
    AuthModule,
    HealthModule,
    SocialModule,
    ProvidersModule,
    VoteEventsModule,
    PlaylistsModule,
    ControlModule,
    AuditModule,
    TelemetryModule,
  ],
  providers: [
    { provide: APP_GUARD, useExisting: AccessTokenGuard },
    { provide: APP_GUARD, useExisting: RateLimitPolicyGuard },
    { provide: APP_INTERCEPTOR, useClass: ReadAuditInterceptor },
  ],
})
export class AppModule {}
