import { VersioningType, type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import type { OpenAPIObject } from "@nestjs/swagger";
import request from "supertest";

import { HealthController } from "../src/health/health.controller";
import type {
  HealthResponseDto,
  ReadinessResponseDto,
} from "../src/health/health.dto";
import { HealthService } from "../src/health/health.service";
import { setupOpenApi } from "../src/bootstrap";

describe("health endpoint", () => {
  let app: INestApplication;

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({
      controllers: [HealthController],
      providers: [
        {
          provide: HealthService,
          useValue: {
            getLiveness: (): HealthResponseDto => ({
              status: "ok",
              service: "music-room-api",
              version: "0.1.0",
              timestamp: "2026-09-07T12:00:00.000Z",
            }),
            getReadiness: (): Promise<ReadinessResponseDto> =>
              Promise.resolve({
                status: "ok",
                checks: { postgres: "up", redis: "up" },
              }),
          },
        },
      ],
    }).compile();

    app = moduleRef.createNestApplication();
    app.enableVersioning({
      type: VersioningType.URI,
      defaultVersion: "1",
    });
    setupOpenApi(app, {
      serverUrl: "http://localhost:3000",
      version: "0.1.0",
    });
    await app.init();
  });

  afterAll(async () => app.close());

  it("GET /v1/health returns a documented liveness payload", async () => {
    const server = app.getHttpServer() as Parameters<typeof request>[0];
    await request(server).get("/v1/health").expect(200).expect({
      status: "ok",
      service: "music-room-api",
      version: "0.1.0",
      timestamp: "2026-09-07T12:00:00.000Z",
    });
  });

  it("GET /openapi.json exposes the versioned health contract", async () => {
    const server = app.getHttpServer() as Parameters<typeof request>[0];
    const response = await request(server).get("/openapi.json").expect(200);
    const document = response.body as OpenAPIObject;

    expect(document).toMatchObject({
      openapi: "3.0.0",
      info: { title: "Music Room API", version: "0.1.0" },
    });
    expect(document.paths).toHaveProperty("/v1/health");
    expect(document.paths).toHaveProperty("/v1/health/ready");
  });

  it("GET /docs/ serves Swagger UI", async () => {
    const server = app.getHttpServer() as Parameters<typeof request>[0];
    const response = await request(server).get("/docs/").expect(200);

    expect(response.text).toContain("Swagger UI");
  });
});
