import { randomUUID } from "node:crypto";
import type { Server as HttpServer } from "node:http";
import { type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import { io, type Socket } from "socket.io-client";
import request, { type Test as HttpTest } from "supertest";
import { AppModule } from "../../src/app.module";
import { configureApplication } from "../../src/bootstrap";
import { DemoProvider } from "../../src/providers/demo.provider";
import { ProvidersService } from "../../src/providers/providers.service";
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
  "x-installation-id": "socket-test",
  "x-client-platform": "android",
  "x-client-device": "socket",
  "x-client-app-version": "test",
};

function withHeaders(test: HttpTest): HttpTest {
  return test.set(clientHeaders);
}

describe("Realtime Socket.IO integration", () => {
  let app: INestApplication;
  let server: Parameters<typeof request>[0];
  let mail: Mail;
  let trackId: string;
  let baseUrl: string;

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
    const address = (app.getHttpServer() as HttpServer).address();
    if (!address || typeof address === "string")
      throw new Error("No socket address");
    baseUrl = `http://127.0.0.1:${address.port}`;
    const providerTrack = (await app.get(DemoProvider).searchTracks("blue"))[0];
    if (!providerTrack) throw new Error("Demo fixture missing");
    trackId = String(
      (await app.get(ProvidersService).resolveCanonical("demo", providerTrack))
        .id,
    );
  });

  afterAll(async () => app.close());

  async function user(): Promise<{ id: string; accessToken: string }> {
    const email = `${randomUUID()}@example.com`;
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

  function connect(accessToken: string): Socket {
    return io(`${baseUrl}/events`, {
      transports: ["websocket"],
      auth: { accessToken },
      reconnection: false,
    });
  }

  it("connects an authenticated user and emits committed suggestions", async () => {
    const host = await user();
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ title: "Socket event" })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    const socket = connect(host.accessToken);
    await new Promise<void>((resolve, reject) => {
      socket.once("connect", () => {
        socket.emit("join_event", { eventId }, (result: { joined: boolean }) =>
          result.joined ? resolve() : reject(new Error("join denied")),
        );
      });
      socket.once("connect_error", reject);
    });
    const notification = new Promise<void>((resolve) =>
      socket.once("vote.suggestion_added", () => resolve()),
    );
    await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/suggestions`),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ canonicalTrackId: trackId })
      .expect(201);
    await notification;
    socket.disconnect();
  });

  it("emits playlist changes and deletion to an authorized public viewer", async () => {
    const owner = await user();
    const viewer = await user();
    const created = await withHeaders(request(server).post("/v1/playlists"))
      .set("authorization", `Bearer ${owner.accessToken}`)
      .send({ title: "Shared socket playlist" })
      .expect(201);
    const playlistId = (JSON.parse(created.text) as { id: string }).id;
    const socket = connect(viewer.accessToken);
    await new Promise<void>((resolve, reject) => {
      socket.once("connect", () => {
        socket.emit(
          "join_playlist",
          { playlistId },
          (result: { joined: boolean }) =>
            result.joined ? resolve() : reject(new Error("join denied")),
        );
      });
      socket.once("connect_error", reject);
    });

    const changed = new Promise<{ revision: number }>((resolve) =>
      socket.once("playlist.item_added", resolve),
    );
    await withHeaders(request(server).post(`/v1/playlists/${playlistId}/items`))
      .set("authorization", `Bearer ${owner.accessToken}`)
      .send({
        canonicalTrackId: trackId,
        baseRevision: 0,
        clientMutationId: randomUUID(),
      })
      .expect(200);
    await expect(changed).resolves.toMatchObject({ revision: 1 });

    const deleted = new Promise<{ revision: number }>((resolve) =>
      socket.once("playlist.deleted", resolve),
    );
    await withHeaders(request(server).delete(`/v1/playlists/${playlistId}`))
      .set("authorization", `Bearer ${owner.accessToken}`)
      .expect(204);
    await expect(deleted).resolves.toMatchObject({ revision: 2 });
    expect(socket.connected).toBe(true);
    socket.disconnect();
  });

  it("rejects a revoked session at socket connection", async () => {
    const host = await user();
    await withHeaders(request(server).post("/v1/auth/logout"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({})
      .expect(204);
    const socket = connect(host.accessToken);
    await new Promise<void>((resolve) => {
      socket.once("connect_error", () => resolve());
      socket.once("disconnect", () => resolve());
      setTimeout(resolve, 1000);
    });
    expect(socket.connected).toBe(false);
    socket.disconnect();
  });

  it("rejects malformed access tokens with a structured handshake error", async () => {
    const socket = connect("not-a-jwt");
    const error = await new Promise<unknown>((resolve) => {
      socket.once("connect_error", resolve);
    });
    expect((error as { data?: { code?: string } }).data?.code).toBe(
      "AUTH_SESSION_INVALID",
    );
    expect(socket.connected).toBe(false);
    socket.disconnect();
  });
});
