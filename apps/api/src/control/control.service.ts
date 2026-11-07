import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
  ServiceUnavailableException,
} from "@nestjs/common";
import { InjectRepository } from "@nestjs/typeorm";
import { DataSource, EntityManager, IsNull, Repository } from "typeorm";

import { AuditService } from "../audit/audit.service";
import { AUDIT_ACTIONS } from "../audit/audit-actions";
import type { ClientMetadata } from "../common/request/client-metadata";
import { lockUsers } from "../common/database/lock-users";
import {
  PlaybackDeviceEntity,
  ProviderConnectionEntity,
} from "../providers/entities/provider.entity";
import { ProviderTrackMappingEntity } from "../providers/entities/catalog.entity";
import { PlaylistsService } from "../playlists/playlists.service";
import { ProvidersService } from "../providers/providers.service";
import { ProviderRegistry } from "../providers/provider.registry";
import { ProviderError, type MusicProvider } from "../providers/provider.types";
import { BlockEntity } from "../social/entities/block.entity";
import { FriendshipEntity } from "../social/entities/friendship.entity";
import { VoteOutboxEntity } from "../vote-events/entities/vote-event.entity";
import { ControlClock } from "./control.clock";
import type {
  CreateControlGrantDto,
  SubmitControlCommandDto,
  UpdateControlGrantDto,
} from "./control.dto";
import {
  ControlCommandEntity,
  ControlDeviceQueueEntity,
  DeviceControlGrantEntity,
} from "./entities/control.entity";
import {
  CONTROL_PERMISSIONS,
  type ControlCommandType,
  type ControlPermission,
} from "./control.types";
import { ControlCommandWorker } from "./control.worker";

type Response = Record<string, unknown>;

@Injectable()
export class ControlService {
  constructor(
    private readonly dataSource: DataSource,
    private readonly audit: AuditService,
    private readonly registry: ProviderRegistry,
    private readonly providers: ProvidersService,
    private readonly playlists: PlaylistsService,
    private readonly clock: ControlClock,
    private readonly worker: ControlCommandWorker,
    @InjectRepository(DeviceControlGrantEntity)
    private readonly grants: Repository<DeviceControlGrantEntity>,
    @InjectRepository(ControlCommandEntity)
    private readonly commands: Repository<ControlCommandEntity>,
  ) {}

  async listControllableDevices(userId: string): Promise<Response[]> {
    const connections = await this.dataSource
      .getRepository(ProviderConnectionEntity)
      .findBy({
        userId,
        provider: this.registry.activeProvider,
        status: "connected",
      });
    const refresh = new Map(
      connections.map((connection) => [connection.id, connection.userId]),
    );
    const shared = await this.grants.findBy({ granteeUserId: userId });
    for (const grant of shared) {
      if (await this.grantCurrentlyAuthorized(this.dataSource.manager, grant)) {
        const connection = await this.dataSource
          .getRepository(ProviderConnectionEntity)
          .findOneBy({
            id: grant.providerConnectionId,
            userId: grant.ownerUserId,
            provider: this.registry.activeProvider,
            status: "connected",
          });
        if (connection) refresh.set(connection.id, connection.userId);
      }
    }
    // Discover new devices and mark missing devices unavailable before reading
    // stored rows. A failed provider read must not return stale availability.
    await Promise.all(
      [...refresh].map(([connectionId, ownerUserId]) =>
        this.providers.refreshDevices(ownerUserId, connectionId),
      ),
    );
    const devices = await this.listStoredControllableDevices(userId);
    const groups = new Map<string, Response[]>();
    for (const device of devices) {
      // Provider IDs can change between sessions. Keep the underlying records
      // for grants/history, but do not list old namesakes as additional devices.
      const key = JSON.stringify([
        device.providerConnectionId,
        device.role,
        device.displayName,
        device.deviceType,
      ]);
      const group = groups.get(key) ?? [];
      group.push(device);
      groups.set(key, group);
    }
    return [...groups.values()].flatMap((group) => {
      const available = group.filter((device) => device.isAvailable === true);
      // Never collapse two devices the provider currently reports available.
      if (available.length) return available;
      return group
        .sort(
          (a, b) =>
            (typeof b.lastSyncedAt === "string"
              ? b.lastSyncedAt
              : ""
            ).localeCompare(
              typeof a.lastSyncedAt === "string" ? a.lastSyncedAt : "",
            ) || String(a.id).localeCompare(String(b.id)),
        )
        .slice(0, 1);
    });
  }

  private async listStoredControllableDevices(
    userId: string,
  ): Promise<Response[]> {
    const owned = await this.dataSource
      .getRepository(PlaybackDeviceEntity)
      .createQueryBuilder("device")
      .innerJoin(
        ProviderConnectionEntity,
        "connection",
        "connection.id = device.connection_id",
      )
      .select("device")
      .addSelect("connection.user_id", "ownerUserId")
      .addSelect("connection.provider", "provider")
      .where("connection.user_id = :userId", { userId })
      .andWhere("connection.provider = :provider", {
        provider: this.registry.activeProvider,
      })
      .getRawAndEntities();
    const ownedMetadata = owned.raw as Array<{
      ownerUserId: string;
      provider: string;
    }>;
    const result = owned.entities.map((device, index) =>
      this.deviceResponse(
        device,
        ownedMetadata[index]?.provider ?? "unknown",
        ownedMetadata[index]?.ownerUserId ?? userId,
        "owner",
        [...CONTROL_PERMISSIONS],
        null,
      ),
    );

    const shared = await this.grants.find({
      where: { granteeUserId: userId },
      order: { createdAt: "ASC", id: "ASC" },
    });
    for (const grant of shared) {
      if (
        !(await this.grantCurrentlyAuthorized(this.dataSource.manager, grant))
      )
        continue;
      const row = await this.dataSource
        .getRepository(PlaybackDeviceEntity)
        .createQueryBuilder("device")
        .innerJoin(
          ProviderConnectionEntity,
          "connection",
          "connection.id = device.connection_id",
        )
        .select("device")
        .addSelect("connection.provider", "provider")
        .where(
          "device.id = :deviceId AND connection.id = :connectionId AND connection.user_id = :ownerUserId AND connection.provider = :provider",
          {
            deviceId: grant.deviceId,
            connectionId: grant.providerConnectionId,
            ownerUserId: grant.ownerUserId,
            provider: this.registry.activeProvider,
          },
        )
        .getRawAndEntities();
      const device = row.entities[0];
      const metadata = row.raw as Array<{ provider: string }>;
      if (device)
        result.push(
          this.deviceResponse(
            device,
            metadata[0]?.provider ?? "unknown",
            grant.ownerUserId,
            "grantee",
            grant.permissions,
            grant.id,
          ),
        );
    }
    return result;
  }

  /** The live (autoplay) event on this physical device and its current #1. */
  private async liveEventNext(providerDeviceId: string): Promise<{
    eventId: string;
    title: string;
    canonicalTrackId: string | null;
  } | null> {
    const rows: Array<{
      id: string;
      title: string;
      canonical_track_id: string | null;
    }> = await this.dataSource.query(
      `SELECT e.id, e.title,
              (SELECT s.canonical_track_id
                 FROM vote_suggestions s
                 LEFT JOIN vote_event_votes v ON v.suggestion_id = s.id
                WHERE s.event_id = e.id AND s.status = 'queued'
                GROUP BY s.id
                ORDER BY count(v.suggestion_id) DESC, s.created_at ASC, s.id ASC
                LIMIT 1) AS canonical_track_id
         FROM vote_events e
         JOIN playback_devices d ON d.id = e.playback_device_id
        WHERE d.provider_device_id = $1
          AND e.status = 'active'
          AND e.autoplay_enabled
        ORDER BY e.autoplay_track_started_at DESC NULLS LAST
        LIMIT 1`,
      [providerDeviceId],
    );
    const row = rows[0];
    return row
      ? {
          eventId: row.id,
          title: row.title,
          canonicalTrackId: row.canonical_track_id,
        }
      : null;
  }

  async currentPlayback(userId: string, deviceId: string): Promise<Response> {
    const device = (await this.listStoredControllableDevices(userId)).find(
      (row) => row.id === deviceId,
    );
    if (!device) throw this.deviceNotFound();
    const connection = await this.dataSource
      .getRepository(ProviderConnectionEntity)
      .findOneBy({
        id: device.providerConnectionId as string,
        status: "connected",
      });
    if (!connection) throw this.deviceNotFound();
    try {
      const provider = this.registry.get(connection.provider);
      const context = this.registry.context(connection);
      const state = await provider.getPlaybackState(
        context,
        device.providerDeviceId as string,
      );
      let isAvailable =
        state.status !== "stopped" || device.isAvailable === true;
      let canPlay = device.canPlay === true;
      if (provider.type === "spotify" && state.status === "stopped") {
        const available = (await provider.listPlaybackDevices(context)).find(
          (row) => row.providerDeviceId === device.providerDeviceId,
        );
        isAvailable = available?.isAvailable ?? false;
        canPlay = available?.canPlay ?? false;
      }
      let track: Response | null = null;
      if (state.providerTrackId) {
        const metadata =
          state.track ??
          (await provider.resolveTrack(state.providerTrackId, context));
        track = await this.providers.resolveCanonical(provider.type, metadata);
      }
      let nextTrack: Response | null = null;
      // A live event on this device decides the next song by votes when the
      // current one ends: show its #1, not Spotify's own queue (which holds
      // whatever Spotify would play next by itself, e.g. the album's next
      // track).
      const liveEvent = await this.liveEventNext(
        device.providerDeviceId as string,
      );
      if (liveEvent) {
        nextTrack = liveEvent.canonicalTrackId
          ? await this.providers.track(liveEvent.canonicalTrackId)
          : null;
      } else if (state.status !== "stopped" && provider.getQueue) {
        try {
          const queued = (await provider.getQueue(context))[0];
          if (queued)
            nextTrack = await this.providers.resolveCanonical(
              provider.type,
              queued,
            );
        } catch {
          // Optional queue information must not hide current playback.
        }
      }
      return {
        ...device,
        playbackStatus: state.status,
        canonicalTrackId: track?.id ?? null,
        positionMs: state.positionMs,
        isAvailable,
        canPlay,
        track,
        nextTrack,
        nextFromEvent: liveEvent
          ? { id: liveEvent.eventId, title: liveEvent.title }
          : null,
        volumePercent: state.volumePercent,
        shuffleEnabled: state.shuffleEnabled,
        repeatMode: state.repeatMode,
      };
    } catch (error) {
      if (!(error instanceof ProviderError)) throw error;
      throw new ServiceUnavailableException({
        code: "CONTROL_PLAYBACK_UNAVAILABLE",
        message:
          "Could not read current playback from the music provider. Try again.",
      });
    }
  }

  async createGrant(
    ownerUserId: string,
    input: CreateControlGrantDto,
    client: ClientMetadata,
  ): Promise<Response> {
    if (ownerUserId === input.granteeUserId)
      throw new BadRequestException({
        code: "CONTROL_SELF_GRANT",
        message: "A device owner cannot grant control to themselves.",
      });
    const expiresAt = this.expiry(input.expiresAt);
    const grant = await this.dataSource.transaction(async (manager) => {
      await lockUsers(manager, ownerUserId, input.granteeUserId);
      await this.assertAcceptedFriend(
        manager,
        ownerUserId,
        input.granteeUserId,
      );
      const device = await this.ownedDeviceForUpdate(
        manager,
        ownerUserId,
        input.deviceId,
      );
      const repository = manager.getRepository(DeviceControlGrantEntity);
      const existing = await repository.findOneBy({
        ownerUserId,
        granteeUserId: input.granteeUserId,
        deviceId: input.deviceId,
        revokedAt: IsNull(),
      });
      if (existing)
        throw new ConflictException({
          code: "CONTROL_GRANT_EXISTS",
          message: "An active grant already exists for this device and friend.",
        });
      const created = await repository.save(
        repository.create({
          ownerUserId,
          granteeUserId: input.granteeUserId,
          providerConnectionId: device.connectionId,
          deviceId: device.id,
          providerDeviceId: device.providerDeviceId,
          permissions: this.permissions(input.permissions),
          expiresAt,
          revokedAt: null,
          updatedAt: this.clock.now(),
        }),
      );
      await this.audit.record({
        actorUserId: ownerUserId,
        action: AUDIT_ACTIONS.ControlGrantCreate,
        outcome: "success",
        client,
        metadata: {
          grantId: created.id,
          granteeUserId: created.granteeUserId,
          deviceId: created.deviceId,
        },
        manager,
      });
      await this.enqueue(manager, "control.grant_created", created.deviceId, {
        grantId: created.id,
        deviceId: created.deviceId,
        ownerUserId: created.ownerUserId,
        granteeUserId: created.granteeUserId,
        permissions: created.permissions,
        expiresAt: created.expiresAt?.toISOString() ?? null,
        revokedAt: null,
      });
      return created;
    });
    return this.grantResponse(grant);
  }

  async listIssued(ownerUserId: string): Promise<Response[]> {
    const grants = await this.grants.find({
      where: { ownerUserId },
      order: { createdAt: "DESC", id: "ASC" },
    });
    return Promise.all(
      grants.map(async (grant) =>
        this.grantResponse(
          grant,
          await this.grantCurrentlyAuthorized(this.dataSource.manager, grant),
        ),
      ),
    );
  }

  async listShared(granteeUserId: string): Promise<Response[]> {
    const grants = await this.grants.find({
      where: { granteeUserId },
      order: { createdAt: "DESC", id: "ASC" },
    });
    return Promise.all(
      grants.map(async (grant) =>
        this.grantResponse(
          grant,
          await this.grantCurrentlyAuthorized(this.dataSource.manager, grant),
        ),
      ),
    );
  }

  async updateGrant(
    ownerUserId: string,
    id: string,
    input: UpdateControlGrantDto,
    client: ClientMetadata,
  ): Promise<Response> {
    if (input.permissions === undefined && input.expiresAt === undefined)
      throw new BadRequestException({
        code: "CONTROL_GRANT_EMPTY_UPDATE",
        message: "At least one grant field must be provided.",
      });
    const updated = await this.dataSource.transaction(async (manager) => {
      const current = await manager
        .getRepository(DeviceControlGrantEntity)
        .findOneBy({ id });
      if (!current || current.ownerUserId !== ownerUserId)
        throw this.grantNotFound();
      await lockUsers(manager, current.ownerUserId, current.granteeUserId);
      const grant = await this.lockGrant(manager, id);
      if (grant.ownerUserId !== ownerUserId) throw this.grantNotFound();
      if (grant.revokedAt)
        throw new ConflictException({
          code: "CONTROL_GRANT_REVOKED",
          message: "A revoked grant cannot be updated.",
        });
      await this.assertAcceptedFriend(
        manager,
        ownerUserId,
        grant.granteeUserId,
      );
      if (input.permissions !== undefined)
        grant.permissions = this.permissions(input.permissions);
      if (input.expiresAt !== undefined)
        grant.expiresAt = this.expiry(input.expiresAt);
      grant.updatedAt = this.clock.now();
      await manager.getRepository(DeviceControlGrantEntity).save(grant);
      await this.audit.record({
        actorUserId: ownerUserId,
        action: AUDIT_ACTIONS.ControlGrantUpdate,
        outcome: "success",
        client,
        metadata: { grantId: grant.id, deviceId: grant.deviceId },
        manager,
      });
      await this.enqueue(manager, "control.grant_updated", grant.deviceId, {
        grantId: grant.id,
        deviceId: grant.deviceId,
        ownerUserId: grant.ownerUserId,
        granteeUserId: grant.granteeUserId,
        permissions: grant.permissions,
        expiresAt: grant.expiresAt?.toISOString() ?? null,
        revokedAt: null,
      });
      return grant;
    });
    return this.grantResponse(updated);
  }

  async revokeGrant(
    ownerUserId: string,
    id: string,
    client: ClientMetadata,
  ): Promise<void> {
    await this.dataSource.transaction(async (manager) => {
      const current = await manager
        .getRepository(DeviceControlGrantEntity)
        .findOneBy({ id });
      if (!current || current.ownerUserId !== ownerUserId)
        throw this.grantNotFound();
      await lockUsers(manager, current.ownerUserId, current.granteeUserId);
      const grant = await this.lockGrant(manager, id);
      if (grant.ownerUserId !== ownerUserId) throw this.grantNotFound();
      if (!grant.revokedAt) {
        grant.revokedAt = this.clock.now();
        grant.updatedAt = grant.revokedAt;
        await manager.getRepository(DeviceControlGrantEntity).save(grant);
      }
      await this.audit.record({
        actorUserId: ownerUserId,
        action: AUDIT_ACTIONS.ControlGrantRevoke,
        outcome: "success",
        client,
        metadata: { grantId: grant.id, deviceId: grant.deviceId },
        manager,
      });
      await this.enqueue(manager, "control.grant_revoked", grant.deviceId, {
        grantId: grant.id,
        deviceId: grant.deviceId,
        ownerUserId: grant.ownerUserId,
        granteeUserId: grant.granteeUserId,
        permissions: grant.permissions,
        expiresAt: grant.expiresAt?.toISOString() ?? null,
        revokedAt: grant.revokedAt?.toISOString() ?? null,
      });
    });
  }

  async submitCommand(
    actorUserId: string,
    deviceId: string,
    input: SubmitControlCommandDto,
    client: ClientMetadata,
  ): Promise<Response> {
    try {
      const command = await this.dataSource.transaction(async (manager) => {
        const device = await manager
          .getRepository(PlaybackDeviceEntity)
          .findOneBy({ id: deviceId });
        if (!device) throw this.deviceNotFound();
        const connection = await manager
          .getRepository(ProviderConnectionEntity)
          .findOneBy({ id: device.connectionId });
        if (!connection) throw this.deviceNotFound();
        await lockUsers(manager, actorUserId, connection.userId);

        const repository = manager.getRepository(ControlCommandEntity);
        const prior = await repository.findOneBy({
          actorUserId,
          clientMutationId: input.clientMutationId,
        });
        const payload = this.commandPayload(input);
        if (prior) {
          if (
            prior.deviceId !== deviceId ||
            prior.grantId !== (input.grantId ?? null) ||
            prior.commandType !== input.type ||
            JSON.stringify(prior.payload) !== JSON.stringify(payload)
          )
            throw new ConflictException({
              code: "CONTROL_MUTATION_ID_REUSED",
              message:
                "The mutation identifier was already used for another command.",
            });
          return prior;
        }

        const lockedDevice = await this.ownedDeviceForUpdate(
          manager,
          connection.userId,
          deviceId,
        );
        if (connection.status !== "connected")
          throw new ConflictException({
            code: "CONTROL_PROVIDER_DISCONNECTED",
            message: "The device provider is disconnected.",
          });
        if (!lockedDevice.isAvailable || !lockedDevice.canPlay)
          throw new ConflictException({
            code: "CONTROL_DEVICE_UNAVAILABLE",
            message: "The playback device is unavailable.",
          });

        let grantId: string | null = null;
        if (actorUserId !== connection.userId) {
          if (!input.grantId) throw this.controlDenied();
          const grant = await this.lockGrant(manager, input.grantId);
          if (
            grant.ownerUserId !== connection.userId ||
            grant.granteeUserId !== actorUserId ||
            grant.providerConnectionId !== connection.id ||
            grant.deviceId !== lockedDevice.id ||
            grant.providerDeviceId !== lockedDevice.providerDeviceId ||
            !(await this.grantCurrentlyAuthorized(manager, grant)) ||
            !grant.permissions.includes(input.type)
          )
            throw this.controlDenied();
          grantId = grant.id;
        } else if (input.grantId) {
          throw new BadRequestException({
            code: "CONTROL_OWNER_GRANT_NOT_ALLOWED",
            message: "Owner-issued commands do not use a grant.",
          });
        }

        if (input.playlistId) {
          if (!["play", "queue"].includes(input.type) || input.trackId)
            throw new BadRequestException({
              code: "CONTROL_PLAYLIST_INVALID",
              message: "Use playlistId with play or queue and without trackId.",
            });
          const provider = this.registry.get(connection.provider);
          if (input.type === "play" ? !provider.playTracks : !provider.queue)
            throw new BadRequestException({
              code: "CONTROL_COMMAND_UNSUPPORTED",
              message: "Playlist playback is not supported by this provider.",
            });
          const playlist = await this.playlists.get(
            actorUserId,
            input.playlistId,
          );
          const items = playlist.items as Array<{ canonicalTrackId: string }>;
          if (!items.length || items.length > 100)
            throw new BadRequestException({
              code: "CONTROL_PLAYLIST_SIZE",
              message: "Choose a playlist with 1 to 100 tracks.",
            });
          for (const item of items) {
            await this.assertProviderCommand(
              manager,
              connection,
              input.type,
              item.canonicalTrackId,
            );
          }
        }
        if (!input.playlistId)
          await this.assertProviderCommand(
            manager,
            connection,
            input.type,
            input.trackId,
            input.value,
          );
        await manager
          .getRepository(ControlDeviceQueueEntity)
          .createQueryBuilder()
          .insert()
          .values({ deviceId: lockedDevice.id, nextSequence: 1 })
          .orIgnore()
          .execute();
        const queue = await manager
          .getRepository(ControlDeviceQueueEntity)
          .createQueryBuilder("queue")
          .setLock("pessimistic_write")
          .where("queue.device_id = :deviceId", { deviceId: lockedDevice.id })
          .getOneOrFail();
        const sequence = queue.nextSequence;
        queue.nextSequence += 1;
        queue.updatedAt = this.clock.now();
        await manager.getRepository(ControlDeviceQueueEntity).save(queue);
        const accepted = await repository.save(
          repository.create({
            ownerUserId: connection.userId,
            actorUserId,
            grantId,
            providerConnectionId: connection.id,
            deviceId: lockedDevice.id,
            providerDeviceId: lockedDevice.providerDeviceId,
            commandType: input.type,
            payload,
            sequence,
            clientMutationId: input.clientMutationId,
            status: "pending",
            executionAttempts: 0,
            providerErrorCode: null,
            providerResult: null,
            requestContext: {
              installationId: client.installationId,
              platform: client.platform,
              device: client.device,
              appVersion: client.appVersion,
              requestId: client.requestId,
              ipHash: this.audit.hashIp(client.ipAddress),
            },
            startedAt: null,
            completedAt: null,
          }),
        );
        await this.audit.record({
          actorUserId,
          action: AUDIT_ACTIONS.ControlCommandSubmit,
          outcome: "accepted",
          client,
          metadata: {
            commandId: accepted.id,
            deviceId: accepted.deviceId,
            commandType: accepted.commandType,
            sequence: accepted.sequence,
          },
          manager,
        });
        await this.enqueue(
          manager,
          "control.command_accepted",
          accepted.deviceId,
          this.commandEvent(accepted),
        );
        return accepted;
      });
      this.worker.nudgeInBackground();
      return this.commandResponse(command);
    } catch (error) {
      await this.audit.record({
        actorUserId,
        action: AUDIT_ACTIONS.ControlCommandSubmit,
        outcome: "denied",
        client,
        metadata: { deviceId, commandType: input.type },
      });
      throw error;
    }
  }

  async command(userId: string, id: string): Promise<Response> {
    const command = await this.commands.findOneBy({ id });
    if (!command || !this.canReadCommand(userId, command))
      throw this.commandNotFound();
    return this.commandResponse(command);
  }

  async history(userId: string, deviceId?: string): Promise<Response[]> {
    const rows = await this.commands.find({
      where: deviceId ? { deviceId } : {},
      order: { createdAt: "DESC", sequence: "DESC" },
      take: 100,
    });
    const visible: Response[] = [];
    for (const command of rows)
      if (this.canReadCommand(userId, command))
        visible.push(this.commandResponse(command));
    return visible;
  }

  private canReadCommand(
    userId: string,
    command: ControlCommandEntity,
  ): boolean {
    return command.ownerUserId === userId || command.actorUserId === userId;
  }

  private async assertProviderCommand(
    manager: EntityManager,
    connection: ProviderConnectionEntity,
    type: ControlCommandType,
    trackId?: string,
    value?: number,
  ): Promise<void> {
    let provider: MusicProvider;
    try {
      provider = this.registry.get(connection.provider);
    } catch (error) {
      if (!(error instanceof ProviderError)) throw error;
      throw new BadRequestException({
        code: "CONTROL_COMMAND_UNSUPPORTED",
        message: error.message,
      });
    }
    const advancedSpotifyCommand = [
      "previous",
      "shuffle",
      "repeat",
      "volume",
      "seek",
      "queue",
    ].includes(type);
    const supported = advancedSpotifyCommand
      ? provider.type === "spotify"
      : type === "play"
        ? provider.capabilities.playback
        : type === "pause"
          ? provider.capabilities.pause
          : type === "resume"
            ? provider.capabilities.resume
            : type === "next"
              ? provider.capabilities.skip
              : provider.capabilities.playback;
    if (!supported)
      throw new BadRequestException({
        code: "CONTROL_COMMAND_UNSUPPORTED",
        message: "This provider does not support the requested command.",
      });
    if (type === "play" || type === "queue") {
      if (!trackId)
        throw new BadRequestException({
          code: "CONTROL_TRACK_REQUIRED",
          message: "trackId is required for play.",
        });
      if (
        !(await manager.getRepository(ProviderTrackMappingEntity).existsBy({
          provider: connection.provider,
          canonicalTrackId: trackId,
        }))
      )
        throw new NotFoundException({
          code: "CONTROL_TRACK_NOT_RESOLVED",
          message: "The track is not resolved for this provider.",
        });
    } else if (trackId) {
      throw new BadRequestException({
        code: "CONTROL_TRACK_NOT_ALLOWED",
        message: "trackId is only valid for play or queue commands.",
      });
    }
    if (
      ["shuffle", "repeat", "volume", "seek"].includes(type) &&
      value === undefined
    )
      throw new BadRequestException({
        code: "CONTROL_VALUE_REQUIRED",
        message: "A value is required for this playback command.",
      });
    if (type === "shuffle" && value !== 0 && value !== 1)
      throw new BadRequestException({
        code: "CONTROL_VALUE_INVALID",
        message: "Shuffle value must be 0 or 1.",
      });
    if (type === "repeat" && ![0, 1, 2].includes(value ?? -1))
      throw new BadRequestException({
        code: "CONTROL_VALUE_INVALID",
        message: "Repeat value must be 0, 1, or 2.",
      });
    if (type === "volume" && (value! < 0 || value! > 100))
      throw new BadRequestException({
        code: "CONTROL_VALUE_INVALID",
        message: "Volume must be between 0 and 100.",
      });
  }

  private async grantCurrentlyAuthorized(
    manager: EntityManager,
    grant: DeviceControlGrantEntity,
  ): Promise<boolean> {
    if (
      grant.revokedAt ||
      (grant.expiresAt && grant.expiresAt <= this.clock.now())
    )
      return false;
    return this.isAcceptedFriend(
      manager,
      grant.ownerUserId,
      grant.granteeUserId,
    );
  }

  private async assertAcceptedFriend(
    manager: EntityManager,
    a: string,
    b: string,
  ): Promise<void> {
    if (!(await this.isAcceptedFriend(manager, a, b)))
      throw new ForbiddenException({
        code: "CONTROL_ACCEPTED_FRIEND_REQUIRED",
        message:
          "Delegated control requires an accepted, unblocked friendship.",
      });
  }

  private async isAcceptedFriend(
    manager: EntityManager,
    left: string,
    right: string,
  ): Promise<boolean> {
    const a = left < right ? left : right;
    const b = left < right ? right : left;
    const [friend, blocked] = await Promise.all([
      manager.getRepository(FriendshipEntity).existsBy({
        userAId: a,
        userBId: b,
        status: "accepted",
      }),
      manager.getRepository(BlockEntity).exists({
        where: [
          { blockerId: left, blockedId: right },
          { blockerId: right, blockedId: left },
        ],
      }),
    ]);
    return friend && !blocked;
  }

  private async ownedDeviceForUpdate(
    manager: EntityManager,
    ownerUserId: string,
    deviceId: string,
  ): Promise<PlaybackDeviceEntity> {
    const device = await manager
      .getRepository(PlaybackDeviceEntity)
      .createQueryBuilder("device")
      .innerJoin(
        ProviderConnectionEntity,
        "connection",
        "connection.id = device.connection_id",
      )
      .setLock("pessimistic_write")
      .where("device.id = :deviceId AND connection.user_id = :ownerUserId", {
        deviceId,
        ownerUserId,
      })
      .getOne();
    if (!device) throw this.deviceNotFound();
    return device;
  }

  private async lockGrant(
    manager: EntityManager,
    id: string,
  ): Promise<DeviceControlGrantEntity> {
    const grant = await manager
      .getRepository(DeviceControlGrantEntity)
      .createQueryBuilder("grant")
      .setLock("pessimistic_write")
      .where("grant.id = :id", { id })
      .getOne();
    if (!grant) throw this.grantNotFound();
    return grant;
  }

  private expiry(value: string | null | undefined): Date | null {
    if (value === undefined || value === null) return null;
    const expiry = new Date(value);
    if (expiry <= this.clock.now())
      throw new BadRequestException({
        code: "CONTROL_GRANT_EXPIRY_INVALID",
        message: "Grant expiry must be in the future.",
      });
    return expiry;
  }

  private permissions(values: ControlPermission[]): ControlPermission[] {
    return [...new Set(values)].sort();
  }

  private commandPayload(
    input: SubmitControlCommandDto,
  ): Record<string, unknown> {
    return {
      ...(input.trackId ? { trackId: input.trackId } : {}),
      ...(input.playlistId ? { playlistId: input.playlistId } : {}),
      ...(input.value !== undefined ? { value: input.value } : {}),
    };
  }

  private grantResponse(
    grant: DeviceControlGrantEntity,
    active = !grant.revokedAt &&
      (!grant.expiresAt || grant.expiresAt > this.clock.now()),
  ): Response {
    return {
      id: grant.id,
      ownerUserId: grant.ownerUserId,
      granteeUserId: grant.granteeUserId,
      providerConnectionId: grant.providerConnectionId,
      deviceId: grant.deviceId,
      providerDeviceId: grant.providerDeviceId,
      permissions: grant.permissions,
      expiresAt: grant.expiresAt?.toISOString() ?? null,
      revokedAt: grant.revokedAt?.toISOString() ?? null,
      active,
      createdAt: grant.createdAt.toISOString(),
      updatedAt: grant.updatedAt.toISOString(),
    };
  }

  private commandResponse(command: ControlCommandEntity): Response {
    return {
      id: command.id,
      ownerUserId: command.ownerUserId,
      actorUserId: command.actorUserId,
      grantId: command.grantId,
      providerConnectionId: command.providerConnectionId,
      deviceId: command.deviceId,
      commandType: command.commandType,
      payload: command.payload,
      sequence: command.sequence,
      clientMutationId: command.clientMutationId,
      status: command.status,
      providerErrorCode: command.providerErrorCode,
      providerResult: command.providerResult,
      createdAt: command.createdAt.toISOString(),
      startedAt: command.startedAt?.toISOString() ?? null,
      completedAt: command.completedAt?.toISOString() ?? null,
    };
  }

  private deviceResponse(
    device: PlaybackDeviceEntity,
    provider: string,
    ownerUserId: string,
    role: "owner" | "grantee",
    permissions: readonly ControlPermission[],
    grantId: string | null,
  ): Response {
    return {
      id: device.id,
      ownerUserId,
      providerConnectionId: device.connectionId,
      provider,
      displayName: device.displayName,
      providerDeviceId: device.providerDeviceId,
      deviceType: device.deviceType,
      isAvailable: device.isAvailable,
      canPlay: device.canPlay,
      lastSyncError: device.lastSyncError,
      lastSyncedAt: device.lastSyncedAt?.toISOString() ?? null,
      playbackStatus: device.playbackStatus,
      canonicalTrackId: device.canonicalTrackId,
      positionMs: device.positionMs,
      role,
      permissions,
      ...(grantId ? { grantId } : {}),
    };
  }

  private deviceNotFound(): NotFoundException {
    return new NotFoundException({
      code: "CONTROL_DEVICE_NOT_FOUND",
      message: "Playback device not found.",
    });
  }

  private grantNotFound(): NotFoundException {
    return new NotFoundException({
      code: "CONTROL_GRANT_NOT_FOUND",
      message: "Control grant not found.",
    });
  }

  private commandNotFound(): NotFoundException {
    return new NotFoundException({
      code: "CONTROL_COMMAND_NOT_FOUND",
      message: "Control command not found.",
    });
  }

  private controlDenied(): ForbiddenException {
    return new ForbiddenException({
      code: "CONTROL_COMMAND_DENIED",
      message: "The command is not authorized for this device.",
    });
  }

  private commandEvent(command: ControlCommandEntity): Response {
    return {
      commandId: command.id,
      deviceId: command.deviceId,
      sequence: command.sequence,
      commandType: command.commandType,
      status: command.status,
      providerErrorCode: command.providerErrorCode,
      providerResult: command.providerResult,
    };
  }

  private async enqueue(
    manager: EntityManager,
    topic: string,
    deviceId: string,
    payload: Response,
  ): Promise<void> {
    const repository = manager.getRepository(VoteOutboxEntity);
    await repository.save(
      repository.create({
        topic,
        aggregateId: deviceId,
        payload,
        publishedAt: null,
      }),
    );
  }
}
