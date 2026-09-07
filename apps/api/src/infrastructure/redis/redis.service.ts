import {
  Injectable,
  Logger,
  type OnApplicationShutdown,
  type OnModuleInit,
} from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { createClient, type RedisClientType } from "redis";

@Injectable()
export class RedisService implements OnModuleInit, OnApplicationShutdown {
  private readonly logger = new Logger(RedisService.name);
  private readonly client: RedisClientType;

  constructor(config: ConfigService) {
    this.client = createClient({
      url: config.getOrThrow<string>("REDIS_URL"),
      socket: {
        connectTimeout: 2_000,
        reconnectStrategy: false,
      },
    });
    this.client.on("error", (error: Error) => {
      this.logger.warn(`Redis connection error: ${error.message}`);
    });
  }

  async onModuleInit(): Promise<void> {
    try {
      await this.connect();
    } catch (error: unknown) {
      const message = error instanceof Error ? error.message : "unknown error";
      this.logger.warn(
        `Redis is unavailable; ephemeral capabilities are degraded: ${message}`,
      );
    }
  }

  async ping(): Promise<string> {
    await this.connect();
    return this.client.ping();
  }

  async onApplicationShutdown(): Promise<void> {
    if (this.client.isOpen) {
      await this.client.close();
    }
  }

  private async connect(): Promise<void> {
    if (!this.client.isOpen) {
      await this.client.connect();
    }
  }
}
