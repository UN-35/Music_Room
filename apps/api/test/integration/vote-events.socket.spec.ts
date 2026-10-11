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
import { OutboxDispatcher } from "../../src/vote-events/outbox-dispatcher.service";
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

function withInstallation(test: HttpTest, installationId: string): HttpTest {
  return test.set({
    ...clientHeaders,
    "x-installation-id": installationId,
    "x-client-device": `socket-${installationId}`,
  });
}

describe("Realtime Socket.IO integration", () => {
  let app: INestApplication;
  let server: Parameters<typeof request>[0];
  let mail: Mail;
  let trackId: string;
  let baseUrl: string;
  let outbox: OutboxDispatcher;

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
    outbox = app.get(OutboxDispatcher);
  });

  afterAll(async () => app.close());

  async function user(): Promise<{
    id: string;
    email: string;
    password: string;
    accessToken: string;
    refreshToken: string;
  }> {
    const email = `${randomUUID()}@example.com`;
    const password = "correct-horse-battery-staple";
    const registration = await withHeaders(
      request(server).post("/v1/auth/register"),
    )
      .send({ email, password })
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
      .send({ email, password })
      .expect(200);
    const body = JSON.parse(login.text) as {
      user: { id: string };
      accessToken: string;
      refreshToken: string;
    };
    return {
      id: body.user.id,
      email,
      password,
      accessToken: body.accessToken,
      refreshToken: body.refreshToken,
    };
  }

  async function login(
    account: { email: string; password: string },
    installationId: string,
  ): Promise<{ accessToken: string; refreshToken: string }> {
    const response = await withInstallation(
      request(server).post("/v1/auth/login"),
      installationId,
    )
      .send({ email: account.email, password: account.password })
      .expect(200);
    return JSON.parse(response.text) as {
      accessToken: string;
      refreshToken: string;
    };
  }

  function connect(accessToken: string): Socket {
    return io(`${baseUrl}/events`, {
      transports: ["websocket"],
      auth: { accessToken },
      reconnection: false,
    });
  }

  async function flushOutbox(): Promise<void> {
    await outbox.nudge();
    await outbox.nudge();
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

  it("converges two independent playlist clients through a reconnect revision gap and authoritative REST resync", async () => {
    const owner = await user();
    const collaborator = await user();
    const created = await withHeaders(request(server).post("/v1/playlists"))
      .set("authorization", `Bearer ${owner.accessToken}`)
      .send({ title: "Two-client convergence", editPolicy: "everyone" })
      .expect(201);
    const playlistId = (JSON.parse(created.text) as { id: string }).id;

    const connectAndJoin = async (accessToken: string): Promise<Socket> => {
      const socket = connect(accessToken);
      await new Promise<void>((resolve, reject) => {
        socket.once("connect", () => {
          socket.emit(
            "join_playlist",
            { playlistId },
            (result: { joined: boolean }) =>
              result.joined
                ? resolve()
                : reject(new Error("playlist join denied")),
          );
        });
        socket.once("connect_error", reject);
      });
      return socket;
    };

    const clientA = await connectAndJoin(owner.accessToken);
    let clientB = await connectAndJoin(collaborator.accessToken);
    const firstA = new Promise<{ revision: number }>((resolve) =>
      clientA.once("playlist.item_added", resolve),
    );
    const firstB = new Promise<{ revision: number }>((resolve) =>
      clientB.once("playlist.item_added", resolve),
    );
    await withHeaders(request(server).post(`/v1/playlists/${playlistId}/items`))
      .set("authorization", `Bearer ${owner.accessToken}`)
      .send({
        canonicalTrackId: trackId,
        baseRevision: 0,
        clientMutationId: randomUUID(),
      })
      .expect(200);
    await expect(firstA).resolves.toMatchObject({ revision: 1 });
    await expect(firstB).resolves.toMatchObject({ revision: 1 });
    const clientBBeforeDisconnect = await withHeaders(
      request(server).get(`/v1/playlists/${playlistId}`),
    )
      .set("authorization", `Bearer ${collaborator.accessToken}`)
      .expect(200);
    type Snapshot = {
      currentRevision: number;
      items: Array<{ id: string; position: number }>;
    };
    const staleSnapshot = JSON.parse(clientBBeforeDisconnect.text) as Snapshot;
    const staleRevision = staleSnapshot.currentRevision;
    const staleItem = staleSnapshot.items[0];
    if (!staleItem) throw new Error("Initial playlist item missing");
    expect(staleRevision).toBe(1);

    clientB.disconnect();
    const secondA = new Promise<{ revision: number }>((resolve) =>
      clientA.once("playlist.item_added", resolve),
    );
    await withHeaders(request(server).post(`/v1/playlists/${playlistId}/items`))
      .set("authorization", `Bearer ${owner.accessToken}`)
      .send({
        canonicalTrackId: trackId,
        baseRevision: 1,
        clientMutationId: randomUUID(),
      })
      .expect(200);
    await expect(secondA).resolves.toMatchObject({ revision: 2 });
    const movedA = new Promise<{ revision: number }>((resolve) =>
      clientA.once("playlist.item_moved", resolve),
    );
    await withHeaders(
      request(server).post(
        `/v1/playlists/${playlistId}/items/${staleItem.id}/move`,
      ),
    )
      .set("authorization", `Bearer ${owner.accessToken}`)
      .send({
        position: 1,
        baseRevision: 2,
        clientMutationId: randomUUID(),
      })
      .expect(200);
    await expect(movedA).resolves.toMatchObject({ revision: 3 });

    clientB = await connectAndJoin(collaborator.accessToken);
    const [ownerSnapshotResponse, collaboratorSnapshotResponse] =
      await Promise.all([
        withHeaders(request(server).get(`/v1/playlists/${playlistId}`))
          .set("authorization", `Bearer ${owner.accessToken}`)
          .expect(200),
        withHeaders(request(server).get(`/v1/playlists/${playlistId}`))
          .set("authorization", `Bearer ${collaborator.accessToken}`)
          .expect(200),
      ]);
    const ownerSnapshot = JSON.parse(ownerSnapshotResponse.text) as Snapshot;
    const collaboratorSnapshot = JSON.parse(
      collaboratorSnapshotResponse.text,
    ) as Snapshot;
    expect(collaboratorSnapshot.currentRevision).toBeGreaterThan(staleRevision);
    expect(collaboratorSnapshot.currentRevision).toBe(3);
    expect(
      collaboratorSnapshot.items.map((item) => [item.id, item.position]),
    ).toEqual(ownerSnapshot.items.map((item) => [item.id, item.position]));
    expect(ownerSnapshot.items).toHaveLength(2);
    expect(new Set(ownerSnapshot.items.map((item) => item.id)).size).toBe(2);

    clientA.disconnect();
    clientB.disconnect();
  });

  it("disconnects only the invitee whose event access is revoked and denies rejoin after REST resync", async () => {
    const host = await user();
    const invitee = await user();
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({ title: "Revoked socket event", visibility: "private" })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    await withHeaders(
      request(server).post(
        `/v1/vote-events/${eventId}/invitations/${invitee.id}`,
      ),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .expect(204);

    const sockets = [connect(host.accessToken), connect(invitee.accessToken)];
    await Promise.all(
      sockets.map(
        (socket) =>
          new Promise<void>((resolve, reject) => {
            socket.once("connect", () => {
              socket.emit(
                "join_event",
                { eventId },
                (result: { joined: boolean }) =>
                  result.joined ? resolve() : reject(new Error("join denied")),
              );
            });
            socket.once("connect_error", reject);
          }),
      ),
    );
    const [hostSocket, inviteeSocket] = sockets;
    if (!hostSocket || !inviteeSocket) throw new Error("Sockets missing");
    const hostNotification = new Promise<Record<string, unknown>>((resolve) =>
      hostSocket.once("vote.access_changed", resolve),
    );
    const inviteeDisconnected = new Promise<void>((resolve) =>
      inviteeSocket.once("disconnect", () => resolve()),
    );

    await withHeaders(
      request(server).delete(
        `/v1/vote-events/${eventId}/invitations/${invitee.id}`,
      ),
    )
      .set("authorization", `Bearer ${host.accessToken}`)
      .expect(204);
    await expect(hostNotification).resolves.toMatchObject({
      userId: invitee.id,
    });
    await inviteeDisconnected;
    expect(hostSocket.connected).toBe(true);

    const reconnected = connect(invitee.accessToken);
    const joined = await new Promise<boolean>((resolve, reject) => {
      reconnected.once("connect", () => {
        reconnected.emit(
          "join_event",
          { eventId },
          (result: { joined: boolean }) => resolve(result.joined),
        );
      });
      reconnected.once("connect_error", reject);
    });
    expect(joined).toBe(false);
    await withHeaders(request(server).get(`/v1/vote-events/${eventId}`))
      .set("authorization", `Bearer ${invitee.accessToken}`)
      .expect(404);

    hostSocket.disconnect();
    reconnected.disconnect();
  });

  it("logout disconnects the live session and rejects its next socket connection", async () => {
    const host = await user();
    const socket = connect(host.accessToken);
    await new Promise<void>((resolve, reject) => {
      socket.once("connect", () => resolve());
      socket.once("connect_error", reject);
    });
    const revokedEvent = new Promise<void>((resolve) =>
      socket.once("auth.session_revoked", () => resolve()),
    );
    const disconnected = new Promise<void>((resolve) =>
      socket.once("disconnect", () => resolve()),
    );
    await withHeaders(request(server).post("/v1/auth/logout"))
      .set("authorization", `Bearer ${host.accessToken}`)
      .send({})
      .expect(204);
    await flushOutbox();
    await revokedEvent;
    await disconnected;
    expect(socket.connected).toBe(false);

    const reconnect = connect(host.accessToken);
    await new Promise<void>((resolve) => {
      reconnect.once("connect_error", () => resolve());
    });
    expect(reconnect.connected).toBe(false);
    socket.disconnect();
    reconnect.disconnect();
  });

  it("disconnects exactly one revoked session while another session remains live", async () => {
    const account = await user();
    const remote = await login(account, "remote-socket-session");
    const event = await withHeaders(request(server).post("/v1/vote-events"))
      .set("authorization", `Bearer ${account.accessToken}`)
      .send({ title: "Exact session revocation" })
      .expect(201);
    const eventId = (JSON.parse(event.text) as { id: string }).id;
    const currentSocket = connect(account.accessToken);
    const remoteSocket = connect(remote.accessToken);
    await Promise.all(
      [currentSocket, remoteSocket].map(
        (socket) =>
          new Promise<void>((resolve, reject) => {
            socket.once("connect", () => {
              socket.emit(
                "join_event",
                { eventId },
                (result: { joined: boolean }) =>
                  result.joined ? resolve() : reject(new Error("join denied")),
              );
            });
            socket.once("connect_error", reject);
          }),
      ),
    );
    const sessions = JSON.parse(
      (
        await request(server)
          .get("/v1/auth/sessions")
          .set("authorization", `Bearer ${account.accessToken}`)
          .expect(200)
      ).text,
    ) as { sessions: Array<{ id: string; installationId: string }> };
    const remoteSession = sessions.sessions.find(
      ({ installationId }) => installationId === "remote-socket-session",
    );
    if (!remoteSession) throw new Error("Remote socket session missing");

    const revokedEvent = new Promise<Record<string, unknown>>((resolve) =>
      remoteSocket.once("auth.session_revoked", resolve),
    );
    const disconnected = new Promise<void>((resolve) =>
      remoteSocket.once("disconnect", () => resolve()),
    );
    await withHeaders(
      request(server).delete(`/v1/auth/sessions/${remoteSession.id}`),
    )
      .set("authorization", `Bearer ${account.accessToken}`)
      .expect(204);
    await flushOutbox();
    const payload = await revokedEvent;
    expect(payload).toMatchObject({ code: "AUTH_SESSION_REVOKED" });
    expect(JSON.stringify(payload)).not.toMatch(/token|authorization|secret/i);
    await disconnected;
    expect(currentSocket.connected).toBe(true);

    const survivorNotification = new Promise<void>((resolve) =>
      currentSocket.once("vote.suggestion_added", () => resolve()),
    );
    await withHeaders(
      request(server).post(`/v1/vote-events/${eventId}/suggestions`),
    )
      .set("authorization", `Bearer ${account.accessToken}`)
      .send({ canonicalTrackId: trackId })
      .expect(201);
    await survivorNotification;
    await request(server)
      .get("/v1/auth/me")
      .set("authorization", `Bearer ${remote.accessToken}`)
      .expect(401);
    await request(server)
      .get("/v1/auth/me")
      .set("authorization", `Bearer ${account.accessToken}`)
      .expect(200);
    currentSocket.disconnect();
    remoteSocket.disconnect();
  });

  it("password reset revokes REST, refresh, and realtime sessions before a new login", async () => {
    const account = await user();
    const socket = connect(account.accessToken);
    await new Promise<void>((resolve, reject) => {
      socket.once("connect", () => resolve());
      socket.once("connect_error", reject);
    });
    await withHeaders(request(server).post("/v1/auth/password/request-reset"))
      .send({ email: account.email })
      .expect(202);
    const resetToken = mail.messages
      .at(-1)
      ?.text.match(/[0-9a-f-]{36}\.[A-Za-z0-9_-]{40,}/i)?.[0];
    if (!resetToken) throw new Error("Reset token missing");
    const revokedEvent = new Promise<void>((resolve) =>
      socket.once("auth.session_revoked", () => resolve()),
    );
    const disconnected = new Promise<void>((resolve) =>
      socket.once("disconnect", () => resolve()),
    );
    const newPassword = "new-correct-horse-battery-staple";
    await withHeaders(request(server).post("/v1/auth/password/reset"))
      .send({ token: resetToken, newPassword })
      .expect(200);
    await flushOutbox();
    await revokedEvent;
    await disconnected;
    await request(server)
      .get("/v1/auth/me")
      .set("authorization", `Bearer ${account.accessToken}`)
      .expect(401);
    await withHeaders(request(server).post("/v1/auth/refresh"))
      .send({ refreshToken: account.refreshToken })
      .expect(401);
    const next = await withHeaders(request(server).post("/v1/auth/login"))
      .send({ email: account.email, password: newPassword })
      .expect(200);
    const nextToken = (JSON.parse(next.text) as { accessToken: string })
      .accessToken;
    await request(server)
      .get("/v1/auth/me")
      .set("authorization", `Bearer ${nextToken}`)
      .expect(200);
    socket.disconnect();
  });

  it("refresh replay revokes the family and disconnects its authenticated socket", async () => {
    const account = await user();
    const socket = connect(account.accessToken);
    await new Promise<void>((resolve, reject) => {
      socket.once("connect", () => resolve());
      socket.once("connect_error", reject);
    });
    const rotated = await withHeaders(request(server).post("/v1/auth/refresh"))
      .send({ refreshToken: account.refreshToken })
      .expect(200);
    const rotatedTokens = JSON.parse(rotated.text) as {
      accessToken: string;
      refreshToken: string;
    };
    const revokedEvent = new Promise<void>((resolve) =>
      socket.once("auth.session_revoked", () => resolve()),
    );
    const disconnected = new Promise<void>((resolve) =>
      socket.once("disconnect", () => resolve()),
    );
    await withHeaders(request(server).post("/v1/auth/refresh"))
      .send({ refreshToken: account.refreshToken })
      .expect(401);
    await flushOutbox();
    await revokedEvent;
    await disconnected;
    await request(server)
      .get("/v1/auth/me")
      .set("authorization", `Bearer ${rotatedTokens.accessToken}`)
      .expect(401);
    await withHeaders(request(server).post("/v1/auth/refresh"))
      .send({ refreshToken: rotatedTokens.refreshToken })
      .expect(401);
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
