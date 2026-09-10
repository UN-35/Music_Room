import {
  BadRequestException,
  ConflictException,
  Injectable,
  NotFoundException,
  ServiceUnavailableException,
  HttpException,
  HttpStatus,
  UnauthorizedException,
} from "@nestjs/common";
import { InjectRepository } from "@nestjs/typeorm";
import { DataSource, Repository } from "typeorm";
import { AuditService } from "../audit/audit.service";
import type { ClientMetadata } from "../common/request/client-metadata";
import { DemoProvider } from "./demo.provider";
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
  type ProviderDevice,
  type ProviderTrack,
} from "./provider.types";

@Injectable()
export class ProvidersService {
  constructor(
    private readonly dataSource: DataSource,
    private readonly audit: AuditService,
    private readonly demo: DemoProvider,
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

  async searchTracks(
    userId: string,
    query: string,
    client: ClientMetadata,
  ): Promise<Record<string, unknown>[]> {
    const providerTracks = await this.runProvider(() =>
      this.demo.searchTracks(query),
    );
    const result = await Promise.all(
      providerTracks.map((track) => this.resolveCanonical(track)),
    );
    await this.audit.record({
      actorUserId: userId,
      action: "catalog.search",
      outcome: "success",
      client,
      metadata: { provider: "demo" },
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
    const mapping = await this.mappings.findOneBy({ canonicalTrackId: id });
    return this.trackResponse(
      track,
      artists.map((artist) => artist.displayName),
      mapping,
    );
  }

  async connect(
    userId: string,
    provider: "demo" | "spotify",
    client: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    if (provider !== "demo")
      throw new ServiceUnavailableException({
        code: "PROVIDER_UNSUPPORTED",
        message: "This provider is not enabled.",
      });
    let connection = await this.connections.findOneBy({ userId, provider });
    if (!connection) {
      connection = await this.connections.save(
        this.connections.create({
          userId,
          provider,
          status: "connected",
          scopes: [],
        }),
      );
    } else if (connection.status !== "connected") {
      connection.status = "connected";
      connection.updatedAt = new Date();
      await this.connections.save(connection);
    }
    await this.audit.record({
      actorUserId: userId,
      action: "provider.connect",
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
    const connection = await this.ownedConnection(userId, id);
    connection.status = "disconnected";
    connection.updatedAt = new Date();
    await this.connections.save(connection);
    await this.audit.record({
      actorUserId: userId,
      action: "provider.disconnect",
      outcome: "success",
      client,
      metadata: { provider: connection.provider },
    });
  }

  async registerInstallation(
    userId: string,
    client: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    let installation = await this.installations.findOneBy({
      userId,
      installationId: client.installationId,
    });
    if (!installation) {
      installation = this.installations.create({
        userId,
        installationId: client.installationId,
        platform: client.platform,
        appVersion: client.appVersion,
        deviceDescription: client.device,
        active: true,
      });
    } else {
      installation.platform = client.platform;
      installation.appVersion = client.appVersion;
      installation.deviceDescription = client.device;
      installation.lastSeenAt = new Date();
      installation.active = true;
    }
    installation = await this.installations.save(installation);
    await this.audit.record({
      actorUserId: userId,
      action: "installation.register",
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
    if (connection.status !== "connected")
      throw new UnauthorizedException({
        code: "PROVIDER_NOT_CONNECTED",
        message: "Provider is not connected.",
      });
    let providerDevices: ProviderDevice[];
    try {
      providerDevices = await this.demo.listPlaybackDevices();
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
      const existing = await repository.findBy({ connectionId });
      for (const device of existing) {
        device.isAvailable = false;
        device.lastSyncError = null;
        device.lastSyncedAt = new Date();
        await repository.save(device);
      }
      for (const providerDevice of unique) {
        let device = await repository.findOneBy({
          connectionId,
          providerDeviceId: providerDevice.providerDeviceId,
        });
        device ??= repository.create({
          connectionId,
          providerDeviceId: providerDevice.providerDeviceId,
        });
        device.displayName = providerDevice.name;
        device.deviceType = providerDevice.type;
        device.isAvailable = providerDevice.isAvailable;
        device.canPlay = providerDevice.canPlay;
        device.lastSyncError = null;
        device.lastSyncedAt = new Date();
        await repository.save(device);
      }
    });
    await this.audit.record({
      actorUserId: userId,
      action: "playback_device.sync",
      outcome: "success",
      client,
      metadata: { provider: "demo" },
    });
    return this.listDevices(userId);
  }

  async listDevices(userId: string): Promise<Record<string, unknown>[]> {
    const rows = await this.devices
      .createQueryBuilder("d")
      .innerJoin(ProviderConnectionEntity, "c", "c.id = d.connection_id")
      .where("c.user_id = :userId", { userId })
      .getMany();
    return rows.map((device) => this.deviceResponse(device, "demo"));
  }

  async device(userId: string, id: string): Promise<Record<string, unknown>> {
    const device = await this.ownedDevice(userId, id);
    return this.deviceResponse(device, "demo");
  }

  async command(
    userId: string,
    id: string,
    input: PlaybackCommandDto,
    client: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    const device = await this.ownedDevice(userId, id);
    if (!device.isAvailable || !device.canPlay)
      throw new ConflictException({
        code: "DEVICE_UNAVAILABLE",
        message: "Playback device is unavailable.",
      });
    let state;
    try {
      if (input.action === "play") {
        if (!input.trackId)
          throw new BadRequestException({
            code: "TRACK_REQUIRED",
            message: "trackId is required for play.",
          });
        const mapping = await this.mappings.findOneBy({
          provider: "demo",
          canonicalTrackId: input.trackId,
        });
        if (!mapping)
          throw new NotFoundException({
            code: "TRACK_NOT_RESOLVED",
            message: "Track is not resolved for this provider.",
          });
        state = await this.demo.playTrack(
          device.providerDeviceId,
          mapping.providerTrackId,
        );
      } else if (input.action === "pause")
        state = await this.demo.pause(device.providerDeviceId);
      else if (input.action === "resume")
        state = await this.demo.resume(device.providerDeviceId);
      else if (input.action === "stop")
        state = await this.demo.stop(device.providerDeviceId);
      else state = await this.demo.next(device.providerDeviceId);
    } catch (error) {
      throw this.providerHttpError(error);
    }
    await this.dataSource.transaction(async (manager) => {
      const repository = manager.getRepository(PlaybackDeviceEntity);
      const locked = await repository
        .createQueryBuilder("d")
        .setLock("pessimistic_write")
        .where("d.id = :id", { id })
        .getOneOrFail();
      locked.playbackStatus = state.status;
      locked.positionMs = state.positionMs;
      locked.canonicalTrackId = state.providerTrackId
        ? ((
            await this.mappings.findOneBy({
              provider: "demo",
              providerTrackId: state.providerTrackId,
            })
          )?.canonicalTrackId ?? null)
        : null;
      await repository.save(locked);
    });
    await this.audit.record({
      actorUserId: userId,
      action: `playback.${input.action}`,
      outcome: "success",
      client,
      metadata: { deviceId: id },
    });
    return this.device(userId, id);
  }

  private async resolveCanonical(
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
      let canonical = await trackRepository.findOneBy({ identityKey });
      if (!canonical)
        canonical = await trackRepository.save(
          trackRepository.create({
            title: track.title,
            durationMs: track.durationMs,
            explicit: track.explicit,
            normalizedTitle,
            identityKey,
          }),
        );
      const artistIds: string[] = [];
      for (const name of track.artists) {
        const normalizedName = name.trim().toLocaleLowerCase();
        let artist = await artistRepository.findOneBy({ normalizedName });
        if (!artist)
          artist = await artistRepository.save(
            artistRepository.create({ displayName: name, normalizedName }),
          );
        artistIds.push(artist.id);
        await relationRepository.save(
          relationRepository.create({
            trackId: canonical.id,
            artistId: artist.id,
          }),
        );
      }
      let mapping = await mappingRepository.findOneBy({
        provider: "demo",
        providerTrackId: track.providerTrackId,
      });
      if (!mapping)
        mapping = await mappingRepository.save(
          mappingRepository.create({
            provider: "demo",
            providerTrackId: track.providerTrackId,
            canonicalTrackId: canonical.id,
            providerTitle: track.title,
          }),
        );
      return this.trackResponse(canonical, track.artists, mapping);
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
      return new UnauthorizedException({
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
    mapping: ProviderTrackMappingEntity | null,
  ): Record<string, unknown> {
    return {
      id: track.id,
      title: track.title,
      artists,
      durationMs: track.durationMs,
      explicit: track.explicit,
      provider: mapping?.provider ?? "demo",
      providerTrackId: mapping?.providerTrackId ?? null,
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
