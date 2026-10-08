import { randomUUID } from "node:crypto";
import type { Server as HttpServer } from "node:http";

import { type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import { io, type Socket } from "socket.io-client";
import request, { type Test as HttpTest } from "supertest";
import { DataSource } from "typeorm";

import { AppModule } from "../../src/app.module";
import { configureApplication } from "../../src/bootstrap";
import { ControlCommandWorker } from "../../src/control/control.worker";
import { DeviceControlGrantEntity } from "../../src/control/entities/control.entity";
import {
  EMAIL_SENDER,
  type EmailMessage,
  type EmailSender,
} from "../../src/notifications/email-sender";
import { DemoProvider } from "../../src/providers/demo.provider";
import { BlockEntity } from "../../src/social/entities/block.entity";
import { FriendshipEntity } from "../../src/social/entities/friendship.entity";
import { OutboxDispatcher } from "../../src/vote-events/outbox-dispatcher.service";

class Mail implements EmailSender {
  messages: EmailMessage[] = [];
  send(message: EmailMessage): Promise<void> {
    this.messages.push(message);
    return Promise.resolve();
  }
}

const clientHeaders = {
  "x-installation-id": "control-socket-test",
  "x-client-platform": "android",
  "x-client-device": "socket",
  "x-client-app-version": "test",
};

function withHeaders(test: HttpTest): HttpTest {
  return test.set(clientHeaders);
}

interface TestUser {
  id: string;
  accessToken: string;
}

function expectPublicControlPayload(payload: Record<string, unknown>): void {
  const serialized = JSON.stringify(payload).toLowerCase();
  for (const forbidden of [
    "accesstoken",
    "refreshtoken",
    "credential",
    "leaseowner",
    "ipaddress",
  ])
    expect(serialized).not.toContain(forbidden);
}

describe("Control Socket.IO outbox integration", () => {
  let app: INestApplication;
  let server: Parameters<typeof request>[0];
  let baseUrl: string;
  let mail: Mail;
  let dataSource: DataSource;
  let worker: ControlCommandWorker;
  let outbox: OutboxDispatcher;
  let provider: DemoProvider;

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
    dataSource = app.get(DataSource);
    worker = app.get(ControlCommandWorker);
    outbox = app.get(OutboxDispatcher);
    provider = app.get(DemoProvider);
    worker.stop();
  });

  afterAll(async () => app.close());

  beforeEach(async () => {
    worker.stop();
    provider.resetTestState();
    await dataSource.query(
      "TRUNCATE TABLE users, audit_logs, outbox_events RESTART IDENTITY CASCADE",
    );
  });

  async function user(): Promise<TestUser> {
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

  async function friend(left: TestUser, right: TestUser): Promise<void> {
    await withHeaders(request(server).post(`/v1/friends/requests/${right.id}`))
      .set("authorization", `Bearer ${left.accessToken}`)
      .expect(204);
    await withHeaders(
      request(server).post(`/v1/friends/requests/${left.id}/accept`),
    )
      .set("authorization", `Bearer ${right.accessToken}`)
      .expect(204);
  }

  async function devices(owner: TestUser): Promise<Array<{ id: string }>> {
    const connection = await withHeaders(
      request(server).post("/v1/providers/connections"),
    )
      .set("authorization", `Bearer ${owner.accessToken}`)
      .send({ provider: "demo" })
      .expect(201);
    const connectionId = (JSON.parse(connection.text) as { id: string }).id;
    const synced = await withHeaders(
      request(server).post(
        `/v1/providers/connections/${connectionId}/devices/sync`,
      ),
    )
      .set("authorization", `Bearer ${owner.accessToken}`)
      .expect(200);
    return JSON.parse(synced.text) as Array<{ id: string }>;
  }

  async function grant(
    owner: TestUser,
    grantee: TestUser,
    deviceId: string,
  ): Promise<string> {
    const response = await withHeaders(
      request(server).post("/v1/control/grants"),
    )
      .set("authorization", `Bearer ${owner.accessToken}`)
      .send({
        granteeUserId: grantee.id,
        deviceId,
        permissions: ["pause", "resume"],
      })
      .expect(201);
    return (JSON.parse(response.text) as { id: string }).id;
  }

  async function connect(user: TestUser): Promise<Socket> {
    const socket = io(`${baseUrl}/events`, {
      transports: ["websocket"],
      auth: { accessToken: user.accessToken },
      reconnection: false,
    });
    await new Promise<void>((resolve, reject) => {
      socket.once("connect", resolve);
      socket.once("connect_error", reject);
    });
    return socket;
  }

  async function submit(
    owner: TestUser,
    deviceId: string,
    type: "pause" | "resume" = "pause",
  ): Promise<void> {
    await withHeaders(
      request(server).post(`/v1/control/devices/${deviceId}/commands`),
    )
      .set("authorization", `Bearer ${owner.accessToken}`)
      .send({ clientMutationId: randomUUID(), type })
      .expect(202);
  }

  it("delivers minimal grant lifecycle payloads only to the owner and affected grantee", async () => {
    const owner = await user();
    const grantee = await user();
    const friendWithoutGrant = await user();
    await friend(owner, grantee);
    await friend(owner, friendWithoutGrant);
    const [device] = await devices(owner);
    if (!device) throw new Error("Demo device missing");
    const [ownerSocket, granteeSocket, noGrantSocket] = await Promise.all([
      connect(owner),
      connect(grantee),
      connect(friendWithoutGrant),
    ]);
    let leaked = false;
    noGrantSocket.on("control.grant_created", () => (leaked = true));
    noGrantSocket.on("control.grant_updated", () => (leaked = true));

    const ownerCreated = new Promise<Record<string, unknown>>((resolve) =>
      ownerSocket.once("control.grant_created", resolve),
    );
    const granteeCreated = new Promise<Record<string, unknown>>((resolve) =>
      granteeSocket.once("control.grant_created", resolve),
    );
    const created = await withHeaders(
      request(server).post("/v1/control/grants"),
    )
      .set("authorization", `Bearer ${owner.accessToken}`)
      .send({
        granteeUserId: grantee.id,
        deviceId: device.id,
        permissions: ["pause", "resume"],
      })
      .expect(201);
    const grantId = (JSON.parse(created.text) as { id: string }).id;
    await outbox.nudge();
    const createdPayloads = await Promise.all([ownerCreated, granteeCreated]);
    for (const payload of createdPayloads) {
      expect(payload).toMatchObject({
        grantId,
        deviceId: device.id,
        ownerUserId: owner.id,
        granteeUserId: grantee.id,
        permissions: ["pause", "resume"],
      });
      expectPublicControlPayload(payload);
    }

    const ownerUpdated = new Promise<Record<string, unknown>>((resolve) =>
      ownerSocket.once("control.grant_updated", resolve),
    );
    const granteeUpdated = new Promise<Record<string, unknown>>((resolve) =>
      granteeSocket.once("control.grant_updated", resolve),
    );
    await withHeaders(request(server).patch(`/v1/control/grants/${grantId}`))
      .set("authorization", `Bearer ${owner.accessToken}`)
      .send({ permissions: ["pause"] })
      .expect(200);
    await outbox.nudge();
    const updatedPayloads = await Promise.all([ownerUpdated, granteeUpdated]);
    for (const payload of updatedPayloads) {
      expect(payload).toMatchObject({ grantId, permissions: ["pause"] });
      expectPublicControlPayload(payload);
    }
    expect(leaked).toBe(false);

    ownerSocket.disconnect();
    granteeSocket.disconnect();
    noGrantSocket.disconnect();
  });

  it("delivers accepted-processing-succeeded and device state only to the owner and exact authorized grantee", async () => {
    const owner = await user();
    const grantee = await user();
    const otherDeviceGrantee = await user();
    const friendWithoutGrant = await user();
    const providerMismatchGrantee = await user();
    const unrelated = await user();
    await friend(owner, grantee);
    await friend(owner, otherDeviceGrantee);
    await friend(owner, friendWithoutGrant);
    await friend(owner, providerMismatchGrantee);
    const [first, second] = await devices(owner);
    if (!first || !second) throw new Error("Demo devices missing");
    await grant(owner, grantee, first.id);
    await grant(owner, otherDeviceGrantee, second.id);
    const existingDeviceIds = new Set([first.id, second.id]);
    const otherConnectionDevice = (await devices(owner)).find(
      (candidate) => !existingDeviceIds.has(candidate.id),
    );
    if (!otherConnectionDevice) throw new Error("Second connection missing");
    await grant(owner, providerMismatchGrantee, otherConnectionDevice.id);
    await outbox.nudge();

    const sockets = await Promise.all([
      connect(owner),
      connect(grantee),
      connect(otherDeviceGrantee),
      connect(friendWithoutGrant),
      connect(providerMismatchGrantee),
      connect(unrelated),
    ]);
    const [
      ownerSocket,
      granteeSocket,
      otherSocket,
      noGrantSocket,
      mismatchSocket,
      unrelatedSocket,
    ] = sockets;
    if (
      !ownerSocket ||
      !granteeSocket ||
      !otherSocket ||
      !noGrantSocket ||
      !mismatchSocket ||
      !unrelatedSocket
    )
      throw new Error("Control sockets missing");
    const ownerTopics: string[] = [];
    const granteeTopics: string[] = [];
    let otherLeak = false;
    let noGrantLeak = false;
    let providerMismatchLeak = false;
    let unrelatedLeak = false;
    const topics = [
      "control.command_accepted",
      "control.command_processing",
      "control.command_succeeded",
    ];
    for (const topic of topics) {
      ownerSocket.on(topic, () => ownerTopics.push(topic));
      granteeSocket.on(topic, () => granteeTopics.push(topic));
      otherSocket.on(topic, () => (otherLeak = true));
      noGrantSocket.on(topic, () => (noGrantLeak = true));
      mismatchSocket.on(topic, () => (providerMismatchLeak = true));
      unrelatedSocket.on(topic, () => (unrelatedLeak = true));
    }
    const deviceState = new Promise<Record<string, unknown>>((resolve) =>
      granteeSocket.once("control.device_state_changed", resolve),
    );

    await submit(owner, first.id);
    await worker.processAvailable(1);
    await outbox.nudge();
    await expect(deviceState).resolves.toMatchObject({
      deviceId: first.id,
      playbackStatus: "paused",
    });
    expect(ownerTopics).toEqual(topics);
    expect(granteeTopics).toEqual(topics);
    expect(otherLeak).toBe(false);
    expect(noGrantLeak).toBe(false);
    expect(providerMismatchLeak).toBe(false);
    expect(unrelatedLeak).toBe(false);

    for (const socket of sockets) socket.disconnect();
  });

  it("stops device delivery after revoke, expiry, friendship removal, or block and resyncs through REST after reconnect", async () => {
    const owner = await user();
    const grantee = await user();
    await friend(owner, grantee);
    const [device] = await devices(owner);
    if (!device) throw new Error("Demo device missing");
    const grantId = await grant(owner, grantee, device.id);
    await outbox.nudge();
    let granteeSocket = await connect(grantee);
    const ownerSocket = await connect(owner);

    const assertNoDelegatedCommand = async (): Promise<void> => {
      let leaked = false;
      granteeSocket.once("control.command_succeeded", () => (leaked = true));
      const ownerBarrier = new Promise<void>((resolve) =>
        ownerSocket.once("control.command_succeeded", () => resolve()),
      );
      await submit(owner, device.id);
      await worker.processAvailable(1);
      await outbox.nudge();
      await ownerBarrier;
      expect(leaked).toBe(false);
    };

    const revokedLifecycle = new Promise<Record<string, unknown>>((resolve) =>
      granteeSocket.once("control.grant_revoked", resolve),
    );
    await withHeaders(request(server).delete(`/v1/control/grants/${grantId}`))
      .set("authorization", `Bearer ${owner.accessToken}`)
      .expect(204);
    await outbox.nudge();
    const revokedPayload = await revokedLifecycle;
    expect(revokedPayload).toMatchObject({
      grantId,
      deviceId: device.id,
      ownerUserId: owner.id,
      granteeUserId: grantee.id,
    });
    expectPublicControlPayload(revokedPayload);
    await assertNoDelegatedCommand();

    const expiringId = await grant(owner, grantee, device.id);
    await dataSource
      .getRepository(DeviceControlGrantEntity)
      .update({ id: expiringId }, { expiresAt: new Date(Date.now() - 1000) });
    await assertNoDelegatedCommand();

    await dataSource
      .getRepository(DeviceControlGrantEntity)
      .update({ id: expiringId }, { expiresAt: null });
    const [a, b] = [owner.id, grantee.id].sort() as [string, string];
    await dataSource
      .getRepository(FriendshipEntity)
      .delete({ userAId: a, userBId: b });
    await assertNoDelegatedCommand();

    await dataSource.getRepository(FriendshipEntity).insert({
      userAId: a,
      userBId: b,
      requesterId: owner.id,
      status: "accepted",
    });
    const blockedLifecycle = new Promise<Record<string, unknown>>((resolve) =>
      granteeSocket.once("control.access_changed", resolve),
    );
    await withHeaders(request(server).post(`/v1/friends/blocks/${owner.id}`))
      .set("authorization", `Bearer ${grantee.accessToken}`)
      .expect(204);
    const blockedPayload = await blockedLifecycle;
    expect(blockedPayload).toMatchObject({
      deviceId: device.id,
      ownerUserId: owner.id,
      granteeUserId: grantee.id,
      reason: "blocked",
    });
    expectPublicControlPayload(blockedPayload);
    await assertNoDelegatedCommand();

    await dataSource.getRepository(BlockEntity).delete({
      blockerId: grantee.id,
      blockedId: owner.id,
    });
    await dataSource.getRepository(FriendshipEntity).insert({
      userAId: a,
      userBId: b,
      requesterId: owner.id,
      status: "accepted",
    });
    await dataSource.getRepository(BlockEntity).insert({
      blockerId: owner.id,
      blockedId: grantee.id,
    });
    await assertNoDelegatedCommand();
    await dataSource.getRepository(BlockEntity).delete({
      blockerId: owner.id,
      blockedId: grantee.id,
    });
    granteeSocket.disconnect();
    await submit(owner, device.id, "resume");
    await worker.processAvailable(1);
    await outbox.nudge();
    granteeSocket = await connect(grantee);
    const snapshot = await withHeaders(
      request(server).get("/v1/control/devices"),
    )
      .set("authorization", `Bearer ${grantee.accessToken}`)
      .expect(200);
    expect(JSON.parse(snapshot.text)).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          id: device.id,
          playbackStatus: "stopped",
          role: "grantee",
        }),
      ]),
    );

    ownerSocket.disconnect();
    granteeSocket.disconnect();
  });

  it("publishes provider and lease-expired failures through the normal command failure topic", async () => {
    const owner = await user();
    const [device] = await devices(owner);
    if (!device) throw new Error("Demo device missing");
    const socket = await connect(owner);

    provider.setFailure("timeout");
    const providerFailure = new Promise<Record<string, unknown>>((resolve) =>
      socket.once("control.command_failed", resolve),
    );
    await submit(owner, device.id);
    await worker.processAvailable(1);
    await outbox.nudge();
    await expect(providerFailure).resolves.toMatchObject({
      deviceId: device.id,
      status: "failed",
      providerErrorCode: "timeout",
    });
    provider.setFailure(null);

    await submit(owner, device.id);
    const claimed = await worker.claimNext();
    if (!claimed) throw new Error("Command was not claimed");
    await dataSource.query(
      "UPDATE control_device_queues SET lease_expires_at = now() - interval '1 second' WHERE device_id = $1",
      [device.id],
    );
    const leaseFailure = new Promise<Record<string, unknown>>((resolve) =>
      socket.once(
        "control.command_failed",
        (event: Record<string, unknown>) => {
          if (event.providerErrorCode === "worker_lease_expired")
            resolve(event);
        },
      ),
    );
    await worker.processAvailable(1);
    await outbox.nudge();
    await expect(leaseFailure).resolves.toMatchObject({
      deviceId: device.id,
      status: "failed",
      providerErrorCode: "worker_lease_expired",
    });
    expect(provider.executionHistory()).toHaveLength(0);
    socket.disconnect();
  });
});
