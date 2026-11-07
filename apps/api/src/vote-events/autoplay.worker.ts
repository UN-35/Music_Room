import {
  Injectable,
  Logger,
  type OnModuleDestroy,
  type OnModuleInit,
} from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { DataSource } from "typeorm";
import { CanonicalTrackEntity } from "../providers/entities/catalog.entity";
import { ProvidersService } from "../providers/providers.service";
import {
  VoteAdvanceEntity,
  VoteEventEntity,
  VoteSuggestionEntity,
} from "./entities/vote-event.entity";
import { VoteEventsService } from "./vote-events.service";

const POLL_MS = 2_000;
/** A claimed event is hidden from other workers this long while it is checked. */
const LEASE_MS = 30_000;
const BATCH = 20;
/** Check a playing song at least this often (seeks, skips in the Spotify app). */
const MAX_PLAYING_WAIT_MS = 5_000;
const PAUSED_WAIT_MS = 5_000;
const EMPTY_QUEUE_WAIT_MS = 5_000;
const ERROR_WAIT_MS = 10_000;
/** Treat a song this close to its end as finished: the next track starts
 * just before the end, so Spotify never moves on to a song of its own (the
 * next album track or its recommendations). */
const END_TOLERANCE_MS = 1_500;
/** Look this long before the end, landing inside END_TOLERANCE_MS. */
const EARLY_CHECK_MS = 1_000;

export type AutoplayDecision =
  | { kind: "ended" }
  | { kind: "taken_over" }
  | { kind: "wait"; delayMs: number; status: "playing" | "paused" };

/**
 * Decide, from what the device reports, whether the watched song is still on
 * or is over. Pure so edge cases are unit tested.
 */
export function decideAutoplay(input: {
  status: "playing" | "paused" | "stopped";
  positionMs: number;
  onExpectedTrack: boolean;
  durationMs: number | null;
  elapsedMs: number;
}): AutoplayDecision {
  const { status, positionMs, onExpectedTrack, durationMs, elapsedMs } = input;
  // The device left the watched song: it ended, was skipped (Next or a seek to
  // the end in Spotify), or Spotify moved on through the album. The worker
  // still checks whether another event owns the new song (a takeover).
  if (status === "stopped" || !onExpectedTrack) return { kind: "ended" };
  const remaining =
    durationMs === null ? null : Math.max(0, durationMs - positionMs);
  if (remaining !== null && remaining <= END_TOLERANCE_MS)
    return { kind: "ended" };
  if (status === "paused") {
    // Spotify parks a finished single-song play at position 0, paused.
    const finishedAndReset =
      positionMs < 1_000 &&
      elapsedMs >= (durationMs ?? 30_000) - END_TOLERANCE_MS;
    return finishedAndReset
      ? { kind: "ended" }
      : { kind: "wait", delayMs: PAUSED_WAIT_MS, status: "paused" };
  }
  // A provider that does not report progress (the demo provider) still ends
  // the song once its full duration has passed.
  if (
    durationMs !== null &&
    positionMs < 1_000 &&
    elapsedMs >= durationMs + END_TOLERANCE_MS
  )
    return { kind: "ended" };
  const delayMs =
    remaining === null
      ? MAX_PLAYING_WAIT_MS
      : Math.min(
          MAX_PLAYING_WAIT_MS,
          Math.max(500, remaining - EARLY_CHECK_MS),
        );
  return { kind: "wait", delayMs, status: "playing" };
}

/**
 * Drives event autoplay: for each event whose host pressed Play, watch the
 * event's device and, when the current song ends, play whatever is #1 in the
 * live vote ranking at that moment.
 */
@Injectable()
export class AutoplayWorker implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(AutoplayWorker.name);
  private timer: NodeJS.Timeout | undefined;
  private running: Promise<number> | undefined;
  private readonly enabled: boolean;

  constructor(
    private readonly dataSource: DataSource,
    private readonly events: VoteEventsService,
    private readonly providers: ProvidersService,
    config: ConfigService,
  ) {
    // Same switch as the control worker: background workers are off in tests,
    // which call tick() directly with a chosen clock.
    this.enabled = config.getOrThrow<boolean>("CONTROL_WORKER_ENABLED");
  }

  onModuleInit(): void {
    if (!this.enabled) return;
    this.timer = setInterval(() => {
      if (this.running) return;
      this.running = this.tick()
        .catch((error: unknown) => {
          this.logger.error(
            `Autoplay tick failed: ${error instanceof Error ? error.message : String(error)}`,
          );
          return 0;
        })
        .finally(() => (this.running = undefined));
    }, POLL_MS);
  }

  onModuleDestroy(): void {
    if (this.timer) clearInterval(this.timer);
  }

  /** Check every due autoplay event once. Returns how many were checked. */
  async tick(now: Date = new Date()): Promise<number> {
    const due = await this.dataSource.transaction(async (manager) => {
      const rows = await manager
        .getRepository(VoteEventEntity)
        .createQueryBuilder("e")
        .setLock("pessimistic_write")
        .setOnLocked("skip_locked")
        .where(
          "(e.autoplay_enabled = true OR e.autoplay_advance_id IS NOT NULL)",
        )
        .andWhere("e.autoplay_check_at <= :now", { now })
        .orderBy("e.autoplay_check_at", "ASC")
        .limit(BATCH)
        .getMany();
      if (rows.length)
        await manager.getRepository(VoteEventEntity).update(
          rows.map((row) => row.id),
          { autoplayCheckAt: new Date(now.getTime() + LEASE_MS) },
        );
      return rows;
    });
    for (const event of due) {
      try {
        await this.check(event, now);
      } catch (error) {
        this.logger.warn(
          `Autoplay check for event ${event.id} failed: ${error instanceof Error ? error.message : String(error)}`,
        );
        await this.reschedule(event.id, now, ERROR_WAIT_MS);
      }
    }
    return due.length;
  }

  private async check(event: VoteEventEntity, now: Date): Promise<void> {
    if (event.status !== "active" || !event.playbackDeviceId) {
      await this.events.disableAutoplayInBackground(event.id);
      return;
    }
    let endedOnOurSong = false;
    if (event.autoplayAdvanceId) {
      const { decision, onExpectedTrack } = await this.decide(event, now);
      if (decision.kind === "wait") {
        await this.events.setNowPlayingStatus(
          event.id,
          event.autoplayAdvanceId,
          decision.status,
        );
        await this.reschedule(event.id, now, decision.delayMs);
        return;
      }
      if (decision.kind === "taken_over") {
        // The device now plays something else: this event is no longer on it.
        await this.events.disableAutoplayInBackground(event.id);
        return;
      }
      await this.events.clearNowPlaying(event.id, event.autoplayAdvanceId);
      endedOnOurSong = onExpectedTrack;
    }
    if (!event.autoplayEnabled) return;
    // Song over (or nothing watched yet): play the current #1. advance()
    // watches the new song, or disables autoplay if playback failed.
    if (!(await this.events.autoplayAdvance(event))) {
      // Queue empty as our song ends: stop rather than let Spotify continue
      // with songs nobody suggested. A song someone picked is left alone.
      if (endedOnOurSong) await this.events.pauseEventDevice(event);
      await this.reschedule(event.id, now, EMPTY_QUEUE_WAIT_MS);
    }
  }

  private async decide(
    event: VoteEventEntity,
    now: Date,
  ): Promise<{ decision: AutoplayDecision; onExpectedTrack: boolean }> {
    const advance = await this.dataSource
      .getRepository(VoteAdvanceEntity)
      .findOneBy({ id: event.autoplayAdvanceId! });
    if (!advance)
      return { decision: { kind: "ended" }, onExpectedTrack: false };
    const suggestion = await this.dataSource
      .getRepository(VoteSuggestionEntity)
      .findOneByOrFail({ id: advance.suggestionId });
    const track = await this.dataSource
      .getRepository(CanonicalTrackEntity)
      .findOneBy({ id: suggestion.canonicalTrackId });
    const progress = await this.providers.playbackProgress(
      event.hostUserId,
      event.playbackDeviceId!,
      suggestion.canonicalTrackId,
    );
    const decision = decideAutoplay({
      ...progress,
      durationMs: track?.durationMs ?? null,
      elapsedMs:
        now.getTime() - (event.autoplayTrackStartedAt ?? now).getTime(),
    });
    if (
      decision.kind === "ended" &&
      !progress.onExpectedTrack &&
      progress.providerTrackId &&
      (await this.ownedByAnotherEvent(
        event.id,
        progress.providerDeviceId,
        progress.providerTrackId,
      ))
    )
      return {
        decision: { kind: "taken_over" },
        onExpectedTrack: progress.onExpectedTrack,
      };
    return { decision, onExpectedTrack: progress.onExpectedTrack };
  }

  /**
   * Is the device's current song the one another event is playing on the same
   * physical device (two events sharing one Spotify account)? Then this event
   * must let go rather than skip it.
   */
  private async ownedByAnotherEvent(
    eventId: string,
    providerDeviceId: string,
    providerTrackId: string,
  ): Promise<boolean> {
    const rows: unknown[] = await this.dataSource.query(
      `SELECT 1
         FROM vote_events other
         JOIN vote_advances a ON a.id = other.autoplay_advance_id
         JOIN vote_suggestions s ON s.id = a.suggestion_id
         JOIN provider_track_mappings m ON m.canonical_track_id = s.canonical_track_id
         JOIN playback_devices d ON d.id = other.playback_device_id
        WHERE other.id <> $1
          AND d.provider_device_id = $2
          AND m.provider_track_id = $3
        LIMIT 1`,
      [eventId, providerDeviceId, providerTrackId],
    );
    return rows.length > 0;
  }

  private async reschedule(
    eventId: string,
    now: Date,
    delayMs: number,
  ): Promise<void> {
    // Only while still active: a Stop pressed during the check wins.
    await this.dataSource
      .getRepository(VoteEventEntity)
      .createQueryBuilder()
      .update()
      .set({ autoplayCheckAt: new Date(now.getTime() + delayMs) })
      .where(
        "id = :eventId AND (autoplay_enabled = true OR autoplay_advance_id IS NOT NULL)",
        { eventId },
      )
      .execute();
  }
}
