import { randomUUID } from "node:crypto";

import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from "@nestjs/common";
import { InjectRepository } from "@nestjs/typeorm";
import { DataSource, EntityManager, Repository } from "typeorm";

import { UserEntity } from "../auth/entities/user.entity";
import { AUDIT_ACTIONS, PLAYLIST_AUDIT_ACTIONS } from "../audit/audit-actions";
import { AuditService } from "../audit/audit.service";
import { lockUsers } from "../common/database/lock-users";
import type { ClientMetadata } from "../common/request/client-metadata";
import {
  CanonicalArtistEntity,
  CanonicalTrackEntity,
  TrackArtistEntity,
} from "../providers/entities/catalog.entity";
import { BlockEntity } from "../social/entities/block.entity";
import { PreferenceEntity } from "../social/entities/preference.entity";
import { ProfileEntity } from "../social/entities/profile.entity";
import {
  PlaylistEntity,
  PlaylistInvitationEntity,
  PlaylistItemEntity,
  PlaylistMutationEntity,
} from "./entities/playlist.entity";
import { VoteOutboxEntity } from "../vote-events/entities/vote-event.entity";
import {
  AddPlaylistItemDto,
  CreatePlaylistDto,
  MovePlaylistItemDto,
  PlaylistMutationDto,
  RemovePlaylistItemDto,
  UpdatePlaylistDto,
} from "./playlists.dto";

type MutationResponse = Record<string, unknown>;
const INTERNAL_PLAYLIST_CLIENT: ClientMetadata = {
  installationId: "api-internal",
  platform: "server",
  device: "playlist-service",
  appVersion: "server",
  requestId: "internal-playlist-call",
  ipAddress: "internal",
};

@Injectable()
export class PlaylistsService {
  constructor(
    private readonly db: DataSource,
    @InjectRepository(PlaylistEntity)
    private readonly playlists: Repository<PlaylistEntity>,
    @InjectRepository(PlaylistInvitationEntity)
    private readonly invitations: Repository<PlaylistInvitationEntity>,
    @InjectRepository(BlockEntity)
    private readonly blocks: Repository<BlockEntity>,
    @InjectRepository(UserEntity)
    private readonly users: Repository<UserEntity>,
    @InjectRepository(PreferenceEntity)
    private readonly preferences: Repository<PreferenceEntity>,
    private readonly audit: AuditService,
  ) {}

  async create(
    userId: string,
    dto: CreatePlaylistDto,
    client: ClientMetadata = INTERNAL_PLAYLIST_CLIENT,
  ): Promise<MutationResponse> {
    if (!dto.title.trim()) {
      throw new BadRequestException({
        code: "PLAYLIST_TITLE_REQUIRED",
        message: "Playlist title cannot be blank.",
      });
    }
    return this.db.transaction(async (manager) => {
      const repository = manager.getRepository(PlaylistEntity);
      const playlist = await repository.save(
        repository.create({
          ownerUserId: userId,
          title: dto.title.trim(),
          description: dto.description?.trim() || null,
          visibility: dto.visibility,
          editPolicy: dto.editPolicy,
          currentRevision: 0,
        }),
      );
      await this.audit.record({
        actorUserId: userId,
        action: AUDIT_ACTIONS.PlaylistCreate,
        outcome: "success",
        client,
        manager,
        metadata: { playlistId: playlist.id },
      });
      return this.response(manager, playlist, true);
    });
  }

  async list(userId: string): Promise<MutationResponse[]> {
    const rows = await this.playlists.find({
      where: { ownerUserId: userId },
      order: { updatedAt: "DESC", id: "ASC" },
    });
    return Promise.all(
      rows.map((row) => this.response(this.db.manager, row, true)),
    );
  }

  async discover(userId: string): Promise<MutationResponse[]> {
    const rows = await this.playlists
      .createQueryBuilder("playlist")
      .where("playlist.visibility = 'public'")
      .orWhere("playlist.owner_user_id = :userId")
      .orWhere(
        `EXISTS (
          SELECT 1 FROM playlist_invitations invitation
          WHERE invitation.playlist_id = playlist.id
            AND invitation.invited_user_id = :userId
        )`,
      )
      .setParameter("userId", userId)
      .orderBy("playlist.updated_at", "DESC")
      .addOrderBy("playlist.id", "ASC")
      .getMany();
    const ownerIds = [...new Set(rows.map((row) => row.ownerUserId))].filter(
      (id) => id !== userId,
    );
    const blockedIds = ownerIds.length
      ? await this.blockedUserIds(userId, ownerIds)
      : new Set<string>();
    const visible = rows.filter(
      (row) => row.ownerUserId === userId || !blockedIds.has(row.ownerUserId),
    );
    const preferenceRows = await this.preferences.findBy({ userId });
    const preferences = new Map<string, Set<string>>();
    for (const preference of preferenceRows) {
      const values = preferences.get(preference.kind) ?? new Set<string>();
      values.add(preference.normalizedValue);
      preferences.set(preference.kind, values);
    }

    const ranked = await Promise.all(
      visible.map(async (playlist) => {
        const overlap = await this.tasteOverlap(playlist.id, preferences);
        const canEdit = await this.canEdit(this.db.manager, playlist, userId);
        return {
          playlistResponse: await this.response(
            this.db.manager,
            playlist,
            canEdit,
          ),
          tasteOverlap: overlap,
          updatedAt: playlist.updatedAt.getTime(),
          playlistId: playlist.id,
        };
      }),
    );
    ranked.sort(
      (a, b) =>
        Number((b.tasteOverlap as { score: number }).score) -
          Number((a.tasteOverlap as { score: number }).score) ||
        b.updatedAt - a.updatedAt ||
        a.playlistId.localeCompare(b.playlistId),
    );
    return ranked.map(({ playlistResponse, tasteOverlap }) => ({
      ...playlistResponse,
      tasteOverlap,
    }));
  }

  async get(userId: string, id: string): Promise<MutationResponse> {
    const playlist = await this.playlist(id);
    if (!(await this.canView(playlist, userId))) throw this.notFound();
    return this.response(
      this.db.manager,
      playlist,
      await this.canEdit(this.db.manager, playlist, userId),
    );
  }

  async update(
    userId: string,
    id: string,
    dto: UpdatePlaylistDto,
    client: ClientMetadata = INTERNAL_PLAYLIST_CLIENT,
  ): Promise<MutationResponse> {
    const changed = ["title", "description", "visibility", "editPolicy"].some(
      (key) => dto[key as keyof UpdatePlaylistDto] !== undefined,
    );
    if (!changed) {
      throw new BadRequestException({
        code: "PLAYLIST_EMPTY_UPDATE",
        message: "At least one playlist field must be provided.",
      });
    }
    if (dto.title !== undefined && !dto.title.trim()) {
      throw new BadRequestException({
        code: "PLAYLIST_TITLE_REQUIRED",
        message: "Playlist title cannot be blank.",
      });
    }
    return this.runMutation(
      userId,
      id,
      dto,
      "update",
      async (manager, playlist) => {
        if (dto.title !== undefined) playlist.title = dto.title.trim();
        if (dto.description !== undefined)
          playlist.description = dto.description?.trim() || null;
        if (dto.visibility !== undefined) playlist.visibility = dto.visibility;
        if (dto.editPolicy !== undefined) playlist.editPolicy = dto.editPolicy;
        await manager.getRepository(PlaylistEntity).save(playlist);
        return { playlist: await this.response(manager, playlist, true) };
      },
      client,
      [],
    );
  }

  async remove(
    userId: string,
    id: string,
    client: ClientMetadata = INTERNAL_PLAYLIST_CLIENT,
  ): Promise<void> {
    const playlist = await this.playlist(id);
    if (playlist.ownerUserId !== userId) throw new ForbiddenException();
    await this.db.transaction(async (manager) => {
      await lockUsers(manager, userId);
      const locked = await this.lock(manager, id);
      if (locked.ownerUserId !== userId) throw new ForbiddenException();
      const invited = await manager
        .getRepository(PlaylistInvitationEntity)
        .find({ where: { playlistId: id }, select: { invitedUserId: true } });
      const audience = [
        userId,
        ...(
          await Promise.all(
            invited.map(async (row) =>
              (await this.isBlockedWith(manager, userId, row.invitedUserId))
                ? null
                : row.invitedUserId,
            ),
          )
        ).filter((value): value is string => value !== null),
      ];
      const currentRevision = locked.currentRevision + 1;
      await manager.getRepository(VoteOutboxEntity).insert({
        topic: "playlist.deleted",
        aggregateId: id,
        payload: {
          playlistId: id,
          revision: currentRevision,
          ownerUserId: locked.ownerUserId,
          visibility: locked.visibility,
          authorizedUserIds: audience,
        },
      });
      await this.audit.record({
        actorUserId: userId,
        action: AUDIT_ACTIONS.PlaylistDelete,
        outcome: "success",
        client,
        manager,
        metadata: { playlistId: id },
      });
      await manager.getRepository(PlaylistEntity).delete(id);
    });
  }

  async invite(
    userId: string,
    id: string,
    targetId: string,
    dto: PlaylistMutationDto,
    client: ClientMetadata = INTERNAL_PLAYLIST_CLIENT,
  ): Promise<MutationResponse> {
    if (userId === targetId) {
      throw new ConflictException({
        code: "PLAYLIST_SELF_INVITATION",
        message: "The playlist owner cannot invite themselves.",
      });
    }
    return this.runMutation(
      userId,
      id,
      dto,
      "invite",
      async (manager, playlist) => {
        if (playlist.ownerUserId !== userId) throw new ForbiddenException();
        if (
          !(await manager.getRepository(UserEntity).existsBy({ id: targetId }))
        )
          throw this.notFound();
        if (await this.isBlockedWith(manager, userId, targetId))
          throw this.notFound();
        await manager
          .getRepository(PlaylistInvitationEntity)
          .insert({
            playlistId: id,
            invitedUserId: targetId,
            invitedByUserId: userId,
          })
          .catch((error: { code?: string }) => {
            if (error.code === "23505") {
              throw new ConflictException({
                code: "PLAYLIST_ALREADY_INVITED",
                message: "This user is already invited.",
              });
            }
            throw error;
          });
        return { playlistId: id, invitedUserId: targetId };
      },
      client,
      [targetId],
    );
  }

  async removeInvite(
    userId: string,
    id: string,
    targetId: string,
    dto: PlaylistMutationDto,
    client: ClientMetadata = INTERNAL_PLAYLIST_CLIENT,
  ): Promise<MutationResponse> {
    return this.runMutation(
      userId,
      id,
      dto,
      "remove_invitation",
      async (manager, playlist) => {
        if (playlist.ownerUserId !== userId) throw new ForbiddenException();
        const result = await manager
          .getRepository(PlaylistInvitationEntity)
          .delete({ playlistId: id, invitedUserId: targetId });
        if (result.affected === 0)
          throw new NotFoundException({
            code: "PLAYLIST_INVITATION_NOT_FOUND",
            message: "Playlist invitation not found.",
          });
        return { playlistId: id, invitedUserId: targetId, removed: true };
      },
      client,
      [targetId],
    );
  }

  async listInvitations(
    userId: string,
    id: string,
  ): Promise<MutationResponse[]> {
    const playlist = await this.playlist(id);
    if (playlist.ownerUserId !== userId) throw new ForbiddenException();
    const rows = await this.invitations.find({
      where: { playlistId: id },
      order: { createdAt: "ASC", invitedUserId: "ASC" },
    });
    return Promise.all(
      rows.map(async (row) => {
        const [user, profile] = await Promise.all([
          this.users.findOneByOrFail({ id: row.invitedUserId }),
          this.db.manager.getRepository(ProfileEntity).findOneBy({
            userId: row.invitedUserId,
          }),
        ]);
        return {
          playlistId: row.playlistId,
          invitedUserId: row.invitedUserId,
          invitedByUserId: row.invitedByUserId,
          createdAt: row.createdAt.toISOString(),
          user: {
            id: user.id,
            public: {
              displayName: profile?.publicDisplayName ?? "",
              bio: profile?.publicBio ?? "",
            },
          },
        };
      }),
    );
  }

  async add(
    userId: string,
    id: string,
    dto: AddPlaylistItemDto,
    client: ClientMetadata = INTERNAL_PLAYLIST_CLIENT,
  ): Promise<MutationResponse> {
    return this.runMutation(
      userId,
      id,
      dto,
      "add_item",
      async (manager) => {
        const input = dto;
        if (
          !(await manager
            .getRepository(CanonicalTrackEntity)
            .existsBy({ id: input.canonicalTrackId }))
        ) {
          throw new NotFoundException({
            code: "TRACK_NOT_FOUND",
            message: "Track not found.",
          });
        }
        const repository = manager.getRepository(PlaylistItemEntity);
        const items = await repository.find({
          where: { playlistId: id },
          order: { position: "ASC", id: "ASC" },
        });
        const position = Math.min(input.position ?? items.length, items.length);
        await repository
          .createQueryBuilder()
          .update()
          .set({ position: () => '"position" + 1' })
          .where('"playlist_id" = :id AND "position" >= :position', {
            id,
            position,
          })
          .execute();
        const item = await repository.save(
          repository.create({
            playlistId: id,
            canonicalTrackId: input.canonicalTrackId,
            position,
            addedByUserId: userId,
          }),
        );
        return { item: await this.itemResponse(manager, item) };
      },
      client,
    );
  }

  async removeItem(
    userId: string,
    id: string,
    dto: RemovePlaylistItemDto,
    client: ClientMetadata = INTERNAL_PLAYLIST_CLIENT,
  ): Promise<MutationResponse> {
    return this.runMutation(
      userId,
      id,
      dto,
      "remove_item",
      async (manager) => {
        const repository = manager.getRepository(PlaylistItemEntity);
        const item = await repository.findOneBy({
          id: dto.itemId,
          playlistId: id,
        });
        if (!item) throw this.itemNotFound();
        await repository.delete(item.id);
        await repository
          .createQueryBuilder()
          .update()
          .set({ position: () => '"position" - 1' })
          .where('"playlist_id" = :id AND "position" > :position', {
            id,
            position: item.position,
          })
          .execute();
        return { itemId: item.id, removed: true };
      },
      client,
    );
  }

  async move(
    userId: string,
    id: string,
    dto: MovePlaylistItemDto,
    client: ClientMetadata = INTERNAL_PLAYLIST_CLIENT,
  ): Promise<MutationResponse> {
    return this.runMutation(
      userId,
      id,
      dto,
      "move_item",
      async (manager) => {
        const repository = manager.getRepository(PlaylistItemEntity);
        const item = await repository.findOneBy({
          id: dto.itemId,
          playlistId: id,
        });
        if (!item) throw this.itemNotFound();
        const count = await repository.countBy({ playlistId: id });
        const target = Math.min(dto.position, count - 1);
        const old = item.position;
        if (target !== old) {
          if (target < old) {
            await repository
              .createQueryBuilder()
              .update()
              .set({ position: () => '"position" + 1' })
              .where(
                '"playlist_id" = :id AND "position" >= :target AND "position" < :old',
                { id, target, old },
              )
              .execute();
          } else {
            await repository
              .createQueryBuilder()
              .update()
              .set({ position: () => '"position" - 1' })
              .where(
                '"playlist_id" = :id AND "position" > :old AND "position" <= :target',
                { id, old, target },
              )
              .execute();
          }
          await repository.update(item.id, { position: target });
        }
        return { itemId: item.id, position: target };
      },
      client,
    );
  }

  private async runMutation(
    userId: string,
    playlistId: string,
    dto: PlaylistMutationDto,
    kind: keyof typeof PLAYLIST_AUDIT_ACTIONS,
    apply: (
      manager: EntityManager,
      playlist: PlaylistEntity,
    ) => Promise<MutationResponse>,
    client: ClientMetadata,
    additionalUserIds: string[] = [],
  ): Promise<MutationResponse> {
    return this.db.transaction(async (manager) => {
      const ownerId = await this.ownerId(manager, playlistId);
      await lockUsers(manager, userId, ownerId, ...additionalUserIds);
      const playlist = await this.lock(manager, playlistId);
      if (!(await this.canEdit(manager, playlist, userId)))
        throw this.notFound();

      const repository = manager.getRepository(PlaylistMutationEntity);
      const prior = await repository.findOneBy({
        playlistId,
        clientMutationId: dto.clientMutationId,
      });
      const requestBody = this.normalizedRequest(dto);
      if (prior) {
        const priorRequest = prior.metadata.request as {
          actorUserId: string;
          mutationType: string;
          body: Record<string, unknown>;
        };
        if (
          prior.actorUserId !== userId ||
          prior.mutationType !== kind ||
          JSON.stringify(this.sortObject(priorRequest.body)) !==
            JSON.stringify(this.sortObject(requestBody))
        ) {
          throw new ConflictException({
            code: "PLAYLIST_MUTATION_ID_REUSED",
            message:
              "The mutation identifier was already used for another edit.",
          });
        }
        return prior.metadata.response as MutationResponse;
      }
      if (playlist.currentRevision !== dto.baseRevision) {
        throw new ConflictException({
          code: "PLAYLIST_REVISION_CONFLICT",
          message: "Playlist revision is stale.",
        });
      }

      const result = await apply(manager, playlist);
      playlist.updatedAt = new Date();
      playlist.currentRevision += 1;
      await manager.getRepository(PlaylistEntity).save(playlist);
      if (
        result.playlist !== null &&
        typeof result.playlist === "object" &&
        !Array.isArray(result.playlist)
      ) {
        result.playlist = {
          ...(result.playlist as Record<string, unknown>),
          currentRevision: playlist.currentRevision,
          updatedAt: playlist.updatedAt.toISOString(),
        };
      }
      const mutationId = randomUUID();
      const response = {
        mutationId,
        clientMutationId: dto.clientMutationId,
        revision: playlist.currentRevision,
        ...result,
      };
      await repository.insert({
        id: mutationId,
        playlistId,
        revision: playlist.currentRevision,
        clientMutationId: dto.clientMutationId,
        actorUserId: userId,
        mutationType: kind,
        metadata: {
          request: {
            actorUserId: userId,
            mutationType: kind,
            body: requestBody,
          },
          response,
        },
      });
      await manager.getRepository(VoteOutboxEntity).insert({
        topic: this.topicForMutation(kind),
        aggregateId: playlistId,
        payload: {
          playlistId,
          revision: playlist.currentRevision,
          mutationId,
          clientMutationId: dto.clientMutationId,
          mutationType: kind,
          result,
        },
      });
      await this.audit.record({
        actorUserId: userId,
        action: PLAYLIST_AUDIT_ACTIONS[kind],
        outcome: "success",
        client,
        manager,
        metadata: { playlistId, revision: playlist.currentRevision },
      });
      return response;
    });
  }

  private topicForMutation(kind: string): string {
    switch (kind) {
      case "update":
        return "playlist.metadata_changed";
      case "invite":
      case "remove_invitation":
        return "playlist.invitation_changed";
      case "add_item":
        return "playlist.item_added";
      case "remove_item":
        return "playlist.item_removed";
      case "move_item":
        return "playlist.item_moved";
      default:
        return "playlist.changed";
    }
  }

  private normalizedRequest(dto: PlaylistMutationDto): Record<string, unknown> {
    const body = { ...(dto as object) } as Record<string, unknown>;
    delete body.baseRevision;
    delete body.clientMutationId;
    return body;
  }

  private sortObject(value: unknown): unknown {
    if (Array.isArray(value)) return value.map((item) => this.sortObject(item));
    if (value === null || typeof value !== "object") return value;
    return Object.fromEntries(
      Object.entries(value)
        .sort(([left], [right]) => left.localeCompare(right))
        .map(([key, entry]) => [key, this.sortObject(entry)]),
    );
  }

  private async ownerId(manager: EntityManager, id: string): Promise<string> {
    const playlist = await manager
      .getRepository(PlaylistEntity)
      .findOne({ where: { id }, select: { ownerUserId: true } });
    if (!playlist) throw this.notFound();
    return playlist.ownerUserId;
  }

  private async playlist(id: string): Promise<PlaylistEntity> {
    const playlist = await this.playlists.findOneBy({ id });
    if (!playlist) throw this.notFound();
    return playlist;
  }

  private async lock(
    manager: EntityManager,
    id: string,
  ): Promise<PlaylistEntity> {
    const playlist = await manager
      .getRepository(PlaylistEntity)
      .createQueryBuilder("playlist")
      .setLock("pessimistic_write")
      .where("playlist.id = :id", { id })
      .getOne();
    if (!playlist) throw this.notFound();
    return playlist;
  }

  private async canView(
    playlist: PlaylistEntity,
    userId: string,
  ): Promise<boolean> {
    if (playlist.ownerUserId === userId) return true;
    if (await this.isBlocked(playlist.ownerUserId, userId)) return false;
    if (playlist.visibility === "public") return true;
    return this.invitations.existsBy({
      playlistId: playlist.id,
      invitedUserId: userId,
    });
  }

  private async canEdit(
    manager: EntityManager,
    playlist: PlaylistEntity,
    userId: string,
  ): Promise<boolean> {
    if (playlist.ownerUserId === userId) return true;
    if (await this.isBlockedWith(manager, playlist.ownerUserId, userId))
      return false;
    const invited = await manager
      .getRepository(PlaylistInvitationEntity)
      .existsBy({ playlistId: playlist.id, invitedUserId: userId });
    if (playlist.visibility === "private" && !invited) return false;
    return playlist.editPolicy === "everyone" || invited;
  }

  private async isBlocked(a: string, b: string): Promise<boolean> {
    return this.blocks.exists({
      where: [
        { blockerId: a, blockedId: b },
        { blockerId: b, blockedId: a },
      ],
    });
  }

  private async isBlockedWith(
    manager: EntityManager,
    a: string,
    b: string,
  ): Promise<boolean> {
    return manager.getRepository(BlockEntity).exists({
      where: [
        { blockerId: a, blockedId: b },
        { blockerId: b, blockedId: a },
      ],
    });
  }

  private async blockedUserIds(
    viewerId: string,
    candidates: string[],
  ): Promise<Set<string>> {
    const rows = await this.blocks
      .createQueryBuilder("block")
      .select(
        "CASE WHEN block.blocker_id = :viewer THEN block.blocked_id ELSE block.blocker_id END",
        "other_id",
      )
      .where("block.blocker_id = :viewer OR block.blocked_id = :viewer", {
        viewer: viewerId,
      })
      .andWhere(
        "CASE WHEN block.blocker_id = :viewer THEN block.blocked_id ELSE block.blocker_id END IN (:...candidates)",
        { candidates },
      )
      .getRawMany<{ other_id: string }>();
    return new Set(rows.map((row) => row.other_id));
  }

  private async tasteOverlap(
    playlistId: string,
    preferences: Map<string, Set<string>>,
  ): Promise<{ score: number; sharedCount: number }> {
    const wantedTracks = preferences.get("track") ?? new Set<string>();
    const wantedArtists = preferences.get("artist") ?? new Set<string>();
    const rows = await this.db
      .getRepository(PlaylistItemEntity)
      .createQueryBuilder("item")
      .innerJoin(
        CanonicalTrackEntity,
        "track",
        "track.id = item.canonical_track_id",
      )
      .leftJoin(TrackArtistEntity, "ta", "ta.track_id = track.id")
      .leftJoin(CanonicalArtistEntity, "artist", "artist.id = ta.artist_id")
      .select("track.normalized_title", "track")
      .addSelect("artist.normalized_name", "artist")
      .where("item.playlist_id = :playlistId", { playlistId })
      .getRawMany<{ track: string; artist: string | null }>();
    const matchedTracks = new Set<string>();
    const matchedArtists = new Set<string>();
    for (const row of rows) {
      if (wantedTracks.has(row.track)) matchedTracks.add(row.track);
      if (row.artist && wantedArtists.has(row.artist))
        matchedArtists.add(row.artist);
    }
    const sharedCount = matchedTracks.size + matchedArtists.size;
    const denominator = wantedTracks.size + wantedArtists.size;
    return {
      sharedCount,
      score:
        denominator === 0 ? 0 : Math.round((sharedCount / denominator) * 100),
    };
  }

  private async response(
    manager: EntityManager,
    playlist: PlaylistEntity,
    canEdit: boolean,
  ): Promise<MutationResponse> {
    const rows = await manager
      .getRepository(PlaylistItemEntity)
      .createQueryBuilder("item")
      .innerJoin(
        CanonicalTrackEntity,
        "track",
        "track.id = item.canonical_track_id",
      )
      .leftJoin(
        TrackArtistEntity,
        "trackArtist",
        "trackArtist.track_id = track.id",
      )
      .leftJoin(
        CanonicalArtistEntity,
        "artist",
        "artist.id = trackArtist.artist_id",
      )
      .select("item.id", "id")
      .addSelect("item.canonical_track_id", "canonicalTrackId")
      .addSelect("item.position", "position")
      .addSelect("item.added_by_user_id", "addedByUserId")
      .addSelect("item.created_at", "createdAt")
      .addSelect("track.title", "title")
      .addSelect("artist.displayName", "artist")
      .where("item.playlist_id = :playlistId", { playlistId: playlist.id })
      .orderBy("item.position", "ASC")
      .addOrderBy("item.id", "ASC")
      .addOrderBy("artist.displayName", "ASC")
      .getRawMany<{
        id: string;
        canonicalTrackId: string;
        position: number;
        addedByUserId: string;
        createdAt: Date;
        title: string;
        artist: string | null;
      }>();
    const items = new Map<string, MutationResponse>();
    for (const row of rows) {
      const existing = items.get(row.id);
      if (existing) {
        if (row.artist) (existing.artists as string[]).push(row.artist);
        continue;
      }
      items.set(row.id, {
        id: row.id,
        canonicalTrackId: row.canonicalTrackId,
        title: row.title,
        artists: row.artist ? [row.artist] : [],
        position: row.position,
        addedByUserId: row.addedByUserId,
        createdAt: row.createdAt.toISOString(),
      });
    }
    return {
      ...playlist,
      canEdit,
      items: [...items.values()],
    };
  }

  private async itemResponse(
    manager: EntityManager,
    item: PlaylistItemEntity,
  ): Promise<MutationResponse> {
    const track = await manager
      .getRepository(CanonicalTrackEntity)
      .findOneByOrFail({ id: item.canonicalTrackId });
    const artists = await manager
      .getRepository(TrackArtistEntity)
      .createQueryBuilder("trackArtist")
      .innerJoin(
        CanonicalArtistEntity,
        "artist",
        "artist.id = trackArtist.artist_id",
      )
      .select("artist.displayName", "name")
      .where("trackArtist.track_id = :trackId", {
        trackId: item.canonicalTrackId,
      })
      .orderBy("artist.displayName", "ASC")
      .getRawMany<{ name: string }>();
    return {
      id: item.id,
      canonicalTrackId: item.canonicalTrackId,
      title: track.title,
      artists: artists.map((artist) => artist.name),
      position: item.position,
      addedByUserId: item.addedByUserId,
      createdAt: item.createdAt.toISOString(),
    };
  }

  private notFound(): NotFoundException {
    return new NotFoundException({
      code: "PLAYLIST_NOT_FOUND",
      message: "Playlist not found.",
    });
  }

  private itemNotFound(): NotFoundException {
    return new NotFoundException({
      code: "PLAYLIST_ITEM_NOT_FOUND",
      message: "Playlist item not found.",
    });
  }
}
