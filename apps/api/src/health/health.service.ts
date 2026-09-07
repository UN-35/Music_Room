import { Injectable } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { InjectDataSource } from "@nestjs/typeorm";
import type { DataSource } from "typeorm";

import { RedisService } from "../infrastructure/redis/redis.service";
import type { HealthResponseDto, ReadinessResponseDto } from "./health.dto";

@Injectable()
export class HealthService {
  constructor(
    private readonly config: ConfigService,
    @InjectDataSource() private readonly dataSource: DataSource,
    private readonly redis: RedisService,
  ) {}

  getLiveness(): HealthResponseDto {
    return {
      status: "ok",
      service: "music-room-api",
      version: this.config.getOrThrow<string>("APP_VERSION"),
      timestamp: new Date().toISOString(),
    };
  }

  async getReadiness(): Promise<ReadinessResponseDto> {
    const [postgres, redis] = await Promise.all([
      this.checkPostgres(),
      this.checkRedis(),
    ]);

    return {
      status: postgres === "up" && redis === "up" ? "ok" : "degraded",
      checks: { postgres, redis },
    };
  }

  private async checkPostgres(): Promise<"up" | "down"> {
    try {
      await this.dataSource.query("SELECT 1");
      return "up";
    } catch {
      return "down";
    }
  }

  private async checkRedis(): Promise<"up" | "down"> {
    try {
      return (await this.redis.ping()) === "PONG" ? "up" : "down";
    } catch {
      return "down";
    }
  }
}
