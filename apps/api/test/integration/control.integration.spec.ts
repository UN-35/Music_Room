import type {
  MusicProvider,
  ProviderContext,
  ProviderPlaybackState,
} from "../../src/providers/provider.types";
import {
  PlaylistEntity,
  PlaylistItemEntity,
} from "../../src/playlists/entities/playlist.entity";
import { randomUUID } from "node:crypto";

import { HttpException, type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import { DataSource } from "typeorm";

import { AppModule } from "../../src/app.module";
import { AuditLogEntity } from "../../src/audit/audit-log.entity";
import { AccountStatus } from "../../src/auth/auth.constants";
import { UserEntity } from "../../src/auth/entities/user.entity";
import type { ClientMetadata } from "../../src/common/request/client-metadata";
import { ControlClock } from "../../src/control/control.clock";
import {
  CreateControlGrantDto,
  SubmitControlCommandDto,
} from "../../src/control/control.dto";
import { ControlService } from "../../src/control/control.service";
import { ControlCommandWorker } from "../../src/control/control.worker";
import {
  ControlCommandEntity,
  DeviceControlGrantEntity,
} from "../../src/control/entities/control.entity";
import {
  CanonicalTrackEntity,
  ProviderTrackMappingEntity,
} from "../../src/providers/entities/catalog.entity";
import {
  PlaybackDeviceEntity,
  ProviderConnectionEntity,
} from "../../src/providers/entities/provider.entity";
import { ProviderRegistry } from "../../src/providers/provider.registry";
import { DemoProvider } from "../../src/providers/demo.provider";
import { BlockEntity } from "../../src/social/entities/block.entity";
import { FriendshipEntity } from "../../src/social/entities/friendship.entity";
import { VoteOutboxEntity } from "../../src/vote-events/entities/vote-event.entity";

const client: ClientMetadata = {
  installationId: "control-integration",
  platform: "test",
  device: "postgres",
  appVersion: "test",
  requestId: "control-request",
  ipAddress: "127.0.0.1",
};

class FakeControlClock extends ControlClock {
  private current = new Date("2026-10-07T12:00:00.000Z");

  override now(): Date {
    return new Date(this.current);
  }

  reset(): void {
    this.current = new Date("2026-10-07T12:00:00.000Z");
  }

  advance(milliseconds: number): void {
    this.current = new Date(this.current.getTime() + milliseconds);
  }
}

describe("delegated device control with PostgreSQL", () => {
  let app: INestApplication;
  let dataSource: DataSource;
  let service: ControlService;
  let worker: ControlCommandWorker;
  let provider: DemoProvider;
  const clock = new FakeControlClock();
  let createdTrackIds: string[] = [];

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({
      imports: [AppModule],
    })
      .overrideProvider(ControlClock)
      .useValue(clock)
      .compile();
    app = moduleRef.createNestApplication();
    await app.listen(0, "127.0.0.1");
    dataSource = app.get(DataSource);
    service = app.get(ControlService);
    worker = app.get(ControlCommandWorker);
    provider = app.get(DemoProvider);
    worker.stop();
  });

  afterAll(async () => app.close());

  beforeEach(async () => {
    worker.stop();
    provider.resetTestState();
    clock.reset();
    createdTrackIds = [];
    await dataSource.query(
      "TRUNCATE TABLE users, audit_logs, outbox_events RESTART IDENTITY CASCADE",
    );
  });

  afterEach(async () => {
    await dataSource.query(
      "TRUNCATE TABLE users, audit_logs, outbox_events RESTART IDENTITY CASCADE",
    );
    if (createdTrackIds.length)
      await dataSource.query(
        "DELETE FROM canonical_tracks WHERE id = ANY($1::uuid[])",
        [createdTrackIds],
      );
  });

  it("refreshes availability and discovers devices before returning owned devices", async () => {
    const owner = await user();
    const stored = await device(owner);
    const discover = jest.spyOn(provider, "listPlaybackDevices");
    discover.mockResolvedValueOnce([]);
    const offline = await service.listControllableDevices(owner);
    expect(offline.find((row) => row.id === stored.id)?.isAvailable).toBe(
      false,
    );

    discover.mockResolvedValueOnce([
      {
        providerDeviceId: stored.providerDeviceId,
        name: "Renamed speaker",
        type: "speaker",
        isAvailable: true,
        canPlay: false,
      },
      {
        providerDeviceId: "new-device",
        name: "New device",
        type: "computer",
        isAvailable: true,
        canPlay: true,
      },
    ]);
    const online = await service.listControllableDevices(owner);
    expect(online.find((row) => row.id === stored.id)).toMatchObject({
      displayName: "Renamed speaker",
      isAvailable: true,
      canPlay: false,
    });
    expect(online.some((row) => row.providerDeviceId === "new-device")).toBe(
      true,
    );
    discover.mockRestore();
  });

  it("refreshes authorized shared devices once per connection and excludes revoked access", async () => {
    const owner = await user();
    const listener = await user();
    await friend(owner, listener);
    const first = await device(owner);
    const second = await device(owner, "second-device");
    const third = await device(owner, "third-device");
    await grant(owner, listener, first.id);
    await grant(owner, listener, second.id);
    const revoked = await grant(owner, listener, third.id);
    await service.revokeGrant(owner, revoked.id, client);
    const discover = jest
      .spyOn(provider, "listPlaybackDevices")
      .mockResolvedValue([]);
    const rows = await service.listControllableDevices(listener);
    expect(discover).toHaveBeenCalledTimes(1);
    expect(rows).toHaveLength(2);
    expect(rows).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          id: first.id,
          isAvailable: false,
          role: "grantee",
        }),
        expect.objectContaining({
          id: second.id,
          isAvailable: false,
          role: "grantee",
        }),
      ]),
    );
    discover.mockRestore();
  });

  it("reports provider refresh failure instead of returning saved availability", async () => {
    const owner = await user();
    await device(owner);
    provider.setFailure("unavailable");
    await expect(service.listControllableDevices(owner)).rejects.toBeInstanceOf(
      HttpException,
    );
  });

  it("hides obsolete device IDs while retaining distinct live devices with the same name", async () => {
    const owner = await user();
    const old = await device(owner, "old-phone-id");
    await dataSource.getRepository(PlaybackDeviceEntity).update(old.id, {
      displayName: "My phone",
      deviceType: "smartphone",
    });
    const live = {
      providerDeviceId: "current-phone-id",
      name: "My phone",
      type: "smartphone",
      isAvailable: true,
      canPlay: true,
    };
    const discover = jest
      .spyOn(provider, "listPlaybackDevices")
      .mockResolvedValue([live]);
    const current = await service.listControllableDevices(owner);
    expect(current).toHaveLength(1);
    expect(current[0]).toMatchObject({
      providerDeviceId: live.providerDeviceId,
      isAvailable: true,
    });
    expect(
      await dataSource
        .getRepository(PlaybackDeviceEntity)
        .existsBy({ id: old.id }),
    ).toBe(true);

    discover.mockResolvedValue([
      live,
      { ...live, providerDeviceId: "another-live-phone" },
    ]);
    expect(await service.listControllableDevices(owner)).toHaveLength(2);
    discover.mockResolvedValue([]);
    const offline = await service.listControllableDevices(owner);
    expect(offline).toHaveLength(1);
    expect(offline[0]?.isAvailable).toBe(false);
    discover.mockRestore();
  });

  async function user(): Promise<string> {
    const id = randomUUID();
    await dataSource.getRepository(UserEntity).insert({
      id,
      email: `${id}@example.test`,
      emailNormalized: `${id}@example.test`,
      status: AccountStatus.Active,
      emailVerifiedAt: clock.now(),
    });
    return id;
  }

  async function friend(left: string, right: string): Promise<void> {
    const [a, b] = [left, right].sort() as [string, string];
    await dataSource.getRepository(FriendshipEntity).insert({
      userAId: a,
      userBId: b,
      requesterId: left,
      status: "accepted",
    });
  }

  async function connection(ownerUserId: string): Promise<string> {
    const existing = await dataSource
      .getRepository(ProviderConnectionEntity)
      .findOneBy({ userId: ownerUserId, provider: "demo" });
    if (existing) return existing.id;
    const created = await dataSource
      .getRepository(ProviderConnectionEntity)
      .save({
        userId: ownerUserId,
        provider: "demo",
        status: "connected",
        providerSubject: null,
        scopes: [],
        encryptedAccessToken: null,
        encryptedRefreshToken: null,
        tokenExpiresAt: null,
      });
    return created.id;
  }

  async function device(
    ownerUserId: string,
    providerDeviceId = "demo-device-living-room",
  ): Promise<PlaybackDeviceEntity> {
    const connectionId = await connection(ownerUserId);
    return dataSource.getRepository(PlaybackDeviceEntity).save({
      connectionId,
      providerDeviceId,
      displayName: providerDeviceId,
      deviceType: "speaker",
      isAvailable: true,
      canPlay: true,
      lastSyncError: null,
      lastSyncedAt: clock.now(),
      playbackStatus: "stopped",
      canonicalTrackId: null,
      positionMs: 0,
    });
  }

  async function mappedTrack(): Promise<string> {
    const existing = await dataSource
      .getRepository(ProviderTrackMappingEntity)
      .findOneBy({
        provider: "demo",
        providerTrackId: "demo-track-blue-hour",
      });
    if (existing) return existing.canonicalTrackId;
    const id = randomUUID();
    createdTrackIds.push(id);
    await dataSource.getRepository(CanonicalTrackEntity).insert({
      id,
      title: `Control ${id}`,
      normalizedTitle: `control ${id}`,
      identityKey: `control-${id}`,
      durationMs: 214000,
      explicit: false,
    });
    await dataSource.getRepository(ProviderTrackMappingEntity).insert({
      provider: "demo",
      providerTrackId: "demo-track-blue-hour",
      canonicalTrackId: id,
      providerTitle: "Blue Hour",
    });
    return id;
  }

  async function grant(
    ownerUserId: string,
    granteeUserId: string,
    deviceId: string,
    permissions: Array<"play" | "pause" | "resume" | "stop" | "next"> = [
      "pause",
    ],
  ): Promise<{ id: string }> {
    return service.createGrant(
      ownerUserId,
      Object.assign(new CreateControlGrantDto(), {
        granteeUserId,
        deviceId,
        permissions,
      }),
      client,
    ) as Promise<{ id: string }>;
  }

  function command(
    type: SubmitControlCommandDto["type"],
    extra: Partial<SubmitControlCommandDto> = {},
  ): SubmitControlCommandDto {
    return Object.assign(new SubmitControlCommandDto(), {
      clientMutationId: randomUUID(),
      type,
      ...extra,
    });
  }

  async function errorOf(operation: Promise<unknown>): Promise<HttpException> {
    try {
      await operation;
      throw new Error("Expected operation to fail");
    } catch (error) {
      if (!(error instanceof HttpException)) throw error;
      return error;
    }
  }

  async function expectCode(
    operation: Promise<unknown>,
    code: string,
  ): Promise<void> {
    const error = await errorOf(operation);
    expect(error.getResponse()).toMatchObject({ code });
  }

  it("persists the original canonical track when Spotify relinks playback", async () => {
    const owner = await user();
    const target = await device(owner);
    const canonicalTrackId = await mappedTrack();
    const play = jest.spyOn(provider, "playTrack").mockResolvedValue({
      connectionId: target.connectionId,
      providerDeviceId: target.providerDeviceId,
      status: "playing",
      providerTrackId: "market-relinked-track",
      linkedFromProviderTrackId: "demo-track-blue-hour",
      positionMs: 0,
    });
    try {
      const accepted = await service.submitCommand(
        owner,
        target.id,
        command("play", { trackId: canonicalTrackId }),
        client,
      );
      await worker.processAvailable(1);
      expect(
        (await service.history(owner)).find((row) => row.id === accepted.id),
      ).toMatchObject({
        status: "succeeded",
        providerResult: { canonicalTrackId },
      });
    } finally {
      play.mockRestore();
    }
  });

  it("queues a playlist in order once and preserves the snapshot when the follow-up read fails", async () => {
    const owner = await user();
    const target = await device(owner);
    await dataSource
      .getRepository(PlaybackDeviceEntity)
      .update(target.id, { playbackStatus: "playing", positionMs: 1234 });
    const first = await mappedTrack();
    const second = randomUUID();
    createdTrackIds.push(second);
    await dataSource.getRepository(CanonicalTrackEntity).insert({
      id: second,
      title: "Second",
      normalizedTitle: "second",
      identityKey: second,
    });
    await dataSource.getRepository(ProviderTrackMappingEntity).insert({
      provider: "demo",
      providerTrackId: "demo-second-track",
      canonicalTrackId: second,
      providerTitle: "Second",
    });
    const playlist = await dataSource.getRepository(PlaylistEntity).save({
      ownerUserId: owner,
      title: "Queue mix",
      visibility: "private",
      editPolicy: "invited_only",
    });
    await dataSource.getRepository(PlaylistItemEntity).insert([
      {
        playlistId: playlist.id,
        canonicalTrackId: second,
        position: 1,
        addedByUserId: owner,
      },
      {
        playlistId: playlist.id,
        canonicalTrackId: first,
        position: 0,
        addedByUserId: owner,
      },
    ]);
    const queue = jest.fn(
      (
        context: ProviderContext,
        providerDeviceId: string,
        trackId: string,
      ): Promise<ProviderPlaybackState> =>
        Promise.resolve({
          connectionId: context.connectionId,
          providerDeviceId,
          status: "stopped",
          providerTrackId: trackId,
          positionMs: 0,
          stateUnavailable: true,
        }),
    );
    const registry = app.get(ProviderRegistry);
    const adapter = { type: "spotify", queue } as unknown as MusicProvider;
    const get = jest.spyOn(registry, "get").mockReturnValue(adapter);
    try {
      const input = command("queue", { playlistId: playlist.id });
      const accepted = await service.submitCommand(
        owner,
        target.id,
        input,
        client,
      );
      await worker.processAvailable(1);
      expect(queue.mock.calls.map((call) => call[2])).toEqual([
        "demo-track-blue-hour",
        "demo-second-track",
      ]);
      expect(
        (await service.history(owner)).find((row) => row.id === accepted.id),
      ).toMatchObject({
        status: "succeeded",
        providerResult: { stateUnavailable: true },
      });
      expect(
        await dataSource
          .getRepository(PlaybackDeviceEntity)
          .findOneByOrFail({ id: target.id }),
      ).toMatchObject({ playbackStatus: "playing", positionMs: 1234 });
      await service.submitCommand(owner, target.id, input, client);
      await worker.processAvailable(1);
      expect(queue).toHaveBeenCalledTimes(2);
      await expectCode(
        service.submitCommand(
          owner,
          target.id,
          command("queue", { playlistId: playlist.id, trackId: first }),
          client,
        ),
        "CONTROL_PLAYLIST_INVALID",
      );
    } finally {
      get.mockRestore();
    }
  });

  it("plays an accessible playlist with play permission and rejects private or empty playlists", async () => {
    const owner = await user(),
      guest = await user();
    await friend(owner, guest);
    const target = await device(owner);
    const trackId = await mappedTrack();
    const playlist = await dataSource.getRepository(PlaylistEntity).save({
      ownerUserId: owner,
      title: "Ordered mix",
      visibility: "private",
      editPolicy: "invited_only",
    });
    await dataSource.getRepository(PlaylistItemEntity).insert({
      playlistId: playlist.id,
      canonicalTrackId: trackId,
      position: 0,
      addedByUserId: owner,
    });
    const playTracks = jest.fn(
      async (context: ProviderContext, deviceId: string, ids: string[]) =>
        provider.playTrack(context, deviceId, ids[0]!),
    );
    const adapter = provider as DemoProvider & {
      playTracks?: typeof playTracks;
    };
    adapter.playTracks = playTracks;
    try {
      const input = command("play", { playlistId: playlist.id });
      const accepted = await service.submitCommand(
        owner,
        target.id,
        input,
        client,
      );
      const repeated = await service.submitCommand(
        owner,
        target.id,
        input,
        client,
      );
      expect(repeated.id).toBe(accepted.id);
      await worker.processAvailable(1);
      expect(playTracks).toHaveBeenCalledTimes(1);
      expect(playTracks.mock.calls[0]![2]).toEqual(["demo-track-blue-hour"]);
      expect(
        (await service.history(owner)).find((row) => row.id === accepted.id),
      ).toMatchObject({ status: "succeeded" });
      const allowed = await grant(owner, guest, target.id, ["play"]);
      await expectCode(
        service.submitCommand(
          guest,
          target.id,
          command("play", { playlistId: playlist.id, grantId: allowed.id }),
          client,
        ),
        "PLAYLIST_NOT_FOUND",
      );
      await dataSource
        .getRepository(PlaylistItemEntity)
        .delete({ playlistId: playlist.id });
      await expectCode(
        service.submitCommand(
          owner,
          target.id,
          command("play", { playlistId: playlist.id }),
          client,
        ),
        "CONTROL_PLAYLIST_SIZE",
      );
    } finally {
      delete adapter.playTracks;
    }
  });

  it("reads live playback started outside Music Room and enforces device access", async () => {
    const owner = await user();
    const guest = await user();
    const stranger = await user();
    await friend(owner, guest);
    const selected = await device(owner);
    const other = await device(owner, "demo-device-headphones");
    const connection = await dataSource
      .getRepository(ProviderConnectionEntity)
      .findOneByOrFail({ id: selected.connectionId });
    const context = app.get(ProviderRegistry).context(connection);
    const providerTrack = (await provider.searchTracks("static"))[0]!;
    // Start playback directly in the provider, leaving the stored device snapshot stopped.
    await provider.playTrack(
      context,
      selected.providerDeviceId,
      providerTrack.providerTrackId,
    );
    const playback = await service.currentPlayback(owner, selected.id);
    expect(playback).toMatchObject({
      playbackStatus: "playing",
      track: {
        title: providerTrack.title,
        artists: providerTrack.artists,
        durationMs: providerTrack.durationMs,
      },
    });
    expect(playback.canonicalTrackId).toBeTruthy();
    expect(
      (
        await dataSource
          .getRepository(PlaybackDeviceEntity)
          .findOneByOrFail({ id: selected.id })
      ).playbackStatus,
    ).toBe("stopped");
    expect(await service.currentPlayback(owner, other.id)).toMatchObject({
      playbackStatus: "stopped",
      canonicalTrackId: null,
      track: null,
    });
    await expectCode(
      service.currentPlayback(stranger, selected.id),
      "CONTROL_DEVICE_NOT_FOUND",
    );
    const allowed = await grant(owner, guest, selected.id, ["pause"]);
    expect(await service.currentPlayback(guest, selected.id)).toMatchObject({
      playbackStatus: "playing",
      canonicalTrackId: playback.canonicalTrackId,
    });
    await provider.pause(context, selected.providerDeviceId);
    expect(await service.currentPlayback(owner, selected.id)).toMatchObject({
      playbackStatus: "paused",
    });
    await service.revokeGrant(owner, allowed.id, client);
    await expectCode(
      service.currentPlayback(guest, selected.id),
      "CONTROL_DEVICE_NOT_FOUND",
    );
    provider.setFailure("unavailable");
    await expectCode(
      service.currentPlayback(owner, selected.id),
      "CONTROL_PLAYBACK_UNAVAILABLE",
    );
  });

  it("enforces the complete owner, friendship, device, permission, expiry, revocation, removal, and block matrix", async () => {
    const owner = await user();
    const grantee = await user();
    const stranger = await user();
    await friend(owner, grantee);
    await friend(owner, stranger);
    const first = await device(owner);
    const second = await device(owner, "demo-device-headphones");

    await expect(
      service.submitCommand(owner, first.id, command("pause"), client),
    ).resolves.toMatchObject({
      ownerUserId: owner,
      grantId: null,
      sequence: 1,
    });
    await expectCode(
      service.submitCommand(grantee, first.id, command("pause"), client),
      "CONTROL_COMMAND_DENIED",
    );

    const allowed = await grant(owner, grantee, first.id, ["pause"]);
    await expect(
      service.submitCommand(
        grantee,
        first.id,
        command("pause", { grantId: allowed.id }),
        client,
      ),
    ).resolves.toMatchObject({ actorUserId: grantee, grantId: allowed.id });
    await expectCode(
      service.submitCommand(
        grantee,
        second.id,
        command("pause", { grantId: allowed.id }),
        client,
      ),
      "CONTROL_COMMAND_DENIED",
    );
    await expectCode(
      service.submitCommand(
        grantee,
        first.id,
        command("next", { grantId: allowed.id }),
        client,
      ),
      "CONTROL_COMMAND_DENIED",
    );
    await expectCode(
      service.submitCommand(stranger, first.id, command("pause"), client),
      "CONTROL_COMMAND_DENIED",
    );

    await dataSource
      .getRepository(DeviceControlGrantEntity)
      .update(
        { id: allowed.id },
        { expiresAt: new Date(clock.now().getTime() - 1) },
      );
    await expectCode(
      service.submitCommand(
        grantee,
        first.id,
        command("pause", { grantId: allowed.id }),
        client,
      ),
      "CONTROL_COMMAND_DENIED",
    );

    await service.revokeGrant(owner, allowed.id, client);
    await expectCode(
      service.submitCommand(
        grantee,
        first.id,
        command("pause", { grantId: allowed.id }),
        client,
      ),
      "CONTROL_COMMAND_DENIED",
    );

    const removable = await grant(owner, grantee, second.id, ["pause"]);
    const [a, b] = [owner, grantee].sort() as [string, string];
    await dataSource
      .getRepository(FriendshipEntity)
      .delete({ userAId: a, userBId: b });
    await expectCode(
      service.submitCommand(
        grantee,
        second.id,
        command("pause", { grantId: removable.id }),
        client,
      ),
      "CONTROL_COMMAND_DENIED",
    );

    await friend(owner, grantee);
    await dataSource.getRepository(BlockEntity).insert({
      blockerId: grantee,
      blockedId: owner,
    });
    await expectCode(
      service.submitCommand(
        grantee,
        second.id,
        command("pause", { grantId: removable.id }),
        client,
      ),
      "CONTROL_COMMAND_DENIED",
    );

    const audits = await dataSource.getRepository(AuditLogEntity).find({
      where: { actorUserId: grantee },
    });
    expect(audits.some((row) => row.action === "control.command.submit")).toBe(
      true,
    );
    expect(JSON.stringify(audits)).not.toMatch(/access.?token|refresh.?token/i);
  });

  it("assigns ordered unique sequences under a barrier and returns the same command for an idempotent retry", async () => {
    const owner = await user();
    const playback = await device(owner);
    let arrivals = 0;
    let release!: () => void;
    const barrier = new Promise<void>((resolve) => {
      release = resolve;
    });
    const writes = Array.from({ length: 12 }, async (_, index) => {
      arrivals += 1;
      if (arrivals === 12) release();
      await barrier;
      return service.submitCommand(
        owner,
        playback.id,
        command(index % 2 ? "pause" : "resume"),
        client,
      ) as Promise<{ id: string; sequence: number }>;
    });
    const accepted = await Promise.all(writes);
    expect(accepted.map((row) => row.sequence).sort((a, b) => a - b)).toEqual(
      Array.from({ length: 12 }, (_, index) => index + 1),
    );
    expect(new Set(accepted.map((row) => row.id)).size).toBe(12);

    const retryInput = command("pause");
    const [first, retry] = await Promise.all([
      service.submitCommand(owner, playback.id, retryInput, client),
      service.submitCommand(owner, playback.id, retryInput, client),
    ]);
    expect(retry).toEqual(first);
    expect(
      await dataSource.getRepository(ControlCommandEntity).countBy({
        actorUserId: owner,
        clientMutationId: retryInput.clientMutationId,
      }),
    ).toBe(1);
  });

  it("executes one device in sequence, never repeats a command, and progresses different devices concurrently", async () => {
    const owner = await user();
    const first = await device(owner);
    const second = await device(owner, "demo-device-headphones");
    const firstCommands = ["pause", "resume", "next"] as const;
    for (const type of firstCommands)
      await service.submitCommand(owner, first.id, command(type), client);
    await worker.processAvailable(3);
    expect(
      provider
        .executionHistory()
        .filter((entry) => entry.providerDeviceId === first.providerDeviceId)
        .map((entry) => entry.command),
    ).toEqual(firstCommands);
    await worker.processAvailable(3);
    expect(provider.executionHistory()).toHaveLength(3);

    await service.submitCommand(owner, first.id, command("pause"), client);
    await service.submitCommand(owner, second.id, command("pause"), client);
    let arrivals = 0;
    let open!: () => void;
    const gate = new Promise<void>((resolve) => {
      open = resolve;
    });
    provider.setCommandHook(async () => {
      arrivals += 1;
      if (arrivals === 2) open();
      await gate;
    });
    await worker.processAvailable(2);
    expect(arrivals).toBe(2);
    const executionAudits = await dataSource
      .getRepository(AuditLogEntity)
      .findBy({ action: "control.command.execute" });
    expect(executionAudits).toHaveLength(5);
    expect(executionAudits[0]).toMatchObject({
      actorUserId: owner,
      installationId: client.installationId,
      platform: client.platform,
      appVersion: client.appVersion,
      outcome: "success",
    });
  });

  it("recovers an expired lease without replaying an ambiguous provider call", async () => {
    const owner = await user();
    const playback = await device(owner);
    const first = (await service.submitCommand(
      owner,
      playback.id,
      command("pause"),
      client,
    )) as { id: string };
    const second = (await service.submitCommand(
      owner,
      playback.id,
      command("resume"),
      client,
    )) as { id: string };
    await expect(worker.claimNext()).resolves.toMatchObject({
      command: { id: first.id },
    });
    clock.advance(20_000);
    await worker.processAvailable(1);
    await expect(service.command(owner, first.id)).resolves.toMatchObject({
      status: "failed",
      providerErrorCode: "worker_lease_expired",
      providerResult: { recovered: true, replayed: false },
    });
    await expect(service.command(owner, second.id)).resolves.toMatchObject({
      status: "succeeded",
    });
    expect(provider.executionHistory()).toEqual([
      expect.objectContaining({ command: "resume" }),
    ]);
    await expect(
      dataSource.getRepository(VoteOutboxEntity).findOneByOrFail({
        topic: "control.command_failed",
        aggregateId: playback.id,
      }),
    ).resolves.toMatchObject({
      payload: {
        commandId: first.id,
        status: "failed",
        providerErrorCode: "worker_lease_expired",
      },
    });
  });

  it("maps provider-neutral failures and does not block a later command", async () => {
    const owner = await user();
    const playback = await device(owner);
    const failures = [
      ["unavailable", "unavailable"],
      ["timeout", "timeout"],
      ["authentication_required", "auth_expired"],
      ["rate_limited", "rate_limited"],
      ["device_unavailable", "device_unavailable"],
      ["unsupported", "unsupported_command"],
    ] as const;
    for (const [failure, expected] of failures) {
      const accepted = (await service.submitCommand(
        owner,
        playback.id,
        command("pause"),
        client,
      )) as { id: string };
      provider.setFailure(failure);
      await worker.processAvailable(1);
      await expect(service.command(owner, accepted.id)).resolves.toMatchObject({
        status: "failed",
        providerErrorCode: expected,
      });
      provider.setFailure(null);
    }
    const later = (await service.submitCommand(
      owner,
      playback.id,
      command("resume"),
      client,
    )) as { id: string };
    await worker.processAvailable(1);
    await expect(service.command(owner, later.id)).resolves.toMatchObject({
      status: "succeeded",
    });
  });

  it("serializes revoke versus command so only a pre-revocation command can be accepted", async () => {
    const owner = await user();
    const grantee = await user();
    await friend(owner, grantee);
    const playback = await device(owner);
    const delegated = await grant(owner, grantee, playback.id, ["pause"]);
    let arrivals = 0;
    let release!: () => void;
    const barrier = new Promise<void>((resolve) => {
      release = resolve;
    });
    const submissionPromise = (async (): Promise<Record<string, unknown>> => {
      arrivals += 1;
      if (arrivals === 2) release();
      await barrier;
      return service.submitCommand(
        grantee,
        playback.id,
        command("pause", { grantId: delegated.id }),
        client,
      );
    })();
    const revocationPromise = (async (): Promise<void> => {
      arrivals += 1;
      if (arrivals === 2) release();
      await barrier;
      return service.revokeGrant(owner, delegated.id, client);
    })();
    const [submission, revocation] = await Promise.allSettled([
      submissionPromise,
      revocationPromise,
    ] as const);
    expect(revocation.status).toBe("fulfilled");
    const stored = await dataSource.getRepository(ControlCommandEntity).findBy({
      actorUserId: grantee,
      deviceId: playback.id,
    });
    if (submission.status === "fulfilled") {
      expect(stored).toHaveLength(1);
      expect(stored[0]).toMatchObject({ grantId: delegated.id, sequence: 1 });
    } else {
      const reason: unknown = submission.reason;
      expect(reason).toBeInstanceOf(HttpException);
      if (reason instanceof HttpException)
        expect(reason.getResponse()).toMatchObject({
          code: "CONTROL_COMMAND_DENIED",
        });
      expect(stored).toHaveLength(0);
    }
    const revoked = await dataSource
      .getRepository(DeviceControlGrantEntity)
      .findOneByOrFail({
        id: delegated.id,
      });
    expect(revoked.revokedAt).toBeInstanceOf(Date);
  });

  it("validates play payloads against the owning provider mapping", async () => {
    const owner = await user();
    const playback = await device(owner);
    const trackId = await mappedTrack();
    await expect(
      service.submitCommand(
        owner,
        playback.id,
        command("play", { trackId }),
        client,
      ),
    ).resolves.toMatchObject({ payload: { trackId }, sequence: 1 });
  });
});
