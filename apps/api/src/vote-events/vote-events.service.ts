import { createHash } from "node:crypto";
import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  forwardRef,
  Inject,
  Injectable,
  NotFoundException,
} from "@nestjs/common";
import { InjectRepository } from "@nestjs/typeorm";
import { DataSource, EntityManager, Repository } from "typeorm";
import { AuditService } from "../audit/audit.service";
import { AUDIT_ACTIONS } from "../audit/audit-actions";
import type { ClientMetadata } from "../common/request/client-metadata";
import { ProvidersService } from "../providers/providers.service";
import {
  CanonicalArtistEntity,
  CanonicalTrackEntity,
} from "../providers/entities/catalog.entity";
import { BlockEntity } from "../social/entities/block.entity";
import { UserEntity } from "../auth/entities/user.entity";
import { ProfileEntity } from "../social/entities/profile.entity";
import { lockUsers, shareLockUsers } from "../common/database/lock-users";
import {
  CreateVoteEventDto,
  UpdateVoteEventDto,
  LocationDto,
  SuggestTrackDto,
  VoteDto,
} from "./vote-events.dto";
import {
  VoteAdvanceEntity,
  VoteEntity,
  VoteEventEntity,
  VoteEventInvitationEntity,
  VoteOutboxEntity,
  VoteSuggestionEntity,
} from "./entities/vote-event.entity";
import { VoteEventsGateway } from "./vote-events.gateway";
import { OutboxDispatcher } from "./outbox-dispatcher.service";

type Json = Record<string, unknown>;

/** First look at the device shortly after a song starts; later checks are
 * scheduled from the reported position by the autoplay worker. */
export const AUTOPLAY_FIRST_CHECK_MS = 5_000;

const AUTOPLAY_CLIENT: ClientMetadata = {
  installationId: "server-autoplay",
  platform: "server",
  device: "event autoplay",
  appVersion: "server",
  requestId: "autoplay",
  ipAddress: "127.0.0.1",
};

/** Stable per watched song, so two workers that both see the song end create
 * a single advance (advance() is idempotent per clientMutationId). */
export function autoplayMutationId(
  eventId: string,
  watchedAdvanceId: string | null,
): string {
  const hex = createHash("sha256")
    .update(`autoplay:${eventId}:${watchedAdvanceId ?? "start"}`)
    .digest("hex");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-4${hex.slice(13, 16)}-a${hex.slice(17, 20)}-${hex.slice(20, 32)}`;
}

@Injectable()
export class VoteEventsService {
  constructor(
    private readonly dataSource: DataSource,
    private readonly audit: AuditService,
    private readonly providers: ProvidersService,
    @Inject(forwardRef(() => VoteEventsGateway))
    private readonly gateway: VoteEventsGateway,
    @Inject(forwardRef(() => OutboxDispatcher))
    private readonly outbox: OutboxDispatcher,
    @InjectRepository(VoteEventEntity)
    private readonly events: Repository<VoteEventEntity>,
    @InjectRepository(VoteEventInvitationEntity)
    private readonly invitations: Repository<VoteEventInvitationEntity>,
    @InjectRepository(VoteSuggestionEntity)
    private readonly suggestions: Repository<VoteSuggestionEntity>,
    @InjectRepository(VoteEntity)
    private readonly votes: Repository<VoteEntity>,
    @InjectRepository(ProfileEntity)
    private readonly profiles: Repository<ProfileEntity>,
  ) {}

  async update(
    userId: string,
    id: string,
    input: UpdateVoteEventDto,
    client: ClientMetadata,
  ): Promise<Json> {
    const event = await this.eventOr404(id);
    if (event.hostUserId !== userId)
      throw new ForbiddenException({
        code: "EVENT_HOST_REQUIRED",
        message: "Only the event host can edit this event.",
      });
    if (event.status !== "active")
      throw new ConflictException({
        code: "EVENT_NOT_ACTIVE",
        message: "Ended events cannot be edited.",
      });
    if (
      input.votingPolicy === "location_and_time" &&
      (event.centerLatitude === null ||
        event.centerLongitude === null ||
        event.radiusMeters === null ||
        event.startsAt === null ||
        event.endsAt === null)
    )
      throw new BadRequestException({
        code: "LOCATION_POLICY_REQUIRED",
        message:
          "Location and time policy requires a center, radius, and time window.",
      });
    if (input.playbackDeviceId)
      await this.providers.assertOwnedDevice(userId, input.playbackDeviceId);
    const deviceChanged =
      input.playbackDeviceId !== undefined &&
      input.playbackDeviceId !== event.playbackDeviceId;
    const changes: Partial<VoteEventEntity> = {
      ...(input.title === undefined ? {} : { title: input.title.trim() }),
      ...(deviceChanged
        ? { playbackDeviceId: input.playbackDeviceId ?? null }
        : {}),
      ...(input.visibility === undefined
        ? {}
        : { visibility: input.visibility }),
      ...(input.votingPolicy === undefined
        ? {}
        : { votingPolicy: input.votingPolicy }),
    };
    // Write only the edited columns: the autoplay worker updates this row
    // concurrently, and saving the whole (stale) entity would undo its work.
    if (Object.keys(changes).length)
      await this.events.update({ id }, { ...changes, updatedAt: new Date() });
    Object.assign(event, changes);
    // Live playback was watching the old device: stop it; the host presses
    // Play again to continue on the new one.
    if (deviceChanged && (event.autoplayEnabled || event.autoplayAdvanceId)) {
      await this.disableAutoplayInBackground(id);
      event.autoplayEnabled = false;
    }
    await this.audit.record({
      actorUserId: userId,
      action: AUDIT_ACTIONS.VoteEventUpdate,
      outcome: "success",
      client,
      metadata: { eventId: id },
    });
    return this.eventResponse(event);
  }

  async remove(
    userId: string,
    id: string,
    client: ClientMetadata,
  ): Promise<void> {
    const event = await this.eventOr404(id);
    if (event.hostUserId !== userId)
      throw new ForbiddenException({
        code: "EVENT_HOST_REQUIRED",
        message: "Only the event host can delete this event.",
      });
    await this.dataSource.transaction(async (manager) => {
      const suggestions = await manager
        .getRepository(VoteSuggestionEntity)
        .findBy({ eventId: id });
      const suggestionIds = suggestions.map((row) => row.id);
      if (suggestionIds.length)
        await manager
          .getRepository(VoteEntity)
          .delete(suggestionIds.map((suggestionId) => ({ suggestionId })));
      await manager.getRepository(VoteAdvanceEntity).delete({ eventId: id });
      await manager.getRepository(VoteSuggestionEntity).delete({ eventId: id });
      await manager
        .getRepository(VoteEventInvitationEntity)
        .delete({ eventId: id });
      await manager.getRepository(VoteEventEntity).delete({ id });
    });
    await this.audit.record({
      actorUserId: userId,
      action: AUDIT_ACTIONS.VoteEventDelete,
      outcome: "success",
      client,
      metadata: { eventId: id },
    });
  }

  async create(
    userId: string,
    input: CreateVoteEventDto,
    client: ClientMetadata,
  ): Promise<Json> {
    if (
      input.votingPolicy === "location_and_time" &&
      (input.centerLatitude === undefined ||
        input.centerLongitude === undefined ||
        input.radiusMeters === undefined ||
        !input.startsAt ||
        !input.endsAt)
    )
      throw new BadRequestException({
        code: "LOCATION_POLICY_REQUIRED",
        message:
          "Location and time policy requires a center, radius, and time window.",
      });
    if (
      input.startsAt &&
      input.endsAt &&
      new Date(input.startsAt) >= new Date(input.endsAt)
    )
      throw new BadRequestException({
        code: "INVALID_TIME_WINDOW",
        message: "The event time window is invalid.",
      });
    if (input.playbackDeviceId)
      await this.providers.assertOwnedDevice(userId, input.playbackDeviceId);
    const event = await this.events.save(
      this.events.create({
        hostUserId: userId,
        title: input.title.trim(),
        visibility: input.visibility,
        votingPolicy: input.votingPolicy,
        playbackDeviceId: input.playbackDeviceId ?? null,
        status: "active",
        centerLatitude: input.centerLatitude ?? null,
        centerLongitude: input.centerLongitude ?? null,
        radiusMeters: input.radiusMeters ?? null,
        startsAt: input.startsAt ? new Date(input.startsAt) : null,
        endsAt: input.endsAt ? new Date(input.endsAt) : null,
        locationFreshnessSeconds: input.locationFreshnessSeconds ?? 120,
        maxAccuracyMeters: input.maxAccuracyMeters ?? 100,
      }),
    );
    await this.audit.record({
      actorUserId: userId,
      action: AUDIT_ACTIONS.VoteEventCreate,
      outcome: "success",
      client,
      metadata: {
        eventId: event.id,
        visibility: event.visibility,
        votingPolicy: event.votingPolicy,
      },
    });
    return this.eventResponse(event);
  }

  async discover(userId: string): Promise<Json[]> {
    const rows = await this.events.find({
      where: [
        { visibility: "public", status: "active" },
        { hostUserId: userId, status: "active" },
      ],
      order: { createdAt: "DESC" },
      take: 100,
    });
    const result: Json[] = [];
    for (const row of rows)
      if (await this.canView(row, userId)) result.push(this.eventResponse(row));
    const privateRows = await this.events
      .createQueryBuilder("e")
      .innerJoin(
        VoteEventInvitationEntity,
        "i",
        "i.event_id=e.id AND i.user_id=:userId",
        { userId },
      )
      .where("e.status='active' AND e.visibility='private'")
      .getMany();
    for (const row of privateRows)
      if (
        !result.some((event) => event.id === row.id) &&
        (await this.canView(row, userId))
      )
        result.push(this.eventResponse(row));
    return result;
  }

  async get(userId: string, id: string): Promise<Json> {
    const event = await this.eventOr404(id);
    if (!(await this.canView(event, userId))) throw this.notFound();
    return this.eventResponse(event);
  }

  async invite(
    userId: string,
    eventId: string,
    targetId: string,
    client: ClientMetadata,
  ): Promise<void> {
    await this.dataSource.transaction(async (manager) => {
      await lockUsers(manager, userId, targetId);
      const event = await this.lockEvent(manager, eventId);
      if (event.hostUserId !== userId)
        throw new ForbiddenException({
          code: "HOST_REQUIRED",
          message: "Only the host may manage invitations.",
        });
      if (
        userId === targetId ||
        !(await manager.getRepository(UserEntity).existsBy({ id: targetId }))
      )
        throw new NotFoundException({
          code: "USER_NOT_FOUND",
          message: "User not found.",
        });
      if (await this.blockedWith(manager, userId, targetId))
        throw new ConflictException({
          code: "BLOCKED_RELATIONSHIP",
          message: "This invitation is unavailable.",
        });
      await manager
        .getRepository(VoteEventInvitationEntity)
        .createQueryBuilder()
        .insert()
        .values({ eventId, userId: targetId })
        .orIgnore()
        .execute();
    });
    await this.audit.record({
      actorUserId: userId,
      action: AUDIT_ACTIONS.VoteEventInvite,
      outcome: "success",
      client,
      metadata: { eventId, userId: targetId },
    });
  }

  async listInvitations(userId: string, eventId: string): Promise<Json[]> {
    const event = await this.eventOr404(eventId);
    if (event.hostUserId !== userId)
      throw new ForbiddenException({
        code: "HOST_REQUIRED",
        message: "Only the host may view invitations.",
      });
    const rows = await this.invitations.find({
      where: { eventId },
      order: { createdAt: "ASC" },
    });
    return Promise.all(
      rows.map(async (row) => {
        const profile = await this.profiles.findOneBy({ userId: row.userId });
        return {
          eventId: row.eventId,
          createdAt: row.createdAt.toISOString(),
          user: {
            id: row.userId,
            displayName: profile?.publicDisplayName ?? "",
          },
        };
      }),
    );
  }
  async removeInvite(
    userId: string,
    eventId: string,
    targetId: string,
    client: ClientMetadata,
  ): Promise<void> {
    await this.dataSource.transaction(async (manager) => {
      await lockUsers(manager, userId, targetId);
      const locked = await this.lockEvent(manager, eventId);
      if (locked.hostUserId !== userId)
        throw new ForbiddenException({
          code: "HOST_REQUIRED",
          message: "Only the host may manage invitations.",
        });
      await manager
        .getRepository(VoteEventInvitationEntity)
        .delete({ eventId, userId: targetId });
      await this.enqueue(manager, "vote.access_changed", eventId, {
        eventId,
        userId: targetId,
      });
    });
    await this.outbox.nudge();
    await this.audit.record({
      actorUserId: userId,
      action: AUDIT_ACTIONS.VoteEventInviteRemove,
      outcome: "success",
      client,
      metadata: { eventId },
    });
  }

  async suggest(
    userId: string,
    eventId: string,
    input: SuggestTrackDto,
    client: ClientMetadata,
  ): Promise<Json> {
    const track = await this.dataSource
      .getRepository(CanonicalTrackEntity)
      .findOneBy({ id: input.canonicalTrackId });
    if (!track)
      throw new NotFoundException({
        code: "TRACK_NOT_FOUND",
        message: "Track not found.",
      });
    const eventForLock = await this.eventOr404(eventId);
    const result = await this.dataSource.transaction(async (manager) => {
      // Shared locks: participants run concurrently (uniqueness is enforced by
      // constraints), while advance, invitation removal, and blocks take exclusive
      // locks on the same rows and therefore still order against every vote.
      await shareLockUsers(manager, userId, eventForLock.hostUserId);
      const event = await this.lockEvent(manager, eventId, "pessimistic_read");
      await this.authorizeParticipationLocked(
        manager,
        userId,
        event,
        input.location,
      );
      const existingSuggestion = await manager
        .getRepository(VoteSuggestionEntity)
        .findOneBy({ eventId, canonicalTrackId: input.canonicalTrackId });
      const inserted = await manager
        .getRepository(VoteSuggestionEntity)
        .createQueryBuilder()
        .insert()
        .values({
          eventId,
          canonicalTrackId: input.canonicalTrackId,
          suggesterUserId: userId,
        })
        .orIgnore()
        .execute();
      const suggestion = await manager
        .getRepository(VoteSuggestionEntity)
        .findOneByOrFail({ eventId, canonicalTrackId: input.canonicalTrackId });
      if (!existingSuggestion && inserted.identifiers.length > 0)
        await this.enqueue(manager, "vote.suggestion_added", eventId, {
          suggestionId: suggestion.id,
          eventId,
        });
      await this.audit.record({
        actorUserId: userId,
        action: AUDIT_ACTIONS.VoteEventSuggest,
        outcome: "success",
        client,
        metadata: { eventId, trackId: input.canonicalTrackId },
        manager,
      });
      return this.suggestionResponse(manager, suggestion);
    });
    await this.outbox.nudge();
    return result;
  }

  async vote(
    userId: string,
    eventId: string,
    suggestionId: string,
    input: VoteDto,
    client: ClientMetadata,
  ): Promise<Json> {
    const eventForLock = await this.eventOr404(eventId);
    const result = await this.dataSource.transaction(async (manager) => {
      // Shared locks: participants run concurrently (uniqueness is enforced by
      // constraints), while advance, invitation removal, and blocks take exclusive
      // locks on the same rows and therefore still order against every vote.
      await shareLockUsers(manager, userId, eventForLock.hostUserId);
      const event = await this.lockEvent(manager, eventId, "pessimistic_read");
      await this.authorizeParticipationLocked(
        manager,
        userId,
        event,
        input.location,
      );
      const suggestion = await manager
        .getRepository(VoteSuggestionEntity)
        .findOneBy({ id: suggestionId, eventId });
      if (!suggestion) throw this.notFound("SUGGESTION_NOT_FOUND");
      if (suggestion.status === "selected")
        throw new ConflictException({
          code: "SUGGESTION_ALREADY_SELECTED",
          message: "This suggestion has already been selected.",
        });
      const existingVote = await manager
        .getRepository(VoteEntity)
        .findOneBy({ suggestionId, userId });
      const inserted = await manager
        .getRepository(VoteEntity)
        .createQueryBuilder()
        .insert()
        .values({ eventId, suggestionId, userId })
        .orIgnore()
        .execute();
      if (!existingVote && inserted.identifiers.length > 0)
        await this.enqueue(manager, "vote.ranking_changed", eventId, {
          eventId,
          suggestionId,
        });
      await this.audit.record({
        actorUserId: userId,
        action: AUDIT_ACTIONS.VoteEventVote,
        outcome: "success",
        client,
        metadata: { eventId, suggestionId },
        manager,
      });
      return this.suggestionResponse(manager, suggestion);
    });
    await this.outbox.nudge();
    return result;
  }

  async queue(userId: string, eventId: string): Promise<Json> {
    const event = await this.eventOr404(eventId);
    if (!(await this.canView(event, userId))) throw this.notFound();
    const latestAdvance = await this.dataSource
      .getRepository(VoteAdvanceEntity)
      .findOne({ where: { eventId }, order: { createdAt: "DESC" } });
    const watched = event.autoplayAdvanceId
      ? await this.dataSource
          .getRepository(VoteAdvanceEntity)
          .findOneBy({ id: event.autoplayAdvanceId })
      : null;
    const userVotes = await this.votes.findBy({ eventId, userId });
    const votedIds = new Set(userVotes.map((vote) => vote.suggestionId));
    return {
      suggestions: (await this.ranked(this.dataSource.manager, eventId)).map(
        (suggestion) => ({
          ...suggestion,
          hasVoted: votedIds.has(suggestion.id as string),
        }),
      ),
      playbackStatus: latestAdvance?.playbackStatus,
      playbackError: latestAdvance?.playbackError,
      advanceId: latestAdvance?.id,
      autoplayEnabled: event.autoplayEnabled,
      // Only the song the server has seen on the device: it is cleared when
      // the song ends, the device moves on, or the host presses Stop.
      nowPlaying: watched
        ? await this.suggestionResponse(
            this.dataSource.manager,
            await this.suggestions.findOneByOrFail({
              id: watched.suggestionId,
            }),
          )
        : null,
      nowPlayingStatus: watched ? (event.nowPlayingStatus ?? "playing") : null,
    };
  }

  /**
   * Host presses Play: turn on live autoplay and start the current #1 track.
   * From then on the autoplay worker plays whatever is #1 when each song ends.
   */
  async startAutoplay(
    userId: string,
    eventId: string,
    clientMutationId: string,
    client: ClientMetadata,
  ): Promise<Json> {
    await this.dataSource.transaction(async (manager) => {
      await lockUsers(manager, userId);
      const event = await this.lockEvent(manager, eventId);
      this.assertHost(event, userId);
      if (event.status !== "active")
        throw new ConflictException({
          code: "EVENT_ENDED",
          message: "This event has ended.",
        });
      if (!event.playbackDeviceId)
        throw new ConflictException({
          code: "PLAYBACK_NOT_CONFIGURED",
          message: "Choose a playback device for this event first.",
        });
      if (!(await this.ranked(manager, eventId, true)).length)
        throw new ConflictException({
          code: "QUEUE_EMPTY",
          message: "There is no queued track to play.",
        });
      await manager.getRepository(VoteEventEntity).update(
        { id: eventId },
        {
          autoplayEnabled: true,
          autoplayAdvanceId: null,
          autoplayTrackStartedAt: null,
          autoplayCheckAt: null,
          nowPlayingStatus: null,
        },
      );
      await this.enqueue(manager, "vote.autoplay_changed", eventId, {
        eventId,
        autoplayEnabled: true,
      });
      await this.audit.record({
        actorUserId: userId,
        action: AUDIT_ACTIONS.VoteEventAutoplay,
        outcome: "success",
        client,
        metadata: { eventId, enabled: true },
        manager,
      });
    });
    return this.advance(userId, eventId, clientMutationId, client);
  }

  /** Host presses Stop: end autoplay and pause the event's device. */
  async stopAutoplay(
    userId: string,
    eventId: string,
    client: ClientMetadata,
  ): Promise<Json> {
    const event = await this.dataSource.transaction(async (manager) => {
      await lockUsers(manager, userId);
      const locked = await this.lockEvent(manager, eventId);
      this.assertHost(locked, userId);
      await this.disableAutoplay(manager, eventId);
      await this.audit.record({
        actorUserId: userId,
        action: AUDIT_ACTIONS.VoteEventAutoplay,
        outcome: "success",
        client,
        metadata: { eventId, enabled: false },
        manager,
      });
      return locked;
    });
    if (event.playbackDeviceId) {
      try {
        await this.providers.command(
          userId,
          event.playbackDeviceId,
          { action: "pause" },
          client,
        );
      } catch {
        // Stopping autoplay must not depend on the device still answering.
      }
    }
    await this.outbox.nudge();
    return this.queue(userId, eventId);
  }

  /**
   * Called by the autoplay worker when the watched song has finished: play the
   * current #1. Returns false when the queue is empty (autoplay keeps waiting).
   */
  async autoplayAdvance(event: VoteEventEntity): Promise<boolean> {
    try {
      await this.advance(
        event.hostUserId,
        event.id,
        autoplayMutationId(event.id, event.autoplayAdvanceId),
        AUTOPLAY_CLIENT,
      );
      return true;
    } catch (error) {
      if (
        error instanceof ConflictException &&
        (error.getResponse() as { code?: string }).code === "QUEUE_EMPTY"
      )
        return false;
      throw error;
    }
  }

  /** The event's last queued song is ending: pause instead of letting the
   * provider pick songs of its own (album continuation, recommendations). */
  async pauseEventDevice(event: VoteEventEntity): Promise<void> {
    if (!event.playbackDeviceId) return;
    try {
      await this.providers.command(
        event.hostUserId,
        event.playbackDeviceId,
        { action: "pause" },
        AUTOPLAY_CLIENT,
      );
    } catch {
      // Best effort: the device may already be idle or gone.
    }
  }

  async disableAutoplayInBackground(eventId: string): Promise<void> {
    await this.dataSource.transaction((manager) =>
      this.disableAutoplay(manager, eventId),
    );
    await this.outbox.nudge();
  }

  /** The watched song is over (or was replaced): nothing of this event plays. */
  async clearNowPlaying(
    eventId: string,
    watchedAdvanceId: string,
  ): Promise<void> {
    await this.dataSource.transaction(async (manager) => {
      const event = await this.lockEvent(manager, eventId);
      // A newer song started meanwhile (skip, Play): keep watching that one.
      if (event.autoplayAdvanceId !== watchedAdvanceId) return;
      await manager.getRepository(VoteEventEntity).update(
        { id: eventId },
        {
          autoplayAdvanceId: null,
          autoplayTrackStartedAt: null,
          nowPlayingStatus: null,
          autoplayCheckAt: event.autoplayEnabled ? new Date() : null,
        },
      );
      await this.enqueue(manager, "vote.playback_status_changed", eventId, {
        eventId,
        nowPlaying: false,
      });
    });
    await this.outbox.nudge();
  }

  /** Record a play/pause seen on the device for the watched song. */
  async setNowPlayingStatus(
    eventId: string,
    watchedAdvanceId: string,
    status: "playing" | "paused",
  ): Promise<void> {
    const result = await this.events
      .createQueryBuilder()
      .update()
      .set({ nowPlayingStatus: status })
      .where(
        "id = :eventId AND autoplay_advance_id = :watchedAdvanceId AND now_playing_status IS DISTINCT FROM :status",
        { eventId, watchedAdvanceId, status },
      )
      .execute();
    if (!result.affected) return;
    await this.dataSource.transaction((manager) =>
      this.enqueue(manager, "vote.playback_status_changed", eventId, {
        eventId,
        nowPlayingStatus: status,
      }),
    );
    await this.outbox.nudge();
  }

  private async disableAutoplay(
    manager: EntityManager,
    eventId: string,
  ): Promise<void> {
    await manager.getRepository(VoteEventEntity).update(
      { id: eventId },
      {
        autoplayEnabled: false,
        autoplayAdvanceId: null,
        autoplayTrackStartedAt: null,
        autoplayCheckAt: null,
        nowPlayingStatus: null,
      },
    );
    await this.enqueue(manager, "vote.autoplay_changed", eventId, {
      eventId,
      autoplayEnabled: false,
    });
  }

  /**
   * After a playback attempt: watch the song now on the device (so "now
   * playing" follows the device), or, when the device refused it, stop
   * watching and turn autoplay off so a broken device cannot drain the queue.
   */
  private async syncAutoplay(
    eventId: string,
    advanceId: string,
  ): Promise<void> {
    await this.dataSource.transaction(async (manager) => {
      const event = await this.lockEvent(manager, eventId);
      const advance = await manager
        .getRepository(VoteAdvanceEntity)
        .findOneByOrFail({ id: advanceId });
      if (advance.playbackStatus === "failed" || !event.playbackDeviceId) {
        if (event.autoplayEnabled) {
          await this.disableAutoplay(manager, eventId);
        } else if (event.autoplayAdvanceId) {
          await manager.getRepository(VoteEventEntity).update(
            { id: eventId },
            {
              autoplayAdvanceId: null,
              autoplayTrackStartedAt: null,
              autoplayCheckAt: null,
              nowPlayingStatus: null,
            },
          );
        }
        return;
      }
      const now = new Date();
      await manager.getRepository(VoteEventEntity).update(
        { id: eventId },
        {
          autoplayAdvanceId: advanceId,
          autoplayTrackStartedAt: now,
          autoplayCheckAt: new Date(now.getTime() + AUTOPLAY_FIRST_CHECK_MS),
          nowPlayingStatus: "playing",
        },
      );
    });
  }

  private assertHost(event: VoteEventEntity, userId: string): void {
    if (event.hostUserId !== userId)
      throw new ForbiddenException({
        code: "HOST_REQUIRED",
        message: "Only the host may control event playback.",
      });
  }

  async advance(
    userId: string,
    eventId: string,
    clientMutationId: string,
    client: ClientMetadata,
  ): Promise<Json> {
    const result = await this.dataSource.transaction(async (manager) => {
      await lockUsers(manager, userId);
      const event = await this.lockEvent(manager, eventId);
      if (event.hostUserId !== userId)
        throw new ForbiddenException({
          code: "HOST_REQUIRED",
          message: "Only the host may advance the queue.",
        });
      const ranked = await this.ranked(manager, eventId, true);
      const advanceRepo = manager.getRepository(VoteAdvanceEntity);
      const prior = await advanceRepo.findOneBy({ eventId, clientMutationId });
      if (prior) {
        const selected = await manager
          .getRepository(VoteSuggestionEntity)
          .findOneByOrFail({ id: prior.suggestionId });
        return {
          event,
          winner: await this.suggestionResponse(manager, selected),
          advanceId: prior.id,
          playbackStatus: prior.playbackStatus,
          playbackError: prior.playbackError,
          executePlayback: false,
        };
      }
      const winner = ranked[0];
      if (!winner)
        throw new ConflictException({
          code: "QUEUE_EMPTY",
          message: "There is no queued track to advance.",
        });
      await manager
        .getRepository(VoteSuggestionEntity)
        .update({ id: String(winner.id) }, { status: "selected" });
      const advance = await advanceRepo.save(
        advanceRepo.create({
          eventId,
          suggestionId: String(winner.id),
          hostUserId: userId,
          clientMutationId,
          playbackStatus: event.playbackDeviceId ? "pending" : "succeeded",
          playbackError: null,
        }),
      );
      await this.enqueue(manager, "vote.queue_advanced", eventId, {
        eventId,
        suggestionId: winner.id,
        advanceId: advance.id,
      });
      await this.audit.record({
        actorUserId: userId,
        action: AUDIT_ACTIONS.VoteEventAdvance,
        outcome: "success",
        client,
        metadata: { eventId, suggestionId: String(winner.id) },
        manager,
      });
      return { event, winner, advanceId: advance.id, executePlayback: true };
    });
    if (result.event.playbackDeviceId && result.executePlayback) {
      try {
        await this.providers.command(
          userId,
          result.event.playbackDeviceId,
          { action: "play", trackId: String(result.winner.canonicalTrackId) },
          client,
        );
        await this.dataSource
          .getRepository(VoteAdvanceEntity)
          .update({ id: result.advanceId }, { playbackStatus: "succeeded" });
        await this.recordPlayback(
          result.advanceId,
          result.event.id,
          "succeeded",
        );
      } catch (error) {
        await this.dataSource.getRepository(VoteAdvanceEntity).update(
          { id: result.advanceId },
          {
            playbackStatus: "failed",
            playbackError:
              error instanceof Error ? error.name : "PROVIDER_ERROR",
          },
        );
        await this.recordPlayback(result.advanceId, result.event.id, "failed");
      }
    }
    if (result.executePlayback)
      await this.syncAutoplay(result.event.id, result.advanceId);
    await this.outbox.nudge();
    const advance = await this.dataSource
      .getRepository(VoteAdvanceEntity)
      .findOneByOrFail({ id: result.advanceId });
    return {
      advanceId: advance.id,
      selected: result.winner,
      playbackStatus: advance.playbackStatus,
      playbackError: advance.playbackError,
      queue: await this.queue(userId, eventId),
    };
  }

  async retryPlayback(
    userId: string,
    eventId: string,
    advanceId: string,
    client: ClientMetadata,
  ): Promise<Json> {
    const advance = await this.dataSource
      .getRepository(VoteAdvanceEntity)
      .findOneBy({ id: advanceId, eventId, hostUserId: userId });
    if (!advance) throw this.notFound("ADVANCE_NOT_FOUND");
    const event = await this.eventOr404(eventId);
    if (!event.playbackDeviceId)
      throw new ConflictException({
        code: "PLAYBACK_NOT_CONFIGURED",
        message: "This event has no playback device.",
      });
    const suggestion = await this.suggestions.findOneByOrFail({
      id: advance.suggestionId,
      eventId,
    });
    try {
      await this.providers.command(
        userId,
        event.playbackDeviceId,
        { action: "play", trackId: suggestion.canonicalTrackId },
        client,
      );
      await this.dataSource
        .getRepository(VoteAdvanceEntity)
        .update(
          { id: advanceId },
          { playbackStatus: "succeeded", playbackError: null },
        );
      await this.recordPlayback(advanceId, eventId, "succeeded");
    } catch (error) {
      await this.dataSource.getRepository(VoteAdvanceEntity).update(
        { id: advanceId },
        {
          playbackStatus: "failed",
          playbackError: error instanceof Error ? error.name : "PROVIDER_ERROR",
        },
      );
      await this.recordPlayback(advanceId, eventId, "failed");
    }
    await this.syncAutoplay(eventId, advanceId);
    await this.outbox.nudge();
    const current = await this.dataSource
      .getRepository(VoteAdvanceEntity)
      .findOneByOrFail({ id: advanceId });
    return {
      advanceId: current.id,
      selected: await this.suggestionResponse(
        this.dataSource.manager,
        suggestion,
      ),
      playbackStatus: current.playbackStatus,
      playbackError: current.playbackError,
      queue: await this.queue(userId, eventId),
    };
  }

  async authorizeView(userId: string, eventId: string): Promise<boolean> {
    const event = await this.events.findOneBy({ id: eventId });
    return event ? this.canView(event, userId) : false;
  }
  private async authorizeParticipationLocked(
    manager: EntityManager,
    userId: string,
    event: VoteEventEntity,
    location?: LocationDto,
  ): Promise<VoteEventEntity> {
    const blocked = await this.blockedWith(manager, event.hostUserId, userId);
    const invited = await manager
      .getRepository(VoteEventInvitationEntity)
      .existsBy({ eventId: event.id, userId });
    if (
      event.hostUserId !== userId &&
      (blocked || (event.visibility === "private" && !invited))
    )
      throw this.notFound();
    if (
      event.votingPolicy === "invited_only" &&
      event.hostUserId !== userId &&
      !invited
    )
      throw new ForbiddenException({
        code: "VOTE_NOT_ALLOWED",
        message: "You are not allowed to vote in this event.",
      });
    if (
      event.votingPolicy === "location_and_time" &&
      !this.validLocation(event, location)
    )
      throw new ForbiddenException({
        code: "VOTE_NOT_ALLOWED",
        message: "The location and time voting policy is not satisfied.",
      });
    return event;
  }
  private validLocation(
    event: VoteEventEntity,
    location?: LocationDto,
  ): boolean {
    if (
      !location ||
      event.centerLatitude === null ||
      event.centerLongitude === null ||
      event.radiusMeters === null ||
      !event.startsAt ||
      !event.endsAt
    )
      return false;
    const now = Date.now();
    const captured = Date.parse(location.capturedAt);
    if (
      !Number.isFinite(location.latitude) ||
      !Number.isFinite(location.longitude) ||
      !Number.isFinite(location.accuracy) ||
      location.accuracy < 0 ||
      Number.isNaN(captured)
    )
      return false;
    if (
      now < event.startsAt.getTime() ||
      now > event.endsAt.getTime() ||
      now - captured < -30000 ||
      now - captured > event.locationFreshnessSeconds * 1000 ||
      location.accuracy > event.maxAccuracyMeters
    )
      return false;
    const r = 6371000;
    const p1 = (event.centerLatitude * Math.PI) / 180;
    const p2 = (location.latitude * Math.PI) / 180;
    const dp = ((location.latitude - event.centerLatitude) * Math.PI) / 180;
    const dl = ((location.longitude - event.centerLongitude) * Math.PI) / 180;
    const a =
      Math.sin(dp / 2) ** 2 +
      Math.cos(p1) * Math.cos(p2) * Math.sin(dl / 2) ** 2;
    return (
      2 * r * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a)) <= event.radiusMeters
    );
  }
  private async canView(
    event: VoteEventEntity,
    userId: string,
  ): Promise<boolean> {
    if (event.hostUserId === userId) return true;
    if (await this.blocked(event.hostUserId, userId)) return false;
    return (
      event.visibility === "public" ||
      (await this.invitations.existsBy({ eventId: event.id, userId }))
    );
  }
  private async blocked(a: string, b: string): Promise<boolean> {
    return this.dataSource.getRepository(BlockEntity).exists({
      where: [
        { blockerId: a, blockedId: b },
        { blockerId: b, blockedId: a },
      ],
    });
  }
  private async blockedWith(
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
  private async eventOr404(id: string): Promise<VoteEventEntity> {
    const event = await this.events.findOneBy({ id, status: "active" });
    if (!event) throw this.notFound();
    return event;
  }
  private notFound(code = "VOTE_EVENT_NOT_FOUND"): NotFoundException {
    return new NotFoundException({ code, message: "Vote event not found." });
  }
  private async usersExist(id: string): Promise<boolean> {
    return this.dataSource.getRepository(UserEntity).existsBy({ id });
  }
  private async lockEvent(
    manager: EntityManager,
    id: string,
    mode: "pessimistic_write" | "pessimistic_read" = "pessimistic_write",
  ): Promise<VoteEventEntity> {
    return manager
      .getRepository(VoteEventEntity)
      .createQueryBuilder("e")
      .setLock(mode)
      .where("e.id=:id", { id })
      .getOneOrFail();
  }
  private async ranked(
    manager: EntityManager,
    eventId: string,
    queued = false,
  ): Promise<Json[]> {
    const rows = await manager
      .getRepository(VoteSuggestionEntity)
      .createQueryBuilder("s")
      .where("s.event_id=:eventId", { eventId })
      .andWhere(queued ? "s.status='queued'" : "1=1")
      .getMany();
    const result = await Promise.all(
      rows.map(async (row) => ({
        row,
        count: await manager
          .getRepository(VoteEntity)
          .countBy({ suggestionId: row.id }),
      })),
    );
    result.sort(
      (a, b) =>
        b.count - a.count ||
        a.row.createdAt.getTime() - b.row.createdAt.getTime() ||
        a.row.id.localeCompare(b.row.id),
    );
    return Promise.all(
      result.map(({ row }) => this.suggestionResponse(manager, row)),
    );
  }
  private async suggestionResponse(
    manager: EntityManager,
    row: VoteSuggestionEntity,
  ): Promise<Json> {
    const count = await manager
      .getRepository(VoteEntity)
      .countBy({ suggestionId: row.id });
    const track = await manager
      .getRepository(CanonicalTrackEntity)
      .findOneBy({ id: row.canonicalTrackId });
    const links = (await manager.query(
      "SELECT artist_id FROM track_artists WHERE track_id = $1",
      [row.canonicalTrackId],
    )) as unknown as Array<{ artist_id: string }>;
    const artists = links.length
      ? await manager
          .getRepository(CanonicalArtistEntity)
          .findByIds(links.map((link) => link.artist_id))
      : [];
    return {
      id: row.id,
      canonicalTrackId: row.canonicalTrackId,
      suggesterUserId: row.suggesterUserId,
      voteCount: count,
      status: row.status,
      createdAt: row.createdAt.toISOString(),
      title: track?.title ?? "Unknown track",
      artists: artists.map((artist) => artist.displayName),
    };
  }
  private eventResponse(event: VoteEventEntity): Json {
    return {
      id: event.id,
      hostUserId: event.hostUserId,
      title: event.title,
      visibility: event.visibility,
      votingPolicy: event.votingPolicy,
      playbackDeviceId: event.playbackDeviceId,
      status: event.status,
      autoplayEnabled: event.autoplayEnabled,
      location:
        event.votingPolicy === "location_and_time"
          ? {
              centerLatitude: event.centerLatitude,
              centerLongitude: event.centerLongitude,
              radiusMeters: event.radiusMeters,
              startsAt: event.startsAt?.toISOString(),
              endsAt: event.endsAt?.toISOString(),
              locationFreshnessSeconds: event.locationFreshnessSeconds,
              maxAccuracyMeters: event.maxAccuracyMeters,
            }
          : undefined,
      createdAt: event.createdAt.toISOString(),
    };
  }
  private async enqueue(
    manager: EntityManager,
    topic: string,
    aggregateId: string,
    payload: Json,
  ): Promise<void> {
    await manager
      .getRepository(VoteOutboxEntity)
      .save(
        manager
          .getRepository(VoteOutboxEntity)
          .create({ topic, aggregateId, payload, publishedAt: null }),
      );
  }

  private async recordPlayback(
    advanceId: string,
    eventId: string,
    status: "succeeded" | "failed",
  ): Promise<void> {
    await this.dataSource.transaction(async (manager) => {
      await this.enqueue(manager, "vote.playback_status_changed", eventId, {
        advanceId,
        eventId,
        playbackStatus: status,
      });
    });
  }
}
