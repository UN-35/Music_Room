import { createHmac } from "node:crypto";

import { HttpException, HttpStatus, Injectable, Logger } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";

import { RedisService } from "../../infrastructure/redis/redis.service";

interface LocalWindow {
  count: number;
  expiresAt: number;
}

type SharedRateLimitPolicy = "moderate" | "read" | "socket";

@Injectable()
export class RateLimitService {
  private readonly logger = new Logger(RateLimitService.name);
  private readonly localWindows = new Map<string, LocalWindow>();
  private readonly keyPepper: string;
  private readonly policyLimits: Record<SharedRateLimitPolicy, number>;
  private readonly policyWindowSeconds: number;

  constructor(
    config: ConfigService,
    private readonly redis: RedisService,
  ) {
    this.keyPepper = config.getOrThrow<string>("ACTION_TOKEN_PEPPER");
    this.policyLimits = {
      moderate: config.getOrThrow<number>("RATE_LIMIT_MODERATE_MAX"),
      read: config.getOrThrow<number>("RATE_LIMIT_READ_MAX"),
      socket: config.getOrThrow<number>("RATE_LIMIT_SOCKET_MAX"),
    };
    this.policyWindowSeconds = config.getOrThrow<number>(
      "RATE_LIMIT_WINDOW_SECONDS",
    );
  }

  async consumePolicy(input: {
    policy: SharedRateLimitPolicy;
    scope: string;
    subject: string;
  }): Promise<void> {
    return this.consume({
      scope: input.scope,
      subject: input.subject,
      limit: this.policyLimits[input.policy],
      windowSeconds: this.policyWindowSeconds,
    });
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
    let result: { count: number; retryAfterSeconds: number };

    try {
      result = await this.redis.incrementWithExpiryDetails(
        key,
        input.windowSeconds,
      );
    } catch {
      this.logger.warn("Redis rate limiting unavailable; using local fallback");
      result = this.consumeLocal(key, input.windowSeconds);
    }

    if (result.count > input.limit) {
      throw new HttpException(
        {
          code: "RATE_LIMITED",
          message: "Too many attempts. Try again later.",
          retryAfterSeconds: result.retryAfterSeconds,
        },
        HttpStatus.TOO_MANY_REQUESTS,
      );
    }
  }

  private consumeLocal(
    key: string,
    windowSeconds: number,
  ): { count: number; retryAfterSeconds: number } {
    const now = Date.now();
    const current = this.localWindows.get(key);
    if (!current || current.expiresAt <= now) {
      this.localWindows.set(key, {
        count: 1,
        expiresAt: now + windowSeconds * 1_000,
      });
      return { count: 1, retryAfterSeconds: windowSeconds };
    }
    current.count += 1;
    return {
      count: current.count,
      retryAfterSeconds: Math.max(
        1,
        Math.ceil((current.expiresAt - now) / 1_000),
      ),
    };
  }
}
