import type { ConfigService } from "@nestjs/config";

import type { RedisService } from "../../infrastructure/redis/redis.service";
import { RateLimitService } from "./rate-limit.service";

describe("RateLimitService", () => {
  const config = {
    getOrThrow: (): string => "rate-limit-test-key-that-is-long-enough",
  } as unknown as ConfigService;

  it("enforces the Redis count", async () => {
    const redis = {
      incrementWithExpiry: jest
        .fn<Promise<number>, [string, number]>()
        .mockResolvedValueOnce(1)
        .mockResolvedValueOnce(2),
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
      incrementWithExpiry: jest.fn().mockRejectedValue(new Error("down")),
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
});
