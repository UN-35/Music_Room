import { PlaylistsService } from "../playlists/playlists.service";
import { randomUUID } from "node:crypto";

import {
  Injectable,
  Logger,
  OnModuleDestroy,
  OnModuleInit,
} from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { DataSource } from "typeorm";

import { AuditService } from "../audit/audit.service";
import { AUDIT_ACTIONS } from "../audit/audit-actions";
import { lockUsers } from "../common/database/lock-users";
import { ProviderTrackMappingEntity } from "../providers/entities/catalog.entity";
import {
  PlaybackDeviceEntity,
  ProviderConnectionEntity,
} from "../providers/entities/provider.entity";
import { ProviderRegistry } from "../providers/provider.registry";
import {
  ProviderError,
  type ProviderPlaybackState,
} from "../providers/provider.types";
import { VoteOutboxEntity } from "../vote-events/entities/vote-event.entity";
import { ControlClock } from "./control.clock";
import {
  ControlCommandEntity,
  ControlDeviceQueueEntity,
} from "./entities/control.entity";
import {
  CONTROL_BATCH_SIZE,
  CONTROL_LEASE_MS,
  CONTROL_POLL_MS,
} from "./control.types";

export interface ClaimedControlCommand {
  command: ControlCommandEntity;
  leaseOwner: string;
}

@Injectable()
export class ControlCommandWorker implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(ControlCommandWorker.name);
  private timer: NodeJS.Timeout | undefined;
  private drainPromise: Promise<number> | undefined;
  private enabled: boolean;

  constructor(
    private readonly dataSource: DataSource,
    private readonly registry: ProviderRegistry,
    private readonly playlists: PlaylistsService,
    private readonly clock: ControlClock,
    private readonly audit: AuditService,
    config: ConfigService,
  ) {
    this.enabled = config.getOrThrow<boolean>("CONTROL_WORKER_ENABLED");
  }

  onModuleInit(): void {
    if (!this.enabled) return;
    this.timer = setInterval(() => this.nudgeInBackground(), CONTROL_POLL_MS);
    this.nudgeInBackground();
  }

  onModuleDestroy(): void {
    this.stop();
  }

  stop(): void {
    this.enabled = false;
    if (this.timer) clearInterval(this.timer);
    this.timer = undefined;
  }

  start(): void {
    if (this.enabled) return;
    this.enabled = true;
    this.timer = setInterval(() => this.nudgeInBackground(), CONTROL_POLL_MS);
  }

  nudge(): Promise<number> {
    if (!this.enabled) return Promise.resolve(0);
    return this.processAvailable();
  }

  processAvailable(limit = CONTROL_BATCH_SIZE): Promise<number> {
    if (!this.drainPromise) {
      this.drainPromise = this.drain(limit).finally(() => {
        this.drainPromise = undefined;
      });
    }
    return this.drainPromise;
  }

  async claimNext(): Promise<ClaimedControlCommand | null> {
    await this.recoverExpiredLeases();
    return this.dataSource.transaction(async (manager) => {
      const now = this.clock.now();
      const queueRepository = manager.getRepository(ControlDeviceQueueEntity);
      const queue = await queueRepository
        .createQueryBuilder("queue")
        .setLock("pessimistic_write")
        .setOnLocked("skip_locked")
        .where(
          "(queue.lease_expires_at IS NULL OR queue.lease_expires_at <= :now)",
          { now },
        )
        .andWhere(
          `EXISTS (
            SELECT 1 FROM control_commands pending
            WHERE pending.device_id = queue.device_id
              AND pending.status = 'pending'
          )`,
        )
        .orderBy("queue.updated_at", "ASC")
        .addOrderBy("queue.device_id", "ASC")
        .getOne();
      if (!queue) return null;

      const command = await manager
        .getRepository(ControlCommandEntity)
        .createQueryBuilder("command")
        .setLock("pessimistic_write")
        .where("command.device_id = :deviceId AND command.status = 'pending'", {
          deviceId: queue.deviceId,
        })
        .orderBy("command.sequence", "ASC")
        .getOne();
      if (!command) return null;

      const leaseOwner = randomUUID();
      command.status = "processing";
      command.executionAttempts += 1;
      command.startedAt ??= now;
      await manager.getRepository(ControlCommandEntity).save(command);
      queue.leaseCommandId = command.id;
      queue.leaseOwner = leaseOwner;
      queue.leaseExpiresAt = new Date(now.getTime() + CONTROL_LEASE_MS);
      queue.updatedAt = now;
      await queueRepository.save(queue);
      await this.enqueue(
        manager,
        "control.command_processing",
        command.deviceId,
        this.commandEvent(command),
      );
      return { command, leaseOwner };
    });
  }

  private async recoverExpiredLeases(): Promise<void> {
    const now = this.clock.now();
    const candidates = await this.dataSource
      .getRepository(ControlCommandEntity)
      .createQueryBuilder("command")
      .innerJoin(
        ControlDeviceQueueEntity,
        "queue",
        "queue.lease_command_id = command.id",
      )
      .where("queue.lease_expires_at <= :now", { now })
      .andWhere("command.status = 'processing'")
      .orderBy("command.started_at", "ASC")
      .limit(CONTROL_BATCH_SIZE)
      .getMany();

    for (const candidate of candidates) {
      await this.dataSource.transaction(async (manager) => {
        await this.lockUsersAndDevice(manager, candidate);
        const queue = await manager
          .getRepository(ControlDeviceQueueEntity)
          .createQueryBuilder("queue")
          .setLock("pessimistic_write")
          .where(
            "queue.device_id = :deviceId AND queue.lease_command_id = :commandId AND queue.lease_expires_at <= :now",
            {
              deviceId: candidate.deviceId,
              commandId: candidate.id,
              now: this.clock.now(),
            },
          )
          .getOne();
        if (!queue) return;
        const abandoned = await manager
          .getRepository(ControlCommandEntity)
          .createQueryBuilder("command")
          .setLock("pessimistic_write")
          .where("command.id = :id AND command.status = 'processing'", {
            id: candidate.id,
          })
          .getOne();
        if (!abandoned) {
          await this.releaseQueue(manager, queue);
          return;
        }
        abandoned.status = "failed";
        abandoned.providerErrorCode = "worker_lease_expired";
        abandoned.providerResult = { recovered: true, replayed: false };
        abandoned.completedAt = this.clock.now();
        await manager.getRepository(ControlCommandEntity).save(abandoned);
        await this.audit.recordStored({
          actorUserId: abandoned.actorUserId,
          action: AUDIT_ACTIONS.ControlCommandExecute,
          outcome: "failed",
          client: abandoned.requestContext,
          metadata: {
            commandId: abandoned.id,
            deviceId: abandoned.deviceId,
            commandType: abandoned.commandType,
            sequence: abandoned.sequence,
            providerErrorCode: abandoned.providerErrorCode,
          },
          manager,
        });
        await this.enqueue(
          manager,
          "control.command_failed",
          abandoned.deviceId,
          this.commandEvent(abandoned),
        );
        await this.releaseQueue(manager, queue);
      });
    }
  }

  private async drain(limit: number): Promise<number> {
    let processed = 0;
    while (processed < limit) {
      const claims: ClaimedControlCommand[] = [];
      while (processed + claims.length < limit) {
        const claim = await this.claimNext();
        if (!claim) break;
        claims.push(claim);
      }
      if (!claims.length) break;
      await Promise.all(claims.map((claim) => this.execute(claim)));
      processed += claims.length;
    }
    return processed;
  }

  private async execute(claim: ClaimedControlCommand): Promise<void> {
    const heartbeat = setInterval(
      () => void this.renewLease(claim).catch(() => undefined),
      Math.floor(CONTROL_LEASE_MS / 3),
    );
    try {
      const state = await this.executeProvider(claim.command);
      await this.completeSuccess(claim, state);
    } catch (error) {
      await this.completeFailure(claim, error);
    } finally {
      clearInterval(heartbeat);
    }
  }

  private async executeProvider(
    command: ControlCommandEntity,
  ): Promise<ProviderPlaybackState> {
    const [connection, device] = await Promise.all([
      this.dataSource.getRepository(ProviderConnectionEntity).findOneBy({
        id: command.providerConnectionId,
        userId: command.ownerUserId,
      }),
      this.dataSource.getRepository(PlaybackDeviceEntity).findOneBy({
        id: command.deviceId,
        connectionId: command.providerConnectionId,
        providerDeviceId: command.providerDeviceId,
      }),
    ]);
    if (!connection || connection.status !== "connected")
      throw new ProviderError(
        "authentication_required",
        "The provider connection is unavailable.",
      );
    if (!device || !device.isAvailable || !device.canPlay)
      throw new ProviderError(
        "device_unavailable",
        "The playback device is unavailable.",
      );
    const provider = this.registry.get(connection.provider);
    const context = this.registry.context(connection);
    if (command.commandType === "play" || command.commandType === "queue") {
      if (typeof command.payload.playlistId === "string") {
        if (
          command.commandType === "play"
            ? !provider.playTracks
            : !provider.queue
        )
          throw new ProviderError(
            "unsupported",
            "Playlist playback is unsupported.",
          );
        const playlist = await this.playlists.get(
          command.actorUserId,
          command.payload.playlistId,
        );
        const items = playlist.items as Array<{ canonicalTrackId: string }>;
        if (!items.length || items.length > 100)
          throw new ProviderError(
            "unsupported",
            "Playlist must contain 1 to 100 tracks.",
          );
        const trackIds: string[] = [];
        for (const item of items) {
          const mapping = await this.dataSource
            .getRepository(ProviderTrackMappingEntity)
            .findOneBy({
              provider: connection.provider,
              canonicalTrackId: item.canonicalTrackId,
            });
          if (!mapping)
            throw new ProviderError(
              "unsupported",
              "A playlist track is unavailable for this provider.",
            );
          trackIds.push(mapping.providerTrackId);
        }
        if (command.commandType === "queue" && provider.queue) {
          if (provider.queueTracks)
            return provider.queueTracks(
              context,
              command.providerDeviceId,
              trackIds,
            );
          let state: ProviderPlaybackState | undefined;
          for (const trackId of trackIds) {
            state = await provider.queue(
              context,
              command.providerDeviceId,
              trackId,
            );
          }
          return state!;
        }
        return provider.playTracks!(
          context,
          command.providerDeviceId,
          trackIds,
        );
      }
    }
    if (command.commandType === "play") {
      const trackId = command.payload.trackId;
      if (typeof trackId !== "string")
        throw new ProviderError("unsupported", "The play payload is invalid.");
      const mapping = await this.dataSource
        .getRepository(ProviderTrackMappingEntity)
        .findOneBy({
          provider: connection.provider,
          canonicalTrackId: trackId,
        });
      if (!mapping)
        throw new ProviderError(
          "unsupported",
          "The track is not resolved for this provider.",
        );
      return provider.playTrack(
        context,
        command.providerDeviceId,
        mapping.providerTrackId,
      );
    }
    if (command.commandType === "pause")
      return provider.pause(context, command.providerDeviceId);
    if (command.commandType === "resume")
      return provider.resume(context, command.providerDeviceId);
    if (command.commandType === "stop")
      return provider.stop(context, command.providerDeviceId);
    if (command.commandType === "next")
      return provider.next(context, command.providerDeviceId);
    const value = command.payload.value;
    if (command.commandType === "previous" && provider.previous)
      return provider.previous(context, command.providerDeviceId);
    if (
      command.commandType === "shuffle" &&
      provider.setShuffle &&
      typeof value === "number"
    )
      return provider.setShuffle(
        context,
        command.providerDeviceId,
        value !== 0,
      );
    if (
      command.commandType === "repeat" &&
      provider.setRepeat &&
      typeof value === "number" &&
      value >= 0 &&
      value <= 2
    )
      return provider.setRepeat(
        context,
        command.providerDeviceId,
        (["off", "track", "context"] as const)[value]!,
      );
    if (
      command.commandType === "volume" &&
      provider.setVolume &&
      typeof value === "number"
    )
      return provider.setVolume(context, command.providerDeviceId, value);
    if (
      command.commandType === "seek" &&
      provider.seek &&
      typeof value === "number"
    )
      return provider.seek(context, command.providerDeviceId, value);
    if (command.commandType === "queue" && provider.queue) {
      const trackId = command.payload.trackId;
      if (typeof trackId !== "string")
        throw new ProviderError("unsupported", "The queue payload is invalid.");
      const mapping = await this.dataSource
        .getRepository(ProviderTrackMappingEntity)
        .findOneBy({
          provider: connection.provider,
          canonicalTrackId: trackId,
        });
      if (!mapping)
        throw new ProviderError(
          "unsupported",
          "The track is not resolved for this provider.",
        );
      return provider.queue(
        context,
        command.providerDeviceId,
        mapping.providerTrackId,
      );
    }
    throw new ProviderError(
      "unsupported",
      "This provider does not support that command.",
    );
  }

  private async renewLease(claim: ClaimedControlCommand): Promise<void> {
    const now = this.clock.now();
    await this.dataSource.getRepository(ControlDeviceQueueEntity).update(
      {
        deviceId: claim.command.deviceId,
        leaseCommandId: claim.command.id,
        leaseOwner: claim.leaseOwner,
      },
      {
        leaseExpiresAt: new Date(now.getTime() + CONTROL_LEASE_MS),
        updatedAt: now,
      },
    );
  }

  private async completeSuccess(
    claim: ClaimedControlCommand,
    state: ProviderPlaybackState,
  ): Promise<void> {
    await this.dataSource.transaction(async (manager) => {
      await this.lockUsersAndDevice(manager, claim.command);
      const locked = await this.lockClaim(manager, claim);
      if (!locked) return;
      const { command, queue } = locked;
      const connection = await manager
        .getRepository(ProviderConnectionEntity)
        .findOneByOrFail({ id: command.providerConnectionId });
      let canonicalTrackId: string | null = null;
      if (state.providerTrackId) {
        const ids = [
          ...new Set(
            [state.linkedFromProviderTrackId, state.providerTrackId].filter(
              (id): id is string => !!id,
            ),
          ),
        ];
        const mappings = await manager
          .getRepository(ProviderTrackMappingEntity)
          .find({
            where: ids.map((providerTrackId) => ({
              provider: connection.provider,
              providerTrackId,
            })),
          });
        canonicalTrackId =
          ids
            .map((id) =>
              mappings.find((mapping) => mapping.providerTrackId === id),
            )
            .find((mapping) => mapping !== undefined)?.canonicalTrackId ?? null;
      }
      // A seek/skip/pause on this device changes when the song of any event
      // playing on it ends: have the event autoplay look again right away.
      await manager.query(
        `UPDATE vote_events e SET autoplay_check_at = now()
           FROM playback_devices d
          WHERE d.provider_device_id = (SELECT provider_device_id FROM playback_devices WHERE id = $1)
            AND e.playback_device_id = d.id
            AND (e.autoplay_enabled OR e.autoplay_advance_id IS NOT NULL)`,
        [command.deviceId],
      );
      command.status = "succeeded";
      command.providerErrorCode = null;
      command.providerResult = state.stateUnavailable
        ? { stateUnavailable: true }
        : {
            playbackStatus: state.status,
            canonicalTrackId,
            positionMs: state.positionMs,
          };
      command.completedAt = this.clock.now();
      await manager.getRepository(ControlCommandEntity).save(command);
      if (!state.stateUnavailable) {
        await manager.getRepository(PlaybackDeviceEntity).update(
          { id: command.deviceId },
          {
            playbackStatus: state.status,
            canonicalTrackId,
            positionMs: state.positionMs,
            updatedAt: this.clock.now(),
          },
        );
      }
      await this.audit.recordStored({
        actorUserId: command.actorUserId,
        action: AUDIT_ACTIONS.ControlCommandExecute,
        outcome: "success",
        client: command.requestContext,
        metadata: {
          commandId: command.id,
          deviceId: command.deviceId,
          commandType: command.commandType,
          sequence: command.sequence,
        },
        manager,
      });
      await this.enqueue(
        manager,
        "control.command_succeeded",
        command.deviceId,
        this.commandEvent(command),
      );
      if (!state.stateUnavailable) {
        await this.enqueue(
          manager,
          "control.device_state_changed",
          command.deviceId,
          {
            deviceId: command.deviceId,
            playbackStatus: state.status,
            canonicalTrackId,
            positionMs: state.positionMs,
            commandId: command.id,
            sequence: command.sequence,
          },
        );
      }
      await this.releaseQueue(manager, queue);
    });
  }

  private async completeFailure(
    claim: ClaimedControlCommand,
    error: unknown,
  ): Promise<void> {
    await this.dataSource.transaction(async (manager) => {
      await this.lockUsersAndDevice(manager, claim.command);
      const locked = await this.lockClaim(manager, claim);
      if (!locked) return;
      const { command, queue } = locked;
      command.status = "failed";
      command.providerErrorCode = this.failureCode(error);
      command.providerResult = {
        retryAfterSeconds:
          error instanceof ProviderError
            ? (error.retryAfterSeconds ?? null)
            : null,
      };
      command.completedAt = this.clock.now();
      await manager.getRepository(ControlCommandEntity).save(command);
      await this.audit.recordStored({
        actorUserId: command.actorUserId,
        action: AUDIT_ACTIONS.ControlCommandExecute,
        outcome: "failed",
        client: command.requestContext,
        metadata: {
          commandId: command.id,
          deviceId: command.deviceId,
          commandType: command.commandType,
          sequence: command.sequence,
          providerErrorCode: command.providerErrorCode,
        },
        manager,
      });
      await this.enqueue(
        manager,
        "control.command_failed",
        command.deviceId,
        this.commandEvent(command),
      );
      await this.releaseQueue(manager, queue);
    });
  }

  private async lockClaim(
    manager: import("typeorm").EntityManager,
    claim: ClaimedControlCommand,
  ): Promise<{
    command: ControlCommandEntity;
    queue: ControlDeviceQueueEntity;
  } | null> {
    const queue = await manager
      .getRepository(ControlDeviceQueueEntity)
      .createQueryBuilder("queue")
      .setLock("pessimistic_write")
      .where(
        "queue.device_id = :deviceId AND queue.lease_command_id = :commandId AND queue.lease_owner = :leaseOwner",
        {
          deviceId: claim.command.deviceId,
          commandId: claim.command.id,
          leaseOwner: claim.leaseOwner,
        },
      )
      .getOne();
    if (!queue) return null;
    const command = await manager
      .getRepository(ControlCommandEntity)
      .createQueryBuilder("command")
      .setLock("pessimistic_write")
      .where("command.id = :id AND command.status = 'processing'", {
        id: claim.command.id,
      })
      .getOne();
    return command ? { command, queue } : null;
  }

  private async lockUsersAndDevice(
    manager: import("typeorm").EntityManager,
    command: ControlCommandEntity,
  ): Promise<void> {
    await lockUsers(manager, command.actorUserId, command.ownerUserId);
    await manager
      .getRepository(PlaybackDeviceEntity)
      .createQueryBuilder("device")
      .setLock("pessimistic_write")
      .where("device.id = :deviceId", { deviceId: command.deviceId })
      .getOneOrFail();
  }

  nudgeInBackground(): void {
    void this.nudge().catch((error: unknown) => {
      this.logger.error(
        "Control command worker iteration failed; the queue will be retried.",
        error instanceof Error ? error.stack : String(error),
      );
    });
  }

  private async releaseQueue(
    manager: import("typeorm").EntityManager,
    queue: ControlDeviceQueueEntity,
  ): Promise<void> {
    queue.leaseCommandId = null;
    queue.leaseOwner = null;
    queue.leaseExpiresAt = null;
    queue.updatedAt = this.clock.now();
    await manager.getRepository(ControlDeviceQueueEntity).save(queue);
  }

  private failureCode(error: unknown): string {
    if (!(error instanceof ProviderError)) return "unavailable";
    if (error.code === "authentication_required") return "auth_expired";
    if (error.code === "playback_forbidden")
      return "spotify_playback_forbidden";
    if (error.code === "unsupported") return "unsupported_command";
    return error.code;
  }

  private commandEvent(command: ControlCommandEntity): Record<string, unknown> {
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
    manager: import("typeorm").EntityManager,
    topic: string,
    deviceId: string,
    payload: Record<string, unknown>,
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
