import { randomUUID } from "node:crypto";
import { type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import { DataSource } from "typeorm";
import request, { type Test as HttpTest } from "supertest";
import { AppModule } from "../../src/app.module";
import { AuditService } from "../../src/audit/audit.service";
import { configureApplication } from "../../src/bootstrap";
import {
  EMAIL_SENDER,
  type EmailMessage,
  type EmailSender,
} from "../../src/notifications/email-sender";
import { AuthTokensDto } from "../../src/auth/dto/auth.dto";
import { ProvidersService } from "../../src/providers/providers.service";
import { DemoProvider } from "../../src/providers/demo.provider";
import {
  VoteAdvanceEntity,
  VoteEntity,
  VoteEventInvitationEntity,
  VoteOutboxEntity,
  VoteSuggestionEntity,
} from "../../src/vote-events/entities/vote-event.entity";
import { VoteEventsService } from "../../src/vote-events/vote-events.service";
import { AutoplayWorker } from "../../src/vote-events/autoplay.worker";
import {
  PlaybackDeviceEntity,
  ProviderConnectionEntity,
} from "../../src/providers/entities/provider.entity";
import { VoteEventEntity } from "../../src/vote-events/entities/vote-event.entity";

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
function token(mail: Mail, email?: string): string {
  const message = email
    ? [...mail.messages].reverse().find((item) => item.to === email)
    : mail.messages.at(-1);
  const match = message?.text.match(/[0-9a-f-]{36}\.[A-Za-z0-9_-]{40,}/i);
  if (!match) throw new Error("verification token missing");
  return match[0];
}

function deferred(): { promise: Promise<void>; resolve: () => void } {
  let resolve!: () => void;
  const promise = new Promise<void>((complete) => {
    resolve = complete;
  });
  return { promise, resolve };
}

describe("Track Vote PostgreSQL integration", () => {
  let app: INestApplication;
  let server: Parameters<typeof request>[0];
  let db: DataSource;
  let mail: Mail;
  let audit: AuditService;
  let voteEvents: VoteEventsService;
  let trackId: string;
  let secondTrackId: string;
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
    db = app.get(DataSource);
    audit = app.get(AuditService);
    voteEvents = app.get(VoteEventsService);
    const providerTrack = (await app.get(DemoProvider).searchTracks("blue"))[0];
    if (!providerTrack) throw new Error("DemoProvider fixture missing");
    const track = await app
      .get(ProvidersService)
      .resolveCanonical("demo", providerTrack);
    trackId = String(track.id);
    const secondProviderTrack = (
      await app.get(DemoProvider).searchTracks("static")
    )[0];
    if (!secondProviderTrack) throw new Error("Second Demo fixture missing");
    secondTrackId = String(
      (
        await app
          .get(ProvidersService)
          .resolveCanonical("demo", secondProviderTrack)
      ).id,
    );
  });
  afterAll(async () => app.close());
  beforeEach(async () => {
    mail.messages = [];
    await db.query(
      "TRUNCATE TABLE users, audit_logs, outbox_events RESTART IDENTITY CASCADE",
    );
  });
  async function user(): Promise<{
    id: string;
    accessToken: string;
    email: string;
  }> {
    const email = `${randomUUID()}@example.com`;
    const registration = await withHeaders(
      request(server).post("/v1/auth/register"),
    )
      .send({ email, password: "correct-horse-battery-staple" })
      .expect(202);
    const verification = token(mail, email);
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
    return { id: loginBody.user.id, accessToken: loginBody.accessToken, email };
  }
  it("plays the live #1 each time a song ends, and stops on request", async () => {
    const host = await user();
    const voter = await user();
    const auth = (who: { accessToken: string }): Record<string, string> => ({
      authorization: `Bearer ${who.accessToken}`,
    });
    const connection = await db.getRepository(ProviderConnectionEntity).save({
      userId: host.id,
      provider: "demo",
      status: "connected",
      providerSubject: null,
      scopes: [],
      encryptedAccessToken: null,
      encryptedRefreshToken: null,
      tokenExpiresAt: null,
    });
    const device = await db.getRepository(PlaybackDeviceEntity).save({
      connectionId: connection.id,
      providerDeviceId: "demo-device-living-room",
      displayName: "Living room",
      deviceType: "speaker",
      isAvailable: true,
      canPlay: true,
      lastSyncError: null,
      lastSyncedAt: new Date(),
      playbackStatus: "stopped",
      canonicalTrackId: null,
      positionMs: 0,
    });
    const thirdProviderTrack = (
      await app.get(DemoProvider).searchTracks("fire")
    )[0]!;
    const thirdTrackId = String(
      (
        await app
          .get(ProvidersService)
          .resolveCanonical("demo", thirdProviderTrack)
      ).id,
    );
    const created = await withHeaders(request(server).post("/v1/vote-events"))
      .set(auth(host))
      .send({ title: "Autoplay", playbackDeviceId: device.id })
      .expect(201);
    const eventId = (JSON.parse(created.text) as { id: string }).id;
    const suggestionIds: Record<string, string> = {};
    for (const canonicalTrackId of [trackId, secondTrackId, thirdTrackId]) {
      const response = await withHeaders(
        request(server).post(`/v1/vote-events/${eventId}/suggestions`),
      )
        .set(auth(host))
        .send({ canonicalTrackId })
        .expect(201);
      suggestionIds[canonicalTrackId] = (
        JSON.parse(response.text) as { id: string }
      ).id;
    }
    const vote = (
      who: { accessToken: string },
      canonicalTrackId: string,
    ): HttpTest =>
      withHeaders(
        request(server).post(
          `/v1/vote-events/${eventId}/suggestions/${suggestionIds[canonicalTrackId]}/votes`,
        ),
      )
        .set(auth(who))
        .send({})
        .expect(200);
    const playingTrack = async (): Promise<string | null> =>
      (
        await db.getRepository(PlaybackDeviceEntity).findOneByOrFail({
          id: device.id,
        })
      ).canonicalTrackId;
    const advances = (): Promise<number> =>
      db.getRepository(VoteAdvanceEntity).countBy({ eventId });

    // Only the host may press Play.
    await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/autoplay`),
    )
      .set(auth(voter))
      .send({ clientMutationId: randomUUID() })
      .expect(403);

    // Play starts the current #1 (the voted second track).
    await vote(host, secondTrackId);
    const started = await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/autoplay`),
    )
      .set(auth(host))
      .send({ clientMutationId: randomUUID() })
      .expect(200);
    const startedBody = JSON.parse(started.text) as {
      playbackStatus: string;
      queue: { autoplayEnabled: boolean; nowPlaying: { id: string } };
    };
    expect(startedBody.playbackStatus).toBe("succeeded");
    expect(startedBody.queue.autoplayEnabled).toBe(true);
    expect(startedBody.queue.nowPlaying.id).toBe(suggestionIds[secondTrackId]);
    expect(await playingTrack()).toBe(secondTrackId);

    const worker = app.get(AutoplayWorker);
    const later = (ms: number): Date => new Date(Date.now() + ms);
    // Mid-song the worker leaves playback alone.
    expect(await worker.tick(later(10_000))).toBe(1);
    expect(await advances()).toBe(1);

    // A vote during the song decides what comes next.
    await vote(voter, thirdTrackId);
    // Static Gardens is 248 s long; once it has passed, the live #1 plays.
    expect(await worker.tick(later(260_000))).toBe(1);
    expect(await advances()).toBe(2);
    expect(await playingTrack()).toBe(thirdTrackId);
    const queue = await voteEvents.queue(host.id, eventId);
    expect((queue.nowPlaying as { id: string }).id).toBe(
      suggestionIds[thirdTrackId],
    );

    // Stop ends autoplay and pauses the device; later ticks do nothing.
    const stopped = await withHeaders(
      request(server).delete(`/v1/vote-events/${eventId}/autoplay`),
    )
      .set(auth(host))
      .expect(200);
    expect(JSON.parse(stopped.text)).toMatchObject({
      autoplayEnabled: false,
      nowPlaying: null,
    });
    expect(
      (
        await db.getRepository(PlaybackDeviceEntity).findOneByOrFail({
          id: device.id,
        })
      ).playbackStatus,
    ).toBe("paused");
    expect(await worker.tick(later(10_000_000))).toBe(0);
    expect(await advances()).toBe(2);
    expect(
      (await db.getRepository(VoteEventEntity).findOneByOrFail({ id: eventId }))
        .autoplayEnabled,
    ).toBe(false);
  });

  it("shows now playing only while the event's song is on the device", async () => {
    const host = await user();
    const auth = { authorization: `Bearer ${host.accessToken}` };
    const connection = await db.getRepository(ProviderConnectionEntity).save({
      userId: host.id,
      provider: "demo",
      status: "connected",
      providerSubject: null,
      scopes: [],
      encryptedAccessToken: null,
      encryptedRefreshToken: null,
      tokenExpiresAt: null,
    });
    const device = await db.getRepository(PlaybackDeviceEntity).save({
      connectionId: connection.id,
      providerDeviceId: "demo-device-headphones",
      displayName: "Headphones",
      deviceType: "headphones",
      isAvailable: true,
      canPlay: true,
      lastSyncError: null,
      lastSyncedAt: new Date(),
      playbackStatus: "stopped",
      canonicalTrackId: null,
      positionMs: 0,
    });
    const created = await withHeaders(request(server).post("/v1/vote-events"))
      .set(auth)
      .send({ title: "Now playing", playbackDeviceId: device.id })
      .expect(201);
    const eventId = (JSON.parse(created.text) as { id: string }).id;
    const suggest = async (canonicalTrackId: string): Promise<void> => {
      await withHeaders(
        request(server).post(`/v1/vote-events/${eventId}/suggestions`),
      )
        .set(auth)
        .send({ canonicalTrackId })
        .expect(201);
    };
    const nowPlaying = async (): Promise<{
      nowPlaying: unknown;
      nowPlayingStatus: unknown;
      autoplayEnabled: unknown;
    }> =>
      (await voteEvents.queue(host.id, eventId)) as {
        nowPlaying: unknown;
        nowPlayingStatus: unknown;
        autoplayEnabled: unknown;
      };
    const worker = app.get(AutoplayWorker);
    const later = (ms: number): Date => new Date(Date.now() + ms);

    // A skip without autoplay plays a song: shown while it lasts, gone after.
    await suggest(trackId);
    await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/advance`),
    )
      .set(auth)
      .send({ clientMutationId: randomUUID() })
      .expect(200);
    const skipped = await nowPlaying();
    expect(
      (skipped.nowPlaying as { canonicalTrackId: string }).canonicalTrackId,
    ).toBe(trackId);
    expect(skipped).toMatchObject({
      nowPlayingStatus: "playing",
      autoplayEnabled: false,
    });
    // Blue Hour is 214 s.
    expect(await worker.tick(later(230_000))).toBe(1);
    expect(await nowPlaying()).toMatchObject({
      nowPlaying: null,
      nowPlayingStatus: null,
    });

    // Live, the last song ends with an empty queue: still live, nothing on.
    await suggest(secondTrackId);
    await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/autoplay`),
    )
      .set(auth)
      .send({ clientMutationId: randomUUID() })
      .expect(200);
    expect((await nowPlaying()).nowPlaying).not.toBeNull();
    expect(await worker.tick(later(260_000))).toBe(1);
    expect(await nowPlaying()).toMatchObject({
      nowPlaying: null,
      autoplayEnabled: true,
    });

    // A new suggestion starts playing; then it is skipped in the Spotify
    // app mid-song: that counts as the song ending (nothing left to play).
    const fire = (await app.get(DemoProvider).searchTracks("fire"))[0]!;
    const fireTrackId = String(
      (await app.get(ProvidersService).resolveCanonical("demo", fire)).id,
    );
    await suggest(fireTrackId);
    // The empty queue is rechecked 5 s after the last look.
    expect(await worker.tick(later(270_000))).toBe(1);
    const resumed = await nowPlaying();
    expect(
      (resumed.nowPlaying as { canonicalTrackId: string }).canonicalTrackId,
    ).toBe(fireTrackId);
    expect(resumed.autoplayEnabled).toBe(true);
    const advancesBefore = await db
      .getRepository(VoteAdvanceEntity)
      .countBy({ eventId });
    await app.get(ProvidersService).command(
      host.id,
      device.id,
      { action: "next" },
      {
        installationId: "other-app",
        platform: "test",
        device: "test",
        appVersion: "test",
        requestId: "takeover",
        ipAddress: "127.0.0.1",
      },
    );
    expect(await worker.tick(later(30_000))).toBe(1);
    expect(await nowPlaying()).toMatchObject({
      nowPlaying: null,
      autoplayEnabled: true,
    });
    expect(await db.getRepository(VoteAdvanceEntity).countBy({ eventId })).toBe(
      advancesBefore,
    );
  });

  it("lets the host change or remove the playback device when editing", async () => {
    const host = await user();
    const other = await user();
    const saveDevice = async (ownerId: string): Promise<string> => {
      const connection = await db.getRepository(ProviderConnectionEntity).save({
        userId: ownerId,
        provider: "demo",
        status: "connected",
        providerSubject: null,
        scopes: [],
        encryptedAccessToken: null,
        encryptedRefreshToken: null,
        tokenExpiresAt: null,
      });
      return (
        await db.getRepository(PlaybackDeviceEntity).save({
          connectionId: connection.id,
          providerDeviceId: "demo-device-living-room",
          displayName: "Living room",
          deviceType: "speaker",
          isAvailable: true,
          canPlay: true,
          lastSyncError: null,
          lastSyncedAt: new Date(),
          playbackStatus: "stopped",
          canonicalTrackId: null,
          positionMs: 0,
        })
      ).id;
    };
    const hostDevice = await saveDevice(host.id);
    const otherDevice = await saveDevice(other.id);
    const created = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ title: "No device yet" })
      .expect(201);
    const eventId = (JSON.parse(created.text) as { id: string }).id;
    const patch = (body: object): HttpTest =>
      withHeaders(request(server).patch(`/v1/vote-events/${eventId}`))
        .set("authorization", `Bearer ${host.accessToken}`)
        .send(body);
    const stored = async (): Promise<VoteEventEntity> =>
      db.getRepository(VoteEventEntity).findOneByOrFail({ id: eventId });

    // Someone else's device is not the host's to use.
    await patch({ playbackDeviceId: otherDevice }).expect(404);
    expect((await stored()).playbackDeviceId).toBeNull();

    const set = await patch({ playbackDeviceId: hostDevice }).expect(200);
    expect(
      (JSON.parse(set.text) as { playbackDeviceId: string }).playbackDeviceId,
    ).toBe(hostDevice);

    // Changing the device while live stops autoplay; other fields survive.
    await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/suggestions`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ canonicalTrackId: trackId })
      .expect(201);
    await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/autoplay`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ clientMutationId: randomUUID() })
      .expect(200);
    expect((await stored()).autoplayEnabled).toBe(true);
    await patch({ playbackDeviceId: null }).expect(200);
    const cleared = await stored();
    expect(cleared.playbackDeviceId).toBeNull();
    expect(cleared.autoplayEnabled).toBe(false);
    expect(cleared.title).toBe("No device yet");
  });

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
    const beforeVote = await voteEvents.queue(host.id, eventId);
    expect(beforeVote.suggestions).toEqual([
      expect.objectContaining({ id: suggestionId, hasVoted: false }),
    ]);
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
    expect((await voteEvents.queue(host.id, eventId)).suggestions).toEqual([
      expect.objectContaining({ id: suggestionId, hasVoted: true }),
    ]);
    const guest = await user();
    expect((await voteEvents.queue(guest.id, eventId)).suggestions).toEqual([
      expect.objectContaining({ id: suggestionId, hasVoted: false }),
    ]);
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
    const voters: Array<{ id: string; accessToken: string; email: string }> =
      [];
    for (let index = 0; index < 50; index += 1) voters.push(await user());
    const votes = await Promise.all(
      voters.map((voter) =>
        withHeaders(
          request(server).post(
            `/v1/vote-events/${eventId}/suggestions/${suggestionId}/votes`,
          ),
        )
          .set("authorization", `Bearer ${voter.accessToken}`)
          .send({}),
      ),
    );
    expect(votes.every((response) => response.status === 200)).toBe(true);
    expect(await db.getRepository(VoteEntity).countBy({ suggestionId })).toBe(
      50,
    );
  });

  it("retains simultaneous suggestions for different canonical tracks", async () => {
    const host = await user();
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ title: "Different tracks" })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    const responses = await Promise.all(
      [trackId, secondTrackId].flatMap((canonicalTrackId) =>
        Array.from({ length: 5 }, () =>
          withHeaders(
            request(server).post(`/v1/vote-events/${eventId}/suggestions`),
          )
            .set("authorization", `Bearer ${host.accessToken}`)
            .send({ canonicalTrackId }),
        ),
      ),
    );
    expect(responses.every((response) => response.status < 500)).toBe(true);
    expect(
      await db.query(
        "SELECT count(*)::int AS count FROM vote_suggestions WHERE event_id=$1",
        [eventId],
      ),
    ).toEqual([{ count: 2 }]);
  });

  it("does not lose votes submitted across different suggestions", async () => {
    const host = await user();
    const voters = await Promise.all([user(), user(), user(), user()]);
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ title: "Vote fanout" })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    const first = await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/suggestions`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ canonicalTrackId: trackId })
      .expect(201);
    const second = await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/suggestions`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ canonicalTrackId: secondTrackId })
      .expect(201);
    const suggestionIds = [
      (JSON.parse(first.text) as { id: string }).id,
      (JSON.parse(second.text) as { id: string }).id,
    ];
    const votes = await Promise.all(
      voters.map((voter, index) =>
        withHeaders(
          request(server).post(
            `/v1/vote-events/${eventId}/suggestions/${suggestionIds[index % 2]}/votes`,
          ),
        )
          .set("authorization", `Bearer ${voter.accessToken}`)
          .send({}),
      ),
    );
    expect(votes.every((response) => response.status === 200)).toBe(true);
    expect(
      await db.query(
        "SELECT count(*)::int AS count FROM vote_event_votes WHERE event_id=$1",
        [eventId],
      ),
    ).toEqual([{ count: 4 }]);
  });

  it("serializes deliberate distinct advances into different winners", async () => {
    const host = await user();
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ title: "Distinct advances" })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    for (const canonicalTrackId of [trackId, secondTrackId])
      await withHeaders(
        request(server).post(`/v1/vote-events/${eventId}/suggestions`),
      )
        .set("authorization", `Bearer ${host.accessToken}`)
        .send({ canonicalTrackId })
        .expect(201);
    const responses = await Promise.all(
      [randomUUID(), randomUUID()].map((clientMutationId) =>
        withHeaders(request(server).post(`/v1/vote-events/${eventId}/advance`))
          .set("authorization", `Bearer ${host.accessToken}`)
          .send({ clientMutationId }),
      ),
    );
    expect(responses.every((response) => response.status === 200)).toBe(true);
    const selected = responses.map(
      (response) =>
        (
          JSON.parse(response.text) as {
            selected: { id: string; canonicalTrackId: string };
          }
        ).selected,
    );
    expect(new Set(selected.map((winner) => winner.id)).size).toBe(2);
    expect(new Set(selected.map((winner) => winner.canonicalTrackId))).toEqual(
      new Set([trackId, secondTrackId]),
    );
    expect(await db.getRepository(VoteAdvanceEntity).countBy({ eventId })).toBe(
      2,
    );
  });

  it("rejects a vote submitted after its suggestion was advanced", async () => {
    const host = await user();
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ title: "Advance ordering" })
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
      request(server).post(`/v1/vote-events/${eventId}/advance`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ clientMutationId: randomUUID() })
      .expect(200);
    await withHeaders(
      request(server).post(
        `/v1/vote-events/${eventId}/suggestions/${suggestionId}/votes`,
      ),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({})
      .expect(409);
  });

  it("orders vote-before-advance through the event row lock and selects the voted winner", async () => {
    const host = await user();
    const voter = await user();
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ title: "Vote wins barrier" })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    const first = await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/suggestions`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ canonicalTrackId: trackId })
      .expect(201);
    await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/suggestions`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ canonicalTrackId: secondTrackId })
      .expect(201);
    const suggestionId = (JSON.parse(first.text) as { id: string }).id;

    const entered = deferred();
    const release = deferred();
    const internals = voteEvents as unknown as {
      authorizeParticipationLocked: (...args: unknown[]) => Promise<unknown>;
    };
    const original = internals.authorizeParticipationLocked.bind(voteEvents);
    const hook = jest
      .spyOn(internals, "authorizeParticipationLocked")
      .mockImplementation(async (...args: unknown[]) => {
        entered.resolve();
        await release.promise;
        return original(...args);
      });
    try {
      const votePromise = withHeaders(
        request(server).post(
          `/v1/vote-events/${eventId}/suggestions/${suggestionId}/votes`,
        ),
      )
        .set("authorization", `Bearer ${voter.accessToken}`)
        .send({})
        .then((response) => response);
      await entered.promise;
      const advancePromise = withHeaders(
        request(server).post(`/v1/vote-events/${eventId}/advance`),
      )
        .set("authorization", `Bearer ${host.accessToken}`)
        .send({ clientMutationId: randomUUID() })
        .then((response) => response);
      await new Promise<void>((resolve) => setImmediate(resolve));
      release.resolve();
      const [voteResponse, advanceResponse] = await Promise.all([
        votePromise,
        advancePromise,
      ]);
      expect(voteResponse.status).toBe(200);
      expect(advanceResponse.status).toBe(200);
      expect(
        (JSON.parse(advanceResponse.text) as { selected: { id: string } })
          .selected.id,
      ).toBe(suggestionId);
    } finally {
      release.resolve();
      hook.mockRestore();
    }
  });

  it("orders advance-before-vote through the event row lock and rejects the late vote", async () => {
    const host = await user();
    const voter = await user();
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ title: "Advance wins barrier" })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    const suggestion = await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/suggestions`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ canonicalTrackId: trackId })
      .expect(201);
    const suggestionId = (JSON.parse(suggestion.text) as { id: string }).id;

    const entered = deferred();
    const release = deferred();
    const internals = voteEvents as unknown as {
      ranked: (...args: unknown[]) => Promise<unknown[]>;
    };
    const original = internals.ranked.bind(voteEvents);
    const hook = jest
      .spyOn(internals, "ranked")
      .mockImplementation(async (...args: unknown[]) => {
        entered.resolve();
        await release.promise;
        return original(...args);
      });
    try {
      const advancePromise = withHeaders(
        request(server).post(`/v1/vote-events/${eventId}/advance`),
      )
        .set("authorization", `Bearer ${host.accessToken}`)
        .send({ clientMutationId: randomUUID() })
        .then((response) => response);
      await entered.promise;
      const votePromise = withHeaders(
        request(server).post(
          `/v1/vote-events/${eventId}/suggestions/${suggestionId}/votes`,
        ),
      )
        .set("authorization", `Bearer ${voter.accessToken}`)
        .send({})
        .then((response) => response);
      await new Promise<void>((resolve) => setImmediate(resolve));
      release.resolve();
      const [advanceResponse, voteResponse] = await Promise.all([
        advancePromise,
        votePromise,
      ]);
      expect(advanceResponse.status).toBe(200);
      expect(voteResponse.status).toBe(409);
      expect(await db.getRepository(VoteEntity).countBy({ suggestionId })).toBe(
        0,
      );
    } finally {
      release.resolve();
      hook.mockRestore();
    }
  });

  it("serializes invitation removal before a competing invited-only vote", async () => {
    const host = await user();
    const participant = await user();
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({
        title: "Invitation removal barrier",
        visibility: "private",
        votingPolicy: "invited_only",
      })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    await withHeaders(
      request(server).post(
        `/v1/vote-events/${eventId}/invitations/${participant.id}`,
      ),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .expect(204);
    const suggestion = await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/suggestions`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ canonicalTrackId: trackId })
      .expect(201);
    const suggestionId = (JSON.parse(suggestion.text) as { id: string }).id;

    const entered = deferred();
    const release = deferred();
    const internals = voteEvents as unknown as {
      lockEvent: (...args: unknown[]) => Promise<unknown>;
    };
    const original = internals.lockEvent.bind(voteEvents);
    const hook = jest
      .spyOn(internals, "lockEvent")
      .mockImplementation(async (...args: unknown[]) => {
        entered.resolve();
        await release.promise;
        return original(...args);
      });
    try {
      const removalPromise = withHeaders(
        request(server).delete(
          `/v1/vote-events/${eventId}/invitations/${participant.id}`,
        ),
      )
        .set("authorization", `Bearer ${host.accessToken}`)
        .then((response) => response);
      await entered.promise;
      const votePromise = withHeaders(
        request(server).post(
          `/v1/vote-events/${eventId}/suggestions/${suggestionId}/votes`,
        ),
      )
        .set("authorization", `Bearer ${participant.accessToken}`)
        .send({})
        .then((response) => response);
      await new Promise<void>((resolve) => setImmediate(resolve));
      release.resolve();
      const [removalResponse, voteResponse] = await Promise.all([
        removalPromise,
        votePromise,
      ]);
      expect(removalResponse.status).toBe(204);
      expect(voteResponse.status).toBe(404);
      expect(await db.getRepository(VoteEntity).countBy({ suggestionId })).toBe(
        0,
      );
    } finally {
      release.resolve();
      hook.mockRestore();
    }
  });

  it("makes a block win concurrent invite, suggest, and vote authorization", async () => {
    const host = await user();
    const participant = await user();
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ title: "Block barrier", visibility: "public" })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    const suggestion = await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/suggestions`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ canonicalTrackId: trackId })
      .expect(201);
    const suggestionId = (JSON.parse(suggestion.text) as { id: string }).id;

    const entered = deferred();
    const release = deferred();
    const original = audit.record.bind(audit);
    const hook = jest
      .spyOn(audit, "record")
      .mockImplementation(async (entry) => {
        if (entry.action === "friend.block") {
          entered.resolve();
          await release.promise;
        }
        return original(entry);
      });
    try {
      const blockPromise = withHeaders(
        request(server).post(`/v1/friends/blocks/${participant.id}`),
      )
        .set("authorization", `Bearer ${host.accessToken}`)
        .then((response) => response);
      await entered.promise;
      const invitePromise = withHeaders(
        request(server).post(
          `/v1/vote-events/${eventId}/invitations/${participant.id}`,
        ),
      )
        .set("authorization", `Bearer ${host.accessToken}`)
        .then((response) => response);
      const suggestPromise = withHeaders(
        request(server).post(`/v1/vote-events/${eventId}/suggestions`),
      )
        .set("authorization", `Bearer ${participant.accessToken}`)
        .send({ canonicalTrackId: secondTrackId })
        .then((response) => response);
      const votePromise = withHeaders(
        request(server).post(
          `/v1/vote-events/${eventId}/suggestions/${suggestionId}/votes`,
        ),
      )
        .set("authorization", `Bearer ${participant.accessToken}`)
        .send({})
        .then((response) => response);
      await new Promise<void>((resolve) => setImmediate(resolve));
      release.resolve();
      const [block, invite, suggest, vote] = await Promise.all([
        blockPromise,
        invitePromise,
        suggestPromise,
        votePromise,
      ]);
      expect(block.status).toBe(204);
      expect(invite.status).toBe(409);
      expect(suggest.status).toBe(404);
      expect(vote.status).toBe(404);
      expect(
        await db.getRepository(VoteEventInvitationEntity).countBy({
          eventId,
          userId: participant.id,
        }),
      ).toBe(0);
      expect(
        await db.getRepository(VoteSuggestionEntity).countBy({
          eventId,
          suggesterUserId: participant.id,
        }),
      ).toBe(0);
      expect(
        await db.getRepository(VoteEntity).countBy({ userId: participant.id }),
      ).toBe(0);
    } finally {
      release.resolve();
      hook.mockRestore();
    }
  });
});
