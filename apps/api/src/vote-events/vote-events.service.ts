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
import type { ClientMetadata } from "../common/request/client-metadata";
import { ProvidersService } from "../providers/providers.service";
import { CanonicalTrackEntity } from "../providers/entities/catalog.entity";
import { BlockEntity } from "../social/entities/block.entity";
import { UserEntity } from "../auth/entities/user.entity";
import {
  CreateVoteEventDto,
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

type Json = Record<string, unknown>;

@Injectable()
export class VoteEventsService {
  constructor(
    private readonly dataSource: DataSource,
    private readonly audit: AuditService,
    private readonly providers: ProvidersService,
    @Inject(forwardRef(() => VoteEventsGateway))
    private readonly gateway: VoteEventsGateway,
    @InjectRepository(VoteEventEntity)
    private readonly events: Repository<VoteEventEntity>,
    @InjectRepository(VoteEventInvitationEntity)
    private readonly invitations: Repository<VoteEventInvitationEntity>,
    @InjectRepository(VoteSuggestionEntity)
    private readonly suggestions: Repository<VoteSuggestionEntity>,
    @InjectRepository(VoteEntity)
    private readonly votes: Repository<VoteEntity>,
  ) {}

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
      action: "vote_event.create",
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
      if (!result.some((event) => event.id === row.id))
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
    const event = await this.eventOr404(eventId);
    if (event.hostUserId !== userId)
      throw new ForbiddenException({
        code: "HOST_REQUIRED",
        message: "Only the host may manage invitations.",
      });
    if (userId === targetId || !(await this.usersExist(targetId)))
      throw new NotFoundException({
        code: "USER_NOT_FOUND",
        message: "User not found.",
      });
    if (await this.blocked(userId, targetId))
      throw new ConflictException({
        code: "BLOCKED_RELATIONSHIP",
        message: "This invitation is unavailable.",
      });
    await this.invitations
      .createQueryBuilder()
      .insert()
      .values({ eventId, userId: targetId })
      .orIgnore()
      .execute();
    await this.audit.record({
      actorUserId: userId,
      action: "vote_event.invite",
      outcome: "success",
      client,
      metadata: { eventId, userId: targetId },
    });
  }
  async removeInvite(
    userId: string,
    eventId: string,
    targetId: string,
    client: ClientMetadata,
  ): Promise<void> {
    const event = await this.eventOr404(eventId);
    if (event.hostUserId !== userId)
      throw new ForbiddenException({
        code: "HOST_REQUIRED",
        message: "Only the host may manage invitations.",
      });
    await this.invitations.delete({ eventId, userId: targetId });
    await this.audit.record({
      actorUserId: userId,
      action: "vote_event.invite_remove",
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
    const event = await this.authorizeParticipation(
      userId,
      eventId,
      input.location,
    );
    const track = await this.dataSource
      .getRepository(CanonicalTrackEntity)
      .findOneBy({ id: input.canonicalTrackId });
    if (!track)
      throw new NotFoundException({
        code: "TRACK_NOT_FOUND",
        message: "Track not found.",
      });
    const result = await this.dataSource.transaction(async (manager) => {
      await this.lockEvent(manager, event.id);
      await manager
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
      await this.enqueue(manager, "vote.suggestion_added", eventId, {
        suggestionId: suggestion.id,
        eventId,
      });
      await this.audit.record({
        actorUserId: userId,
        action: "vote_event.suggest",
        outcome: "success",
        client,
        metadata: { eventId, trackId: input.canonicalTrackId },
        manager,
      });
      return this.suggestionResponse(manager, suggestion);
    });
    this.gateway.emit(eventId, "suggestion_added", result);
    return result;
  }

  async vote(
    userId: string,
    eventId: string,
    suggestionId: string,
    input: VoteDto,
    client: ClientMetadata,
  ): Promise<Json> {
    await this.authorizeParticipation(userId, eventId, input.location);
    const result = await this.dataSource.transaction(async (manager) => {
      const suggestion = await manager
        .getRepository(VoteSuggestionEntity)
        .findOneBy({ id: suggestionId, eventId });
      if (!suggestion) throw this.notFound("SUGGESTION_NOT_FOUND");
      await manager
        .getRepository(VoteEntity)
        .createQueryBuilder()
        .insert()
        .values({ eventId, suggestionId, userId })
        .orIgnore()
        .execute();
      await this.enqueue(manager, "vote.ranking_changed", eventId, {
        eventId,
        suggestionId,
      });
      await this.audit.record({
        actorUserId: userId,
        action: "vote_event.vote",
        outcome: "success",
        client,
        metadata: { eventId, suggestionId },
        manager,
      });
      return this.suggestionResponse(manager, suggestion);
    });
    this.gateway.emit(eventId, "ranking_changed", result);
    return result;
  }

  async queue(userId: string, eventId: string): Promise<Json> {
    const event = await this.eventOr404(eventId);
    if (!(await this.canView(event, userId))) throw this.notFound();
    return { suggestions: await this.ranked(this.dataSource.manager, eventId) };
  }

  async advance(
    userId: string,
    eventId: string,
    client: ClientMetadata,
  ): Promise<Json> {
    const result = await this.dataSource.transaction(async (manager) => {
      const event = await this.lockEvent(manager, eventId);
      if (event.hostUserId !== userId)
        throw new ForbiddenException({
          code: "HOST_REQUIRED",
          message: "Only the host may advance the queue.",
        });
      const ranked = await this.ranked(manager, eventId, true);
      const winner = ranked[0];
      if (!winner)
        throw new ConflictException({
          code: "QUEUE_EMPTY",
          message: "There is no queued track to advance.",
        });
      const advanceRepo = manager.getRepository(VoteAdvanceEntity);
      const existing = await advanceRepo.findOneBy({
        eventId,
        suggestionId: String(winner.id),
      });
      if (existing) return { event, winner, advanceId: existing.id };
      await manager
        .getRepository(VoteSuggestionEntity)
        .update({ id: String(winner.id) }, { status: "selected" });
      const advance = await advanceRepo.save(
        advanceRepo.create({
          eventId,
          suggestionId: String(winner.id),
          hostUserId: userId,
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
        action: "vote_event.advance",
        outcome: "success",
        client,
        metadata: { eventId, suggestionId: String(winner.id) },
        manager,
      });
      return { event, winner, advanceId: advance.id };
    });
    if (result.event.playbackDeviceId) {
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
      } catch (error) {
        await this.dataSource.getRepository(VoteAdvanceEntity).update(
          { id: result.advanceId },
          {
            playbackStatus: "failed",
            playbackError:
              error instanceof Error ? error.name : "PROVIDER_ERROR",
          },
        );
      }
    }
    return this.queue(userId, eventId);
  }

  async authorizeView(userId: string, eventId: string): Promise<boolean> {
    const event = await this.events.findOneBy({ id: eventId });
    return event ? this.canView(event, userId) : false;
  }
  private async authorizeParticipation(
    userId: string,
    eventId: string,
    location?: LocationDto,
  ): Promise<VoteEventEntity> {
    const event = await this.eventOr404(eventId);
    if (!(await this.canView(event, userId))) throw this.notFound();
    if (
      event.votingPolicy === "invited_only" &&
      event.hostUserId !== userId &&
      !(await this.invitations.existsBy({ eventId, userId }))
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
  ): Promise<VoteEventEntity> {
    return manager
      .getRepository(VoteEventEntity)
      .createQueryBuilder("e")
      .setLock("pessimistic_write")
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
    return {
      id: row.id,
      canonicalTrackId: row.canonicalTrackId,
      suggesterUserId: row.suggesterUserId,
      voteCount: count,
      status: row.status,
      createdAt: row.createdAt.toISOString(),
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
}
