import { createHmac } from "node:crypto";

import { HttpException, HttpStatus, Injectable, Logger } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";

import { RedisService } from "../../infrastructure/redis/redis.service";

interface LocalWindow {
  count: number;
  expiresAt: number;
}

@Injectable()
export class RateLimitService {
  private readonly logger = new Logger(RateLimitService.name);
  private readonly localWindows = new Map<string, LocalWindow>();
  private readonly keyPepper: string;

  constructor(
    config: ConfigService,
    private readonly redis: RedisService,
  ) {
    this.keyPepper = config.getOrThrow<string>("ACTION_TOKEN_PEPPER");
  }

  async consume(input: {
    scope: string;
    subject: string;
    limit: number;
    windowSeconds: number;
  }): Promise<void> {
    const subjectHash = createHmac("sha256", this.keyPepper)
      .update(input.subject)
      .digest("hex");
    const key = `rate:${input.scope}:${subjectHash}`;
    let count: number;

    try {
      count = await this.redis.incrementWithExpiry(key, input.windowSeconds);
    } catch {
      this.logger.warn("Redis rate limiting unavailable; using local fallback");
      count = this.consumeLocal(key, input.windowSeconds);
    }

    if (count > input.limit) {
      throw new HttpException(
        {
          code: "RATE_LIMITED",
          message: "Too many attempts. Try again later.",
        },
        HttpStatus.TOO_MANY_REQUESTS,
      );
    }
  }

  private consumeLocal(key: string, windowSeconds: number): number {
    const now = Date.now();
    const current = this.localWindows.get(key);
    if (!current || current.expiresAt <= now) {
      this.localWindows.set(key, {
        count: 1,
        expiresAt: now + windowSeconds * 1_000,
      });
      return 1;
    }
    current.count += 1;
    return current.count;
  }
}
