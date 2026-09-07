import { ServiceUnavailableException } from "@nestjs/common";

import { HealthController } from "./health.controller";
import type { HealthService } from "./health.service";

describe("HealthController", () => {
  const healthService = {
    getLiveness: jest.fn(),
    getReadiness: jest.fn(),
  };
  const controller = new HealthController(
    healthService as unknown as HealthService,
  );

  beforeEach(() => jest.resetAllMocks());

  it("returns process liveness", () => {
    const result = {
      status: "ok" as const,
      service: "music-room-api",
      version: "0.1.0",
      timestamp: "2026-09-07T12:00:00.000Z",
    };
    healthService.getLiveness.mockReturnValue(result);

    expect(controller.getLiveness()).toEqual(result);
  });

  it("reports degraded service without failing when Redis is down", async () => {
    healthService.getReadiness.mockResolvedValue({
      status: "degraded",
      checks: { postgres: "up", redis: "down" },
    });

    await expect(controller.getReadiness()).resolves.toEqual({
      status: "degraded",
      checks: { postgres: "up", redis: "down" },
    });
  });

  it("returns 503 when authoritative PostgreSQL is down", async () => {
    healthService.getReadiness.mockResolvedValue({
      status: "degraded",
      checks: { postgres: "down", redis: "up" },
    });

    await expect(controller.getReadiness()).rejects.toBeInstanceOf(
      ServiceUnavailableException,
    );
  });
});
