import { Column, Entity, Index, PrimaryGeneratedColumn, Unique } from "typeorm";
export type VoteVisibility = "public" | "private";
export type VotingPolicy = "everyone" | "invited_only" | "location_and_time";
@Entity({ name: "vote_events" })
@Index("IDX_vote_events_visibility_status", ["visibility", "status"])
export class VoteEventEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "host_user_id", type: "uuid" }) hostUserId!: string;
  @Column({ type: "varchar", length: 160 }) title!: string;
  @Column({ type: "varchar", length: 16, default: "public" })
  visibility!: VoteVisibility;
  @Column({
    name: "voting_policy",
    type: "varchar",
    length: 32,
    default: "everyone",
  })
  votingPolicy!: VotingPolicy;
  @Column({ name: "playback_device_id", type: "uuid", nullable: true })
  playbackDeviceId!: string | null;
  @Column({ type: "varchar", length: 16, default: "active" }) status!:
    "active" | "ended";
  @Column({ name: "center_latitude", type: "double precision", nullable: true })
  centerLatitude!: number | null;
  @Column({
    name: "center_longitude",
    type: "double precision",
    nullable: true,
  })
  centerLongitude!: number | null;
  @Column({ name: "radius_meters", type: "double precision", nullable: true })
  radiusMeters!: number | null;
  @Column({ name: "starts_at", type: "timestamptz", nullable: true })
  startsAt!: Date | null;
  @Column({ name: "ends_at", type: "timestamptz", nullable: true })
  endsAt!: Date | null;
  @Column({ name: "location_freshness_seconds", type: "integer", default: 120 })
  locationFreshnessSeconds!: number;
  @Column({
    name: "max_accuracy_meters",
    type: "double precision",
    default: 100,
  })
  maxAccuracyMeters!: number;
  /** Host-started live playback: when on, the server advances to the current
   * top-voted track each time the playing one ends. */
  @Column({ name: "autoplay_enabled", type: "boolean", default: false })
  autoplayEnabled!: boolean;
  /** What the device is doing with the watched song; null when nothing of
   * this event is playing. */
  @Column({
    name: "now_playing_status",
    type: "varchar",
    length: 16,
    nullable: true,
  })
  nowPlayingStatus!: "playing" | "paused" | null;
  /** The advance whose song is on the device right now (with or without
   * autoplay); cleared when that song ends or the device moves on. */
  @Column({ name: "autoplay_advance_id", type: "uuid", nullable: true })
  autoplayAdvanceId!: string | null;
  @Column({
    name: "autoplay_track_started_at",
    type: "timestamptz",
    nullable: true,
  })
  autoplayTrackStartedAt!: Date | null;
  /** When the autoplay worker should next look at the device. */
  @Column({ name: "autoplay_check_at", type: "timestamptz", nullable: true })
  autoplayCheckAt!: Date | null;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
  @Column({ name: "updated_at", type: "timestamptz", default: () => "now()" })
  updatedAt!: Date;
}
@Entity({ name: "vote_event_invitations" })
@Unique("UQ_vote_event_invitations_event_user", ["eventId", "userId"])
export class VoteEventInvitationEntity {
  @Column({ name: "event_id", type: "uuid", primary: true }) eventId!: string;
  @Column({ name: "user_id", type: "uuid", primary: true }) userId!: string;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
}
@Entity({ name: "vote_suggestions" })
@Unique("UQ_vote_suggestions_event_track", ["eventId", "canonicalTrackId"])
export class VoteSuggestionEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "event_id", type: "uuid" }) eventId!: string;
  @Column({ name: "canonical_track_id", type: "uuid" })
  canonicalTrackId!: string;
  @Column({ name: "suggester_user_id", type: "uuid" }) suggesterUserId!: string;
  @Column({ type: "varchar", length: 16, default: "queued" }) status!:
    "queued" | "selected";
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
}
@Entity({ name: "vote_event_votes" })
@Unique("UQ_vote_event_votes_suggestion_user", ["suggestionId", "userId"])
export class VoteEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "event_id", type: "uuid" }) eventId!: string;
  @Column({ name: "suggestion_id", type: "uuid" }) suggestionId!: string;
  @Column({ name: "user_id", type: "uuid" }) userId!: string;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
}
@Entity({ name: "vote_advances" })
@Unique("UQ_vote_advances_event_suggestion", ["eventId", "suggestionId"])
export class VoteAdvanceEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "event_id", type: "uuid" }) eventId!: string;
  @Column({ name: "suggestion_id", type: "uuid" }) suggestionId!: string;
  @Column({ name: "host_user_id", type: "uuid" }) hostUserId!: string;
  @Column({ name: "client_mutation_id", type: "uuid" })
  clientMutationId!: string;
  @Column({
    name: "playback_status",
    type: "varchar",
    length: 16,
    default: "pending",
  })
  playbackStatus!: "pending" | "succeeded" | "failed";
  @Column({
    name: "playback_error",
    type: "varchar",
    length: 64,
    nullable: true,
  })
  playbackError!: string | null;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
}
@Entity({ name: "outbox_events" })
export class VoteOutboxEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ type: "varchar", length: 80 }) topic!: string;
  @Column({ name: "aggregate_id", type: "uuid" }) aggregateId!: string;
  @Column({ type: "jsonb" }) payload!: Record<string, unknown>;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
  @Column({ name: "published_at", type: "timestamptz", nullable: true })
  publishedAt!: Date | null;
}
