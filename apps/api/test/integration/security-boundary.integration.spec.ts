import { randomUUID } from "node:crypto";

import { type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import request from "supertest";
import { DataSource } from "typeorm";

import { AppModule } from "../../src/app.module";
import { AUDIT_ACTIONS } from "../../src/audit/audit-actions";
import { AuditLogEntity } from "../../src/audit/audit-log.entity";
import { AuditService } from "../../src/audit/audit.service";
import { configureApplication, setupOpenApi } from "../../src/bootstrap";

function responseBody(response: { body: unknown }): Record<string, unknown> {
  if (typeof response.body !== "object" || response.body === null) {
    throw new Error("Expected JSON response body");
  }
  return response.body as Record<string, unknown>;
}

const clientHeaders = {
  "x-installation-id": "security-installation",
  "x-client-platform": "android",
  "x-client-device": "security-device",
  "x-client-app-version": "0.1.0-test",
};

describe("HTTP security boundary with PostgreSQL", () => {
  let app: INestApplication;
  let server: Parameters<typeof request>[0];
  let dataSource: DataSource;
  let audit: AuditService;

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({
      imports: [AppModule],
    }).compile();
    app = moduleRef.createNestApplication();
    configureApplication(app);
    setupOpenApi(app);
    await app.listen(0, "127.0.0.1");
    server = app.getHttpServer() as Parameters<typeof request>[0];
    dataSource = app.get(DataSource);
    audit = app.get(AuditService);
  });

  afterAll(async () => app.close());

  beforeEach(async () => {
    await dataSource.query(
      "TRUNCATE TABLE users, audit_logs RESTART IDENTITY CASCADE",
    );
  });

  it("allows only configured browser origins while native requests remain valid", async () => {
    const allowed = await request(server)
      .get("/v1/health")
      .set("origin", "http://localhost:8080")
      .expect(200);
    expect(allowed.headers["access-control-allow-origin"]).toBe(
      "http://localhost:8080",
    );
    expect(allowed.headers["access-control-allow-credentials"]).toBeUndefined();

    const rejected = await request(server)
      .get("/v1/health")
      .set("origin", "https://attacker.example")
      .expect(200);
    expect(rejected.headers["access-control-allow-origin"]).toBeUndefined();

    const native = await request(server).get("/v1/health").expect(200);
    expect(native.headers["access-control-allow-origin"]).toBeUndefined();
  });

  it("sets deliberate API security headers without breaking Swagger", async () => {
    const api = await request(server).get("/v1/health").expect(200);
    expect(api.headers["x-content-type-options"]).toBe("nosniff");
    expect(api.headers["x-frame-options"]).toBe("SAMEORIGIN");
    expect(api.headers["referrer-policy"]).toBe("no-referrer");
    expect(api.headers["content-security-policy"]).toContain(
      "frame-ancestors 'none'",
    );
    expect(api.headers["strict-transport-security"]).toBeUndefined();
    await request(server).get("/docs/").expect(200);
  });

  it("returns stable structured errors for malformed, oversized, and unknown input", async () => {
    const malformed = await request(server)
      .post("/v1/auth/login")
      .set(clientHeaders)
      .set("content-type", "application/json")
      .send('{"email":')
      .expect(400);
    const malformedBody = responseBody(malformed);
    expect(malformedBody).toMatchObject({
      statusCode: 400,
      code: "MALFORMED_JSON",
      message: "Request body is not valid JSON.",
    });
    expect(typeof malformedBody.requestId).toBe("string");

    const oversized = await request(server)
      .post("/v1/auth/login")
      .set(clientHeaders)
      .send({ email: "listener@example.com", password: "x".repeat(70_000) })
      .expect(413);
    expect(responseBody(oversized)).toMatchObject({
      statusCode: 413,
      code: "PAYLOAD_TOO_LARGE",
    });

    const unknown = await request(server)
      .post("/v1/auth/login")
      .set(clientHeaders)
      .send({
        email: "listener@example.com",
        password: "correct-horse-battery-staple",
        admin: true,
      })
      .expect(400);
    const unknownBody = responseBody(unknown);
    expect(unknownBody).toMatchObject({
      statusCode: 400,
      code: "VALIDATION_FAILED",
    });
    expect(typeof unknownBody.requestId).toBe("string");
    expect(unknownBody.fieldErrors).toEqual(
      expect.arrayContaining([expect.objectContaining({ field: "admin" })]),
    );
  });

  it("treats prototype and SQL-like strings as inert input", async () => {
    delete (Object.prototype as { polluted?: unknown }).polluted;
    const prototypeLike = await request(server)
      .post("/v1/auth/login")
      .set(clientHeaders)
      .set("content-type", "application/json")
      .send(
        '{"email":"listener@example.com","password":"correct-horse-battery-staple","__proto__":{"polluted":true}}',
      );
    expect([400, 401]).toContain(prototypeLike.status);
    expect(prototypeLike.status).not.toBe(500);
    expect(
      (Object.prototype as { polluted?: unknown }).polluted,
    ).toBeUndefined();

    const sqlLike = await request(server)
      .post("/v1/auth/login")
      .set(clientHeaders)
      .send({
        email: "sql'or1=1@example.com",
        password: "correct-horse-battery-staple",
      });
    expect([400, 401]).toContain(sqlLike.status);
    expect(sqlLike.status).not.toBe(500);
  });

  it("rejects malformed authorization without exposing JWT internals", async () => {
    const response = await request(server)
      .get("/v1/auth/me")
      .set("authorization", "Basic not-a-bearer")
      .expect(401);
    const body = responseBody(response);
    expect(body).toMatchObject({
      statusCode: 401,
      code: "INVALID_ACCESS_TOKEN",
      message: "Authentication is required.",
    });
    expect(typeof body.requestId).toBe("string");
    expect(JSON.stringify(body)).not.toMatch(/jwt|stack|TokenExpired/i);
  });

  it("ignores spoofed forwarding headers when proxy trust is disabled", async () => {
    const requestId = randomUUID();
    await request(server)
      .post("/v1/auth/register")
      .set(clientHeaders)
      .set("x-request-id", requestId)
      .set("x-forwarded-for", "203.0.113.10")
      .send({
        email: `${randomUUID()}@example.com`,
        password: "correct-horse-battery-staple",
      })
      .expect(202);

    const row = await dataSource.getRepository(AuditLogEntity).findOneByOrFail({
      action: AUDIT_ACTIONS.AuthRegister,
      requestId,
    });
    expect(row.ipHash).toBe(audit.hashIp("127.0.0.1"));
    expect(row.ipHash).not.toBe(audit.hashIp("203.0.113.10"));
    expect(JSON.stringify(row)).not.toContain("203.0.113.10");
  });

  it("marks sensitive auth responses no-store", async () => {
    const response = await request(server)
      .post("/v1/auth/login")
      .set(clientHeaders)
      .send({
        email: "missing@example.com",
        password: "correct-horse-battery-staple",
      })
      .expect(401);
    expect(response.headers["cache-control"]).toBe("no-store");
    expect(response.headers.pragma).toBe("no-cache");
  });
});
