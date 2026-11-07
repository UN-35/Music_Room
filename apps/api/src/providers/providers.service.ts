import {
  BadRequestException,
  ConflictException,
  Injectable,
  NotFoundException,
  ServiceUnavailableException,
  HttpException,
  HttpStatus,
  UnauthorizedException,
  ForbiddenException,
} from "@nestjs/common";
import { InjectRepository } from "@nestjs/typeorm";
import { DataSource, In, Repository } from "typeorm";
import { AuditService } from "../audit/audit.service";
import { AUDIT_ACTIONS, PLAYBACK_AUDIT_ACTIONS } from "../audit/audit-actions";
import type { ClientMetadata } from "../common/request/client-metadata";
import { ProviderRegistry } from "./provider.registry";
import {
  CanonicalArtistEntity,
  CanonicalTrackEntity,
  ProviderTrackMappingEntity,
  TrackArtistEntity,
} from "./entities/catalog.entity";
import {
  MobileInstallationEntity,
  PlaybackDeviceEntity,
  ProviderConnectionEntity,
} from "./entities/provider.entity";
import type { PlaybackCommandDto } from "./provider.dto";
import {
  ProviderError,
  type MusicProvider,
  type ProviderDevice,
  type ProviderPlaybackState,
  type ProviderTrack,
} from "./provider.types";

@Injectable()
export class ProvidersService {
  constructor(
    private readonly dataSource: DataSource,
    private readonly audit: AuditService,
    private readonly registry: ProviderRegistry,
    @InjectRepository(CanonicalArtistEntity)
    private readonly artists: Repository<CanonicalArtistEntity>,
    @InjectRepository(CanonicalTrackEntity)
    private readonly tracks: Repository<CanonicalTrackEntity>,
    @InjectRepository(ProviderTrackMappingEntity)
    private readonly mappings: Repository<ProviderTrackMappingEntity>,
    @InjectRepository(TrackArtistEntity)
    private readonly trackArtists: Repository<TrackArtistEntity>,
    @InjectRepository(MobileInstallationEntity)
    private readonly installations: Repository<MobileInstallationEntity>,
    @InjectRepository(PlaybackDeviceEntity)
    private readonly devices: Repository<PlaybackDeviceEntity>,
    @InjectRepository(ProviderConnectionEntity)
    private readonly connections: Repository<ProviderConnectionEntity>,
  ) {}

  async assertOwnedDevice(userId: string, id: string): Promise<void> {
    await this.ownedDevice(userId, id);
  }

  async searchTracks(
    userId: string,
    query: string,
    client: ClientMetadata,
  ): Promise<Record<string, unknown>[]> {
    const provider = this.registry.get(this.registry.activeProvider);
    const connection =
      provider.type === "spotify"
        ? await this.connections.findOneBy({
            userId,
            provider: "spotify",
            status: "connected",
          })
        : null;
    const providerTracks = await this.runProvider(() =>
      provider.searchTracks(
        query,
        connection ? this.registry.context(connection) : undefined,
      ),
    );
    const result = await Promise.all(
      providerTracks.map((track) =>
        this.resolveCanonical(provider.type, track),
      ),
    );
    await this.audit.record({
      actorUserId: userId,
      action: AUDIT_ACTIONS.CatalogSearch,
      outcome: "success",
      client,
      metadata: { provider: provider.type },
    });
    return result;
  }

  async track(id: string): Promise<Record<string, unknown>> {
    const track = await this.tracks.findOneBy({ id });
    if (!track)
      throw new NotFoundException({
        code: "TRACK_NOT_FOUND",
        message: "Track not found.",
      });
    const links = await this.trackArtists.findBy({ trackId: id });
    const artists = await this.artists.findBy(
      links.map((link) => ({ id: link.artistId })),
    );
    return this.trackResponse(
      track,
      artists.map((artist) => artist.displayName),
    );
  }

  async connect(
    userId: string,
    provider: "demo" | "spotify",
    client: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    if (provider === "spotify")
      throw new BadRequestException({
        code: "SPOTIFY_AUTH_REQUIRED",
        message: "Use the Spotify authorization flow to connect your account.",
      });
    try {
      this.registry.get(provider);
    } catch (error) {
      throw this.providerHttpError(error);
    }
    const connection = await this.dataSource.transaction(async (manager) => {
      await manager.query(
        `INSERT INTO provider_connections (user_id, provider, status, scopes)
         VALUES ($1, $2, 'connected', '[]'::jsonb)
         ON CONFLICT (user_id, provider) DO UPDATE SET status = 'connected', updated_at = now()`,
        [userId, provider],
      );
      return manager
        .getRepository(ProviderConnectionEntity)
        .findOneByOrFail({ userId, provider });
    });
    await this.audit.record({
      actorUserId: userId,
      action: AUDIT_ACTIONS.ProviderConnect,
      outcome: "success",
      client,
      metadata: { provider },
    });
    return this.connectionResponse(connection);
  }

  async listConnections(userId: string): Promise<Record<string, unknown>[]> {
    return (await this.connections.findBy({ userId })).map((connection) =>
      this.connectionResponse(connection),
    );
  }

  async disconnect(
    userId: string,
    id: string,
    client: ClientMetadata,
  ): Promise<void> {
    const connection = await this.dataSource.transaction(async (manager) => {
      const row = await manager
        .getRepository(ProviderConnectionEntity)
        .findOneBy({ id, userId });
      if (!row)
        throw new NotFoundException({
          code: "PROVIDER_CONNECTION_NOT_FOUND",
          message: "Provider connection not found.",
        });
      row.status = "disconnected";
      row.encryptedAccessToken = null;
      row.encryptedRefreshToken = null;
      row.tokenExpiresAt = null;
      row.updatedAt = new Date();
      await manager.getRepository(ProviderConnectionEntity).save(row);
      await manager
        .getRepository(PlaybackDeviceEntity)
        .update({ connectionId: id }, { isAvailable: false });
      return row;
    });
    await this.audit.record({
      actorUserId: userId,
      action: AUDIT_ACTIONS.ProviderDisconnect,
      outcome: "success",
      client,
      metadata: { provider: connection.provider },
    });
  }

  async registerInstallation(
    userId: string,
    client: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    const installation = await this.dataSource.transaction(async (manager) => {
      await manager.query(
        `INSERT INTO mobile_installations
          (user_id, installation_id, platform, app_version, device_description, active, last_seen_at)
         VALUES ($1, $2, $3, $4, $5, true, now())
         ON CONFLICT (user_id, installation_id) DO UPDATE SET
           platform = EXCLUDED.platform, app_version = EXCLUDED.app_version,
           device_description = EXCLUDED.device_description, active = true, last_seen_at = now()`,
        [
          userId,
          client.installationId,
          client.platform,
          client.appVersion,
          client.device,
        ],
      );
      return manager
        .getRepository(MobileInstallationEntity)
        .findOneByOrFail({ userId, installationId: client.installationId });
    });
    await this.audit.record({
      actorUserId: userId,
      action: AUDIT_ACTIONS.InstallationRegister,
      outcome: "success",
      client,
    });
    return this.installationResponse(installation);
  }

  async listInstallations(userId: string): Promise<Record<string, unknown>[]> {
    return (await this.installations.findBy({ userId })).map((installation) =>
      this.installationResponse(installation),
    );
  }

  async syncDevices(
    userId: string,
    connectionId: string,
    client: ClientMetadata,
  ): Promise<Record<string, unknown>[]> {
    const connection = await this.ownedConnection(userId, connectionId);
    await this.refreshDevices(userId, connectionId);
    await this.audit.record({
      actorUserId: userId,
      action: AUDIT_ACTIONS.PlaybackDeviceSync,
      outcome: "success",
      client,
      metadata: { provider: connection.provider },
    });
    return this.listDevices(userId);
  }

  async refreshDevices(userId: string, connectionId: string): Promise<void> {
    const connection = await this.ownedConnection(userId, connectionId);
    if (connection.status !== "connected")
      throw new UnauthorizedException({
        code: "PROVIDER_NOT_CONNECTED",
        message: "Provider is not connected.",
      });
    let provider: MusicProvider;
    try {
      provider = this.registry.get(connection.provider);
    } catch (error) {
      throw this.providerHttpError(error);
    }
    let providerDevices: ProviderDevice[];
    try {
      providerDevices = await provider.listPlaybackDevices(
        this.registry.context(connection),
      );
    } catch (error) {
      await this.markSyncFailure(connectionId, this.providerCode(error));
      throw this.providerHttpError(error);
    }
    const unique = [
      ...new Map(
        providerDevices.map((device) => [device.providerDeviceId, device]),
      ).values(),
    ];
    await this.dataSource.transaction(async (manager) => {
      const repository = manager.getRepository(PlaybackDeviceEntity);
      await repository
        .createQueryBuilder()
        .update(PlaybackDeviceEntity)
        .set({
          isAvailable: false,
          lastSyncError: null,
          lastSyncedAt: new Date(),
        })
        .where("connection_id = :connectionId", { connectionId })
        .execute();
      for (const providerDevice of unique) {
        await repository
          .createQueryBuilder()
          .insert()
          .values({
            connectionId,
            providerDeviceId: providerDevice.providerDeviceId,
            displayName: providerDevice.name,
            deviceType: providerDevice.type,
            isAvailable: providerDevice.isAvailable,
            canPlay: providerDevice.canPlay,
            lastSyncError: null,
            lastSyncedAt: new Date(),
          })
          .orUpdate(
            [
              "display_name",
              "device_type",
              "is_available",
              "can_play",
              "last_sync_error",
              "last_synced_at",
            ],
            ["connection_id", "provider_device_id"],
          )
          .execute();
      }
    });
  }

  async listDevices(userId: string): Promise<Record<string, unknown>[]> {
    const rows = await this.devices
      .createQueryBuilder("d")
      .innerJoin(ProviderConnectionEntity, "c", "c.id = d.connection_id")
      .where("c.user_id = :userId", { userId })
      .andWhere("c.provider = :provider", {
        provider: this.registry.activeProvider,
      })
      .getMany();
    const connectionIds = [
      ...new Set(rows.map((device) => device.connectionId)),
    ];
    const connections = connectionIds.length
      ? await this.connections.findBy({ id: In(connectionIds) })
      : [];
    const providers = new Map(
      connections.map((connection) => [connection.id, connection.provider]),
    );
    return rows.map((device) =>
      this.deviceResponse(
        device,
        providers.get(device.connectionId) ?? "unknown",
      ),
    );
  }

  async device(userId: string, id: string): Promise<Record<string, unknown>> {
    const device = await this.ownedDevice(userId, id);
    const connection = await this.connections.findOneByOrFail({
      id: device.connectionId,
    });
    return this.deviceResponse(device, connection.provider);
  }

  async command(
    userId: string,
    id: string,
    input: PlaybackCommandDto,
    client: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    let state: ProviderPlaybackState;
    await this.dataSource.transaction(async (manager) => {
      const repository = manager.getRepository(PlaybackDeviceEntity);
      const locked = await repository
        .createQueryBuilder("d")
        .innerJoin(ProviderConnectionEntity, "c", "c.id = d.connection_id")
        .setLock("pessimistic_write", undefined, ["d"])
        .where("d.id = :id AND c.user_id = :userId", { id, userId })
        .getOneOrFail();
      if (!locked.isAvailable || !locked.canPlay)
        throw new ConflictException({
          code: "DEVICE_UNAVAILABLE",
          message: "Playback device is unavailable.",
        });
      const connection = await manager
        .getRepository(ProviderConnectionEntity)
        .findOneByOrFail({ id: locked.connectionId });
      if (connection.status !== "connected")
        throw new UnauthorizedException({
          code: "PROVIDER_NOT_CONNECTED",
          message: "Provider is not connected.",
        });
      const provider = this.registry.get(connection.provider);
      const context = this.registry.context(connection);
      try {
        if (input.action === "play") {
          if (!input.trackId)
            throw new BadRequestException({
              code: "TRACK_REQUIRED",
              message: "trackId is required for play.",
            });
          const mapping = await manager
            .getRepository(ProviderTrackMappingEntity)
            .findOneBy({
              provider: connection.provider,
              canonicalTrackId: input.trackId,
            });
          if (!mapping)
            throw new NotFoundException({
              code: "TRACK_NOT_RESOLVED",
              message: "Track is not resolved for this provider.",
            });
          state = await provider.playTrack(
            context,
            locked.providerDeviceId,
            mapping.providerTrackId,
          );
        } else if (input.action === "pause")
          state = await provider.pause(context, locked.providerDeviceId);
        else if (input.action === "resume")
          state = await provider.resume(context, locked.providerDeviceId);
        else if (input.action === "stop")
          state = await provider.stop(context, locked.providerDeviceId);
        else state = await provider.next(context, locked.providerDeviceId);
      } catch (error) {
        throw this.providerHttpError(error);
      }
      locked.playbackStatus = state.status;
      locked.positionMs = state.positionMs;
      locked.canonicalTrackId = state.providerTrackId
        ? ((
            await manager.getRepository(ProviderTrackMappingEntity).findOneBy({
              provider: connection.provider,
              providerTrackId: state.providerTrackId,
            })
          )?.canonicalTrackId ?? null)
        : null;
      await repository.save(locked);
    });
    await this.audit.record({
      actorUserId: userId,
      action: PLAYBACK_AUDIT_ACTIONS[input.action],
      outcome: "success",
      client,
      metadata: { deviceId: id },
    });
    return this.device(userId, id);
  }

  /**
   * Read what the owner's device is playing right now, and whether it is still
   * the given canonical track. Used by event autoplay to detect a finished song.
   */
  async playbackProgress(
    userId: string,
    deviceId: string,
    canonicalTrackId: string,
  ): Promise<{
    status: ProviderPlaybackState["status"];
    positionMs: number;
    onExpectedTrack: boolean;
    providerTrackId: string | null;
    providerDeviceId: string;
  }> {
    const device = await this.ownedDevice(userId, deviceId);
    const connection = await this.connections.findOneByOrFail({
      id: device.connectionId,
    });
    if (connection.status !== "connected")
      throw new UnauthorizedException({
        code: "PROVIDER_NOT_CONNECTED",
        message: "Provider is not connected.",
      });
    const provider = this.registry.get(connection.provider);
    const state = await provider.getPlaybackState(
      this.registry.context(connection),
      device.providerDeviceId,
    );
    const mapping = await this.dataSource
      .getRepository(ProviderTrackMappingEntity)
      .findOneBy({ provider: connection.provider, canonicalTrackId });
    const expected = mapping?.providerTrackId;
    return {
      status: state.status,
      positionMs: state.positionMs,
      onExpectedTrack:
        expected !== undefined &&
        (state.providerTrackId === expected ||
          state.linkedFromProviderTrackId === expected),
      providerTrackId: state.providerTrackId,
      providerDeviceId: device.providerDeviceId,
    };
  }

  async resolveCanonical(
    providerType: string,
    track: ProviderTrack,
  ): Promise<Record<string, unknown>> {
    const normalizedArtists = track.artists
      .map((artist) => artist.trim().toLocaleLowerCase())
      .sort();
    const normalizedTitle = track.title.trim().toLocaleLowerCase();
    const identityKey = `${normalizedTitle}|${track.durationMs ?? "unknown"}|${normalizedArtists.join(",")}`;
    return this.dataSource.transaction(async (manager) => {
      const artistRepository = manager.getRepository(CanonicalArtistEntity);
      const trackRepository = manager.getRepository(CanonicalTrackEntity);
      const mappingRepository = manager.getRepository(
        ProviderTrackMappingEntity,
      );
      const relationRepository = manager.getRepository(TrackArtistEntity);
      await manager.query(
        `SELECT pg_advisory_xact_lock(hashtextextended($1, 0))`,
        [`${providerType}:${track.providerTrackId}`],
      );
      const existingMapping = await mappingRepository.findOneBy({
        provider: providerType,
        providerTrackId: track.providerTrackId,
      });
      if (existingMapping) {
        const existingTrack = await trackRepository.findOneByOrFail({
          id: existingMapping.canonicalTrackId,
        });
        const existingLinks = await relationRepository.findBy({
          trackId: existingTrack.id,
        });
        const existingArtists = await artistRepository.findBy(
          existingLinks.map((link) => ({ id: link.artistId })),
        );
        return this.trackResponse(
          existingTrack,
          existingArtists.map((artist) => artist.displayName),
        );
      }
      await trackRepository
        .createQueryBuilder()
        .insert()
        .values({
          title: track.title,
          durationMs: track.durationMs,
          explicit: track.explicit,
          normalizedTitle,
          identityKey,
        })
        .orIgnore()
        .execute();
      const canonical = await trackRepository.findOneByOrFail({ identityKey });
      for (const name of track.artists) {
        const normalizedName = name.trim().toLocaleLowerCase();
        await artistRepository
          .createQueryBuilder()
          .insert()
          .values({ displayName: name, normalizedName })
          .orIgnore()
          .execute();
        const artist = await artistRepository.findOneByOrFail({
          normalizedName,
        });
        await relationRepository
          .createQueryBuilder()
          .insert()
          .values({ trackId: canonical.id, artistId: artist.id })
          .orIgnore()
          .execute();
      }
      await mappingRepository
        .createQueryBuilder()
        .insert()
        .values({
          provider: providerType,
          providerTrackId: track.providerTrackId,
          canonicalTrackId: canonical.id,
          providerTitle: track.title,
        })
        .orIgnore()
        .execute();
      return this.trackResponse(canonical, track.artists);
    });
  }

  private async ownedConnection(
    userId: string,
    id: string,
  ): Promise<ProviderConnectionEntity> {
    const connection = await this.connections.findOneBy({ id, userId });
    if (!connection)
      throw new NotFoundException({
        code: "PROVIDER_CONNECTION_NOT_FOUND",
        message: "Provider connection not found.",
      });
    return connection;
  }

  private async ownedDevice(
    userId: string,
    id: string,
  ): Promise<PlaybackDeviceEntity> {
    const device = await this.devices
      .createQueryBuilder("d")
      .innerJoin(ProviderConnectionEntity, "c", "c.id = d.connection_id")
      .where("d.id = :id AND c.user_id = :userId", { id, userId })
      .getOne();
    if (!device)
      throw new NotFoundException({
        code: "PLAYBACK_DEVICE_NOT_FOUND",
        message: "Playback device not found.",
      });
    return device;
  }
  private async markSyncFailure(
    connectionId: string,
    code: string,
  ): Promise<void> {
    await this.devices.update(
      { connectionId },
      { lastSyncError: code, lastSyncedAt: new Date() },
    );
  }
  private async runProvider<T>(operation: () => Promise<T>): Promise<T> {
    try {
      return await operation();
    } catch (error) {
      throw this.providerHttpError(error);
    }
  }
  private providerCode(error: unknown): string {
    return error instanceof ProviderError ? error.code : "unavailable";
  }
  private providerHttpError(error: unknown): Error {
    const code = this.providerCode(error);
    const message =
      error instanceof ProviderError
        ? error.message
        : "Music provider unavailable.";
    if (code === "authentication_required")
      return new ForbiddenException({
        code: "PROVIDER_AUTH_REQUIRED",
        message,
      });
    if (code === "rate_limited")
      return new HttpException(
        {
          code: "PROVIDER_RATE_LIMITED",
          message,
        },
        HttpStatus.TOO_MANY_REQUESTS,
      );
    if (code === "timeout" || code === "unavailable")
      return new ServiceUnavailableException({
        code: "PROVIDER_UNAVAILABLE",
        message,
      });
    if (code === "device_unavailable")
      return new ConflictException({ code: "DEVICE_UNAVAILABLE", message });
    if (code === "unsupported")
      return new ServiceUnavailableException({
        code: "PROVIDER_UNSUPPORTED",
        message,
      });
    return new BadRequestException({ code: "PROVIDER_UNSUPPORTED", message });
  }
  private connectionResponse(
    connection: ProviderConnectionEntity,
  ): Record<string, unknown> {
    return {
      id: connection.id,
      provider: connection.provider,
      status: connection.status,
      scopes: connection.scopes,
    };
  }
  private installationResponse(
    installation: MobileInstallationEntity,
  ): Record<string, unknown> {
    return {
      id: installation.id,
      installationId: installation.installationId,
      platform: installation.platform,
      appVersion: installation.appVersion,
      deviceDescription: installation.deviceDescription,
      active: installation.active,
      lastSeenAt: installation.lastSeenAt,
    };
  }
  private trackResponse(
    track: CanonicalTrackEntity,
    artists: string[],
  ): Record<string, unknown> {
    return {
      id: track.id,
      title: track.title,
      artists,
      durationMs: track.durationMs,
      explicit: track.explicit,
    };
  }
  private deviceResponse(
    device: PlaybackDeviceEntity,
    provider: string,
  ): Record<string, unknown> {
    return {
      id: device.id,
      provider,
      displayName: device.displayName,
      providerDeviceId: device.providerDeviceId,
      deviceType: device.deviceType,
      isAvailable: device.isAvailable,
      canPlay: device.canPlay,
      lastSyncError: device.lastSyncError,
      playbackStatus: device.playbackStatus,
      canonicalTrackId: device.canonicalTrackId,
      positionMs: device.positionMs,
    };
  }
}
