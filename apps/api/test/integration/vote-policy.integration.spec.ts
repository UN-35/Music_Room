import { randomUUID } from "node:crypto";

import { type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import request, { type Test as HttpTest } from "supertest";
import { DataSource } from "typeorm";

import { AppModule } from "../../src/app.module";
import { configureApplication } from "../../src/bootstrap";
import {
  EMAIL_SENDER,
  type EmailMessage,
  type EmailSender,
} from "../../src/notifications/email-sender";
import { DemoProvider } from "../../src/providers/demo.provider";
import { ProvidersService } from "../../src/providers/providers.service";

class Mail implements EmailSender {
  messages: EmailMessage[] = [];
  send(message: EmailMessage): Promise<void> {
    this.messages.push(message);
    return Promise.resolve();
  }
}

const clientHeaders = {
  "x-installation-id": "vote-policy-test",
  "x-client-platform": "android",
  "x-client-device": "test",
  "x-client-app-version": "test",
};

interface TestUser {
  id: string;
  accessToken: string;
}

// 42 Paris, used as the event venue for the location-and-time policy.
const VENUE = { latitude: 48.8966, longitude: 2.3185 };

/**
 * Subject V.2.1: visibility defaults to public, the voting license defaults to
 * everyone, private events are invitation-only, and a license can restrict voting to
 * invited users or to a place and time window. Server time is authoritative.
 */
describe("Track Vote visibility and voting licenses with PostgreSQL", () => {
  let app: INestApplication;
  let server: Parameters<typeof request>[0];
  let mail: Mail;
  let dataSource: DataSource;
  let trackId: string;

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
    const providerTrack = (await app.get(DemoProvider).searchTracks("blue"))[0];
    if (!providerTrack) throw new Error("DemoProvider fixture missing");
    trackId = String(
      (await app.get(ProvidersService).resolveCanonical("demo", providerTrack))
        .id,
    );
  });

  afterAll(async () => app.close());

  beforeEach(async () => {
    mail.messages = [];
    await dataSource.query(
      "TRUNCATE TABLE users, audit_logs, outbox_events RESTART IDENTITY CASCADE",
    );
  });

  function as(user: TestUser, test: HttpTest): HttpTest {
    return test
      .set(clientHeaders)
      .set("authorization", `Bearer ${user.accessToken}`);
  }

  async function user(): Promise<TestUser> {
    const email = `${randomUUID()}@example.test`;
    const registration = await request(server)
      .post("/v1/auth/register")
      .set(clientHeaders)
      .send({ email, password: "correct-horse-battery-staple" })
      .expect(202);
    const message = [...mail.messages].reverse().find((m) => m.to === email);
    const token = message?.text.match(
      /[0-9a-f-]{36}\.[A-Za-z0-9_-]{40,}/i,
    )?.[0];
    if (!token) throw new Error("Verification token missing");
    await request(server)
      .post("/v1/auth/email/verify")
      .set(clientHeaders)
      .send({
        token,
        registrationProof: (
          JSON.parse(registration.text) as { registrationProof: string }
        ).registrationProof,
      })
      .expect(200);
    const login = await request(server)
      .post("/v1/auth/login")
      .set(clientHeaders)
      .send({ email, password: "correct-horse-battery-staple" })
      .expect(200);
    const body = JSON.parse(login.text) as {
      user: { id: string };
      accessToken: string;
    };
    return { id: body.user.id, accessToken: body.accessToken };
  }

  async function createEvent(
    host: TestUser,
    body: Record<string, unknown>,
  ): Promise<Record<string, unknown>> {
    const response = await as(host, request(server).post("/v1/vote-events"))
      .send(body)
      .expect(201);
    return JSON.parse(response.text) as Record<string, unknown>;
  }

  async function suggest(
    actor: TestUser,
    eventId: string,
    location?: Record<string, unknown>,
  ): Promise<request.Response> {
    return as(
      actor,
      request(server).post(`/v1/vote-events/${eventId}/suggestions`),
    ).send({ canonicalTrackId: trackId, ...(location ? { location } : {}) });
  }

  async function vote(
    actor: TestUser,
    eventId: string,
    suggestionId: string,
    location?: Record<string, unknown>,
  ): Promise<request.Response> {
    return as(
      actor,
      request(server).post(
        `/v1/vote-events/${eventId}/suggestions/${suggestionId}/votes`,
      ),
    ).send(location ? { location } : {});
  }

  async function discoverIds(viewer: TestUser): Promise<string[]> {
    const response = await as(viewer, request(server).get("/v1/vote-events"))
      .send()
      .expect(200);
    return (JSON.parse(response.text) as Array<{ id: string }>).map(
      (event) => event.id,
    );
  }

  function code(response: request.Response): unknown {
    return (JSON.parse(response.text) as { code?: unknown }).code;
  }

  /** A position `meters` north of the venue, captured `ageSeconds` ago. */
  function at(
    meters: number,
    { ageSeconds = 5, accuracy = 15 } = {},
  ): Record<string, unknown> {
    return {
      latitude: VENUE.latitude + meters / 111_320,
      longitude: VENUE.longitude,
      accuracy,
      capturedAt: new Date(Date.now() - ageSeconds * 1000).toISOString(),
    };
  }

  function window(
    startOffsetMs: number,
    endOffsetMs: number,
  ): { startsAt: string; endsAt: string } {
    return {
      startsAt: new Date(Date.now() + startOffsetMs).toISOString(),
      endsAt: new Date(Date.now() + endOffsetMs).toISOString(),
    };
  }

  it("defaults to a public event that everyone can find and vote in", async () => {
    const [host, stranger] = [await user(), await user()];
    const event = await createEvent(host, { title: "Defaults" });
    expect(event).toMatchObject({
      visibility: "public",
      votingPolicy: "everyone",
    });

    const columns: Array<{ visibility: string; voting_policy: string }> =
      await dataSource.query(
        `SELECT
         max(column_default) FILTER (WHERE column_name = 'visibility') AS visibility,
         max(column_default) FILTER (WHERE column_name = 'voting_policy') AS voting_policy
       FROM information_schema.columns WHERE table_name = 'vote_events'`,
      );
    expect(columns[0]?.visibility).toContain("public");
    expect(columns[0]?.voting_policy).toContain("everyone");

    const eventId = String(event.id);
    expect(await discoverIds(stranger)).toContain(eventId);
    const suggestion = await suggest(stranger, eventId);
    expect(suggestion.status).toBe(201);
    const suggestionId = (JSON.parse(suggestion.text) as { id: string }).id;
    expect((await vote(stranger, eventId, suggestionId)).status).toBe(200);
  });

  it("conceals a private event from everyone except invited users", async () => {
    const [host, invitee, stranger] = [
      await user(),
      await user(),
      await user(),
    ];
    const event = await createEvent(host, {
      title: "Private",
      visibility: "private",
    });
    const eventId = String(event.id);
    await as(
      host,
      request(server).post(
        `/v1/vote-events/${eventId}/invitations/${invitee.id}`,
      ),
    )
      .send()
      .expect(204);

    expect(await discoverIds(stranger)).not.toContain(eventId);
    await as(stranger, request(server).get(`/v1/vote-events/${eventId}`))
      .send()
      .expect(404);
    expect((await suggest(stranger, eventId)).status).toBe(404);

    expect(await discoverIds(invitee)).toContain(eventId);
    const suggestion = await suggest(invitee, eventId);
    expect(suggestion.status).toBe(201);
    const suggestionId = (JSON.parse(suggestion.text) as { id: string }).id;
    expect((await vote(invitee, eventId, suggestionId)).status).toBe(200);
    expect((await vote(stranger, eventId, suggestionId)).status).toBe(404);
  });

  it("restricts voting to invited users while a public event stays visible", async () => {
    const [host, invitee, stranger] = [
      await user(),
      await user(),
      await user(),
    ];
    const eventId = String(
      (
        await createEvent(host, {
          title: "Invited only",
          votingPolicy: "invited_only",
        })
      ).id,
    );
    await as(
      host,
      request(server).post(
        `/v1/vote-events/${eventId}/invitations/${invitee.id}`,
      ),
    )
      .send()
      .expect(204);

    expect(await discoverIds(stranger)).toContain(eventId);
    const denied = await suggest(stranger, eventId);
    expect(denied.status).toBe(403);
    expect(code(denied)).toBe("VOTE_NOT_ALLOWED");

    const suggestion = await suggest(invitee, eventId);
    expect(suggestion.status).toBe(201);
    const suggestionId = (JSON.parse(suggestion.text) as { id: string }).id;
    expect((await vote(invitee, eventId, suggestionId)).status).toBe(200);
    const strangerVote = await vote(stranger, eventId, suggestionId);
    expect(strangerVote.status).toBe(403);
    expect(code(strangerVote)).toBe("VOTE_NOT_ALLOWED");
  });

  it("requires a complete, valid place and time window to create a location event", async () => {
    const host = await user();
    const missing = await as(host, request(server).post("/v1/vote-events"))
      .send({ title: "Missing", votingPolicy: "location_and_time" })
      .expect(400);
    expect(code(missing)).toBe("LOCATION_POLICY_REQUIRED");

    const inverted = await as(host, request(server).post("/v1/vote-events"))
      .send({
        title: "Inverted",
        votingPolicy: "location_and_time",
        centerLatitude: VENUE.latitude,
        centerLongitude: VENUE.longitude,
        radiusMeters: 200,
        ...window(3_600_000, -3_600_000),
      })
      .expect(400);
    expect(code(inverted)).toBe("INVALID_TIME_WINDOW");
  });

  it("accepts votes only inside the radius, during the window, with a fresh and accurate fix", async () => {
    const [host, guest] = [await user(), await user()];
    const eventId = String(
      (
        await createEvent(host, {
          title: "Rooftop party",
          votingPolicy: "location_and_time",
          centerLatitude: VENUE.latitude,
          centerLongitude: VENUE.longitude,
          radiusMeters: 200,
          locationFreshnessSeconds: 60,
          maxAccuracyMeters: 50,
          ...window(-3_600_000, 3_600_000),
        })
      ).id,
    );

    const suggestion = await suggest(guest, eventId, at(150));
    expect(suggestion.status).toBe(201);
    const suggestionId = (JSON.parse(suggestion.text) as { id: string }).id;

    const rejected: Array<[string, Record<string, unknown> | undefined]> = [
      ["no location", undefined],
      ["outside the radius", at(400)],
      ["stale fix", at(10, { ageSeconds: 120 })],
      ["fix from the future", at(10, { ageSeconds: -120 })],
      ["inaccurate fix", at(10, { accuracy: 80 })],
    ];
    for (const [reason, location] of rejected) {
      const response = await vote(guest, eventId, suggestionId, location);
      expect({ reason, status: response.status, code: code(response) }).toEqual(
        {
          reason,
          status: 403,
          code: "VOTE_NOT_ALLOWED",
        },
      );
    }

    const accepted = await vote(guest, eventId, suggestionId, at(150));
    expect(accepted.status).toBe(200);
    const queue = await as(
      guest,
      request(server).get(`/v1/vote-events/${eventId}/queue`),
    )
      .send()
      .expect(200);
    expect(queue.text).toContain(suggestionId);
  });

  it("uses server time: votes are rejected before the window opens and after it closes", async () => {
    const [host, guest] = [await user(), await user()];
    const base = {
      votingPolicy: "location_and_time",
      centerLatitude: VENUE.latitude,
      centerLongitude: VENUE.longitude,
      radiusMeters: 200,
    };
    const upcoming = String(
      (
        await createEvent(host, {
          title: "Tomorrow",
          ...base,
          ...window(86_400_000, 90_000_000),
        })
      ).id,
    );
    const finished = String(
      (
        await createEvent(host, {
          title: "Yesterday",
          ...base,
          ...window(-90_000_000, -86_400_000),
        })
      ).id,
    );
    for (const eventId of [upcoming, finished]) {
      const response = await suggest(guest, eventId, at(0));
      expect(response.status).toBe(403);
      expect(code(response)).toBe("VOTE_NOT_ALLOWED");
    }
  });
});
