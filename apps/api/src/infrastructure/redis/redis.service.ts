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

  async putExpiring(
    key: string,
    value: string,
    seconds: number,
  ): Promise<void> {
    await this.connect();
    await this.client.set(key, value, { EX: seconds });
  }

  async consume(key: string): Promise<string | null> {
    await this.connect();
    return this.client.getDel(key);
  }

  async incrementWithExpiry(
    key: string,
    windowSeconds: number,
  ): Promise<number> {
    return (await this.incrementWithExpiryDetails(key, windowSeconds)).count;
  }

  async incrementWithExpiryDetails(
    key: string,
    windowSeconds: number,
  ): Promise<{ count: number; retryAfterSeconds: number }> {
    await this.connect();
    const result = await this.client.eval(
      `
        local value = redis.call('INCR', KEYS[1])
        if value == 1 then redis.call('EXPIRE', KEYS[1], ARGV[1]) end
        return { value, redis.call('TTL', KEYS[1]) }
      `,
      { keys: [key], arguments: [String(windowSeconds)] },
    );

    if (
      !Array.isArray(result) ||
      typeof result[0] !== "number" ||
      typeof result[1] !== "number"
    ) {
      throw new Error("Redis rate-limit operation returned an invalid result");
    }
    return {
      count: result[0],
      retryAfterSeconds: Math.max(1, result[1]),
    };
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
