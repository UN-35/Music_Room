import type { ConfigService } from "@nestjs/config";

import type { RedisService } from "../../infrastructure/redis/redis.service";
import { RateLimitService } from "./rate-limit.service";

describe("RateLimitService", () => {
  const config = {
    getOrThrow: (key: string): string | number =>
      key === "ACTION_TOKEN_PEPPER"
        ? "rate-limit-test-key-that-is-long-enough"
        : 60,
  } as unknown as ConfigService;

  it("enforces the Redis count", async () => {
    const redis = {
      incrementWithExpiryDetails: jest
        .fn<
          Promise<{ count: number; retryAfterSeconds: number }>,
          [string, number]
        >()
        .mockResolvedValueOnce({ count: 1, retryAfterSeconds: 60 })
        .mockResolvedValueOnce({ count: 2, retryAfterSeconds: 59 }),
    } as unknown as RedisService;
    const service = new RateLimitService(config, redis);
    const input = {
      scope: "login",
      subject: "client",
      limit: 1,
      windowSeconds: 60,
    };

    await expect(service.consume(input)).resolves.toBeUndefined();
    await expect(service.consume(input)).rejects.toMatchObject({ status: 429 });
  });

  it("fails over to a restrictive in-process counter when Redis is down", async () => {
    const redis = {
      incrementWithExpiryDetails: jest
        .fn()
        .mockRejectedValue(new Error("down")),
    } as unknown as RedisService;
    const service = new RateLimitService(config, redis);
    const input = {
      scope: "reset",
      subject: "client",
      limit: 1,
      windowSeconds: 60,
    };

    await expect(service.consume(input)).resolves.toBeUndefined();
    await expect(service.consume(input)).rejects.toMatchObject({ status: 429 });
  });

  it("allows the exact boundary and exposes a stable retry window", async () => {
    const redis = {
      incrementWithExpiryDetails: jest
        .fn<
          Promise<{ count: number; retryAfterSeconds: number }>,
          [string, number]
        >()
        .mockResolvedValueOnce({ count: 1, retryAfterSeconds: 30 })
        .mockResolvedValueOnce({ count: 2, retryAfterSeconds: 29 })
        .mockResolvedValueOnce({ count: 3, retryAfterSeconds: 28 }),
    } as unknown as RedisService;
    const service = new RateLimitService(config, redis);
    const input = {
      scope: "login",
      subject: "same-account-and-ip",
      limit: 2,
      windowSeconds: 30,
    };
    await expect(service.consume(input)).resolves.toBeUndefined();
    await expect(service.consume(input)).resolves.toBeUndefined();
    await expect(service.consume(input)).rejects.toMatchObject({
      status: 429,
      response: {
        code: "RATE_LIMITED",
        retryAfterSeconds: 28,
      },
    });
  });

  it("shares a Redis counter between API service instances", async () => {
    const counts = new Map<string, number>();
    const redis = {
      incrementWithExpiryDetails: jest.fn((key: string) => {
        const count = (counts.get(key) ?? 0) + 1;
        counts.set(key, count);
        return Promise.resolve({ count, retryAfterSeconds: 60 });
      }),
    } as unknown as RedisService;
    const first = new RateLimitService(config, redis);
    const second = new RateLimitService(config, redis);
    const input = {
      scope: "friend-request",
      subject: "user-a:127.0.0.1",
      limit: 1,
      windowSeconds: 60,
    };
    await expect(first.consume(input)).resolves.toBeUndefined();
    await expect(second.consume(input)).rejects.toMatchObject({ status: 429 });
  });

  it("keeps independent identities and local reset windows separate", async () => {
    const redis = {
      incrementWithExpiryDetails: jest
        .fn()
        .mockRejectedValue(new Error("down")),
    } as unknown as RedisService;
    const service = new RateLimitService(config, redis);
    const clock = jest.spyOn(Date, "now").mockReturnValue(10_000);
    const input = {
      scope: "login",
      subject: "user-a:127.0.0.1",
      limit: 1,
      windowSeconds: 10,
    };
    await service.consume(input);
    await expect(
      service.consume({ ...input, subject: "user-b:127.0.0.2" }),
    ).resolves.toBeUndefined();
    await expect(service.consume(input)).rejects.toMatchObject({ status: 429 });
    clock.mockReturnValue(20_000);
    await expect(service.consume(input)).resolves.toBeUndefined();
    clock.mockRestore();
  });
});
