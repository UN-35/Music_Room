import { randomUUID } from "node:crypto";

import { type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import request, { type Test as HttpTest } from "supertest";
import { DataSource } from "typeorm";

import { AppModule } from "../../src/app.module";
import { AUDIT_ACTIONS } from "../../src/audit/audit-actions";
import { AuditLogEntity } from "../../src/audit/audit-log.entity";
import { configureApplication } from "../../src/bootstrap";
import {
  EMAIL_SENDER,
  type EmailMessage,
  type EmailSender,
} from "../../src/notifications/email-sender";

class Mail implements EmailSender {
  messages: EmailMessage[] = [];
  send(message: EmailMessage): Promise<void> {
    this.messages.push(message);
    return Promise.resolve();
  }
}

const clientHeaders = {
  "x-installation-id": "telemetry-installation",
  "x-client-platform": "android",
  "x-client-device": "Pixel 8 / Android 16",
  "x-client-app-version": "1.0.0+7",
};

function withHeaders(test: HttpTest): HttpTest {
  return test.set(clientHeaders);
}

/** Subject V.6: every mobile action is logged with platform, device, and app version. */
describe("mobile action logging with PostgreSQL", () => {
  let app: INestApplication;
  let server: Parameters<typeof request>[0];
  let mail: Mail;
  let dataSource: DataSource;

  beforeAll(async () => {
    mail = new Mail();
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] })
      .overrideProvider(EMAIL_SENDER)
      .useValue(mail)
      .compile();
    app = moduleRef.createNestApplication();
    configureApplication(app);
    await app.listen(0, "127.0.0.1");
    server = app.getHttpServer() as Parameters<typeof request>[0];
    dataSource = app.get(DataSource);
  });

  afterAll(async () => app.close());

  beforeEach(async () => {
    await dataSource.query(
      "TRUNCATE TABLE users, audit_logs RESTART IDENTITY CASCADE",
    );
  });

  async function user(): Promise<{ id: string; accessToken: string }> {
    const email = `${randomUUID()}@example.test`;
    const registration = await withHeaders(
      request(server).post("/v1/auth/register"),
    )
      .send({ email, password: "correct-horse-battery-staple" })
      .expect(202);
    const token = mail.messages
      .at(-1)
      ?.text.match(/[0-9a-f-]{36}\.[A-Za-z0-9_-]{40,}/i)?.[0];
    if (!token) throw new Error("Verification token missing");
    await withHeaders(request(server).post("/v1/auth/email/verify"))
      .send({
        token,
        registrationProof: (
          JSON.parse(registration.text) as { registrationProof: string }
        ).registrationProof,
      })
      .expect(200);
    const login = await withHeaders(request(server).post("/v1/auth/login"))
      .send({ email, password: "correct-horse-battery-staple" })
      .expect(200);
    const body = JSON.parse(login.text) as {
      user: { id: string };
      accessToken: string;
    };
    return { id: body.user.id, accessToken: body.accessToken };
  }

  function rows(action: string): Promise<AuditLogEntity[]> {
    return dataSource
      .getRepository(AuditLogEntity)
      .find({ where: { action }, order: { createdAt: "ASC" } });
  }

  function expectClient(row: AuditLogEntity): void {
    expect(row).toMatchObject({
      installationId: "telemetry-installation",
      platform: "android",
      device: "Pixel 8 / Android 16",
      appVersion: "1.0.0+7",
    });
  }

  it("records authenticated screen, lifecycle, and interaction events", async () => {
    const listener = await user();
    const occurredAt = "2026-11-03T18:00:00.000Z";
    const response = await withHeaders(
      request(server).post("/v1/telemetry/events"),
    )
      .auth(listener.accessToken, { type: "bearer" })
      .send({
        events: [
          { type: "screen_view", name: "playlists", occurredAt },
          { type: "lifecycle", name: "app.paused", occurredAt },
          { type: "interaction", name: "playlist.share_opened", occurredAt },
        ],
      })
      .expect(202);
    expect(JSON.parse(response.text)).toEqual({ accepted: 3 });

    const [screen] = await rows(AUDIT_ACTIONS.ClientScreenView);
    const [lifecycle] = await rows(AUDIT_ACTIONS.ClientLifecycle);
    const [interaction] = await rows(AUDIT_ACTIONS.ClientInteraction);
    for (const row of [screen, lifecycle, interaction]) {
      expect(row?.actorUserId).toBe(listener.id);
      expectClient(row!);
    }
    expect(screen?.metadata).toEqual({ name: "playlists", occurredAt });
    expect(lifecycle?.metadata).toMatchObject({ name: "app.paused" });
  });

  it("accepts anonymous pre-login events but rejects an invalid bearer token", async () => {
    await withHeaders(request(server).post("/v1/telemetry/events"))
      .send({
        events: [
          {
            type: "screen_view",
            name: "welcome",
            occurredAt: new Date().toISOString(),
          },
        ],
      })
      .expect(202);
    const [anonymous] = await rows(AUDIT_ACTIONS.ClientScreenView);
    expect(anonymous?.actorUserId).toBeNull();
    expectClient(anonymous!);

    await withHeaders(request(server).post("/v1/telemetry/events"))
      .set("authorization", "Bearer not-a-real-token")
      .send({
        events: [
          {
            type: "screen_view",
            name: "home",
            occurredAt: new Date().toISOString(),
          },
        ],
      })
      .expect(401);
    expect(await rows(AUDIT_ACTIONS.ClientScreenView)).toHaveLength(1);
  });

  it("rejects free-text names and oversized batches, and logs the rejection", async () => {
    const occurredAt = new Date().toISOString();
    await withHeaders(request(server).post("/v1/telemetry/events"))
      .send({
        events: [{ type: "screen_view", name: "Hello Alice!", occurredAt }],
      })
      .expect(400);
    await withHeaders(request(server).post("/v1/telemetry/events"))
      .send({
        events: Array.from({ length: 26 }, () => ({
          type: "lifecycle",
          name: "app.resumed",
          occurredAt,
        })),
      })
      .expect(400);
    expect(await rows(AUDIT_ACTIONS.ClientLifecycle)).toHaveLength(0);
    const rejected = await rows(AUDIT_ACTIONS.ClientTelemetry);
    expect(rejected).toHaveLength(2);
    expect(rejected.every((row) => row.outcome === "denied")).toBe(true);
  });

  it("records successful and denied reads with the route template, not raw IDs", async () => {
    const listener = await user();
    await withHeaders(request(server).get("/v1/playlists/mine"))
      .auth(listener.accessToken, { type: "bearer" })
      .expect(200);
    await withHeaders(request(server).get(`/v1/playlists/${randomUUID()}`))
      .auth(listener.accessToken, { type: "bearer" })
      .expect(404);
    await withHeaders(request(server).get("/v1/playlists/mine")).expect(401);
    await request(server).get("/v1/health").expect(200);

    const reads = await rows(AUDIT_ACTIONS.ApiRead);
    expect(reads.map((row) => [row.outcome, row.actorUserId])).toEqual([
      ["success", listener.id],
      ["denied", listener.id],
      ["denied", null],
    ]);
    expect(reads[0]?.metadata).toEqual({ route: "/v1/playlists/mine" });
    expect(reads[1]?.metadata).toMatchObject({ statusCode: 404 });
    reads.forEach(expectClient);
  });
});
