import { Module } from "@nestjs/common";
import { APP_GUARD } from "@nestjs/core";

import { AuthModule } from "./auth/auth.module";
import { AccessTokenGuard } from "./auth/guards/access-token.guard";
import { ConfigModule } from "./config/config.module";
import { HealthModule } from "./health/health.module";
import { DatabaseModule } from "./infrastructure/database/database.module";
import { RedisModule } from "./infrastructure/redis/redis.module";

@Module({
  imports: [
    ConfigModule,
    DatabaseModule,
    RedisModule,
    AuthModule,
    HealthModule,
  ],
  providers: [{ provide: APP_GUARD, useExisting: AccessTokenGuard }],
})
export class AppModule {}
