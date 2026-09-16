import { randomUUID } from "node:crypto";
import { type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import { DataSource } from "typeorm";
import request, { type Test as HttpTest } from "supertest";
import { AppModule } from "../../src/app.module";
import { configureApplication } from "../../src/bootstrap";
import {
  EMAIL_SENDER,
  type EmailMessage,
  type EmailSender,
} from "../../src/notifications/email-sender";
import { AuthTokensDto } from "../../src/auth/dto/auth.dto";
import { AccountStatus } from "../../src/auth/auth.constants";
import { UserEntity } from "../../src/auth/entities/user.entity";
import { VoteEventsService } from "../../src/vote-events/vote-events.service";
import { ProvidersService } from "../../src/providers/providers.service";
import { DemoProvider } from "../../src/providers/demo.provider";
import {
  VoteAdvanceEntity,
  VoteEntity,
  VoteOutboxEntity,
} from "../../src/vote-events/entities/vote-event.entity";

class Mail implements EmailSender {
  messages: EmailMessage[] = [];
  send(message: EmailMessage): Promise<void> {
    this.messages.push(message);
    return Promise.resolve();
  }
}
const headers = {
  "x-installation-id": "vote-test",
  "x-client-platform": "android",
  "x-client-device": "test",
  "x-client-app-version": "test",
};
function withHeaders(test: HttpTest): HttpTest {
  return test.set(headers);
}
function token(mail: Mail): string {
  const match = mail.messages
    .at(-1)
    ?.text.match(/[0-9a-f-]{36}\.[A-Za-z0-9_-]{40,}/i);
  if (!match) throw new Error("verification token missing");
  return match[0];
}

describe("Track Vote PostgreSQL integration", () => {
  let app: INestApplication;
  let server: Parameters<typeof request>[0];
  let db: DataSource;
  let mail: Mail;
  let trackId: string;
  beforeAll(async () => {
    mail = new Mail();
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] })
      .overrideProvider(EMAIL_SENDER)
      .useValue(mail)
      .compile();
    app = moduleRef.createNestApplication();
    configureApplication(app);
    await app.init();
    server = app.getHttpServer() as Parameters<typeof request>[0];
    db = app.get(DataSource);
    const providerTrack = (await app.get(DemoProvider).searchTracks("blue"))[0];
    if (!providerTrack) throw new Error("DemoProvider fixture missing");
    const track = await app
      .get(ProvidersService)
      .resolveCanonical("demo", providerTrack);
    trackId = String(track.id);
  });
  afterAll(async () => app.close());
  beforeEach(async () => {
    mail.messages = [];
    await db.query(
      "TRUNCATE TABLE users, audit_logs, outbox_events RESTART IDENTITY CASCADE",
    );
  });
  async function user(): Promise<{ id: string; accessToken: string }> {
    const email = `${randomUUID()}@example.com`;
    const registration = await withHeaders(
      request(server).post("/v1/auth/register"),
    )
      .send({ email, password: "correct-horse-battery-staple" })
      .expect(202);
    const verification = token(mail);
    await withHeaders(request(server).post("/v1/auth/email/verify"))
      .send({
        token: verification,
        registrationProof: (
          JSON.parse(registration.text) as { registrationProof: string }
        ).registrationProof,
      })
      .expect(200);
    const login = await withHeaders(request(server).post("/v1/auth/login"))
      .send({ email, password: "correct-horse-battery-staple" })
      .expect(200);
    const loginBody = JSON.parse(login.text) as AuthTokensDto;
    return { id: loginBody.user.id, accessToken: loginBody.accessToken };
  }
  it("keeps a repeated advance mutation idempotent", async () => {
    const host = await user();
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ title: "Race", visibility: "public", votingPolicy: "everyone" })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/suggestions`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ canonicalTrackId: trackId })
      .expect(201);
    const mutation = randomUUID();
    const first = await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/advance`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ clientMutationId: mutation })
      .expect(200);
    const second = await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/advance`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ clientMutationId: mutation })
      .expect(200);
    const firstBody = JSON.parse(first.text) as { advanceId: string };
    const secondBody = JSON.parse(second.text) as { advanceId: string };
    expect(secondBody.advanceId).toBe(firstBody.advanceId);
    expect(await db.getRepository(VoteAdvanceEntity).countBy({ eventId })).toBe(
      1,
    );
  });
  it("does not expose a private invited event after host blocks the invitee", async () => {
    const host = await user();
    const guest = await user();
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({
        title: "Private",
        visibility: "private",
        votingPolicy: "everyone",
      })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    const guestId = guest.id;
    await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/invitations/${guestId}`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .expect(204);
    expect(
      (
        await withHeaders(request(server).get("/v1/vote-events")).set(
          "authorization",
          `Bearer ${guest.accessToken}`,
        )
      ).body,
    ).toEqual(
      expect.arrayContaining([expect.objectContaining({ id: eventId })]),
    );
    await withHeaders(request(server).post(`/v1/friends/blocks/${guestId}`))
      .set("authorization", `Bearer ${host.accessToken}`)
      .expect(204);
    expect(
      (
        await withHeaders(request(server).get("/v1/vote-events")).set(
          "authorization",
          `Bearer ${guest.accessToken}`,
        )
      ).body,
    ).not.toEqual(
      expect.arrayContaining([expect.objectContaining({ id: eventId })]),
    );
    await withHeaders(request(server).get(`/v1/vote-events/${eventId}`))
      .set("authorization", `Bearer ${guest.accessToken}`)
      .expect(404);
  });
  it("deduplicates votes without duplicate rows or outbox events", async () => {
    const host = await user();
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ title: "Votes" })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    const suggestion = await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/suggestions`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ canonicalTrackId: trackId })
      .expect(201);
    const suggestionId = (JSON.parse(suggestion.text) as { id: string }).id;
    await withHeaders(
      request(server).post(
        `/v1/vote-events/${eventId}/suggestions/${suggestionId}/votes`,
      ),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({})
      .expect(200);
    await withHeaders(
      request(server).post(
        `/v1/vote-events/${eventId}/suggestions/${suggestionId}/votes`,
      ),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({})
      .expect(200);
    expect(await db.getRepository(VoteEntity).countBy({ suggestionId })).toBe(
      1,
    );
    expect(
      await db
        .getRepository(VoteOutboxEntity)
        .countBy({ topic: "vote.ranking_changed" }),
    ).toBe(1);
  });

  it("converges concurrent same-track suggestions and advances", async () => {
    const host = await user();
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ title: "Concurrent" })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    const suggestions = await Promise.all(
      Array.from({ length: 20 }, () =>
        withHeaders(
          request(server).post(`/v1/vote-events/${eventId}/suggestions`),
        )
          .set("authorization", `Bearer ${host.accessToken}`)
          .send({ canonicalTrackId: trackId }),
      ),
    );
    expect(suggestions.every((response) => response.status < 500)).toBe(true);
    expect(
      await db.query(
        "SELECT count(*)::int AS count FROM vote_suggestions WHERE event_id=$1",
        [eventId],
      ),
    ).toEqual([{ count: 1 }]);
    const mutation = randomUUID();
    const advances = await Promise.all(
      Array.from({ length: 10 }, () =>
        withHeaders(request(server).post(`/v1/vote-events/${eventId}/advance`))
          .set("authorization", `Bearer ${host.accessToken}`)
          .send({ clientMutationId: mutation }),
      ),
    );
    expect(advances.every((response) => response.status < 500)).toBe(true);
    expect(await db.getRepository(VoteAdvanceEntity).countBy({ eventId })).toBe(
      1,
    );
  });

  it("counts 50 distinct PostgreSQL-authorized voters exactly once", async () => {
    const host = await user();
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ title: "Fifty voters" })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    const suggestion = await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/suggestions`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ canonicalTrackId: trackId })
      .expect(201);
    const suggestionId = (JSON.parse(suggestion.text) as { id: string }).id;
    const voters = Array.from({ length: 50 }, () => {
      const email = `${randomUUID()}@example.com`;
      return {
        id: randomUUID(),
        email,
        emailNormalized: email.toLowerCase(),
        status: AccountStatus.Active,
        emailVerifiedAt: new Date(),
      };
    });
    await db.getRepository(UserEntity).save(voters);
    const service = app.get(VoteEventsService);
    const client = {
      installationId: "concurrency",
      platform: "test",
      device: "test",
      appVersion: "test",
      requestId: "concurrency",
      ipAddress: "127.0.0.1",
    };
    await Promise.all(
      voters.map((voter) =>
        service.vote(voter.id, eventId, suggestionId, {}, client),
      ),
    );
    expect(await db.getRepository(VoteEntity).countBy({ suggestionId })).toBe(
      50,
    );
  });
});
