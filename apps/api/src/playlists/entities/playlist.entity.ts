import { Column, Entity, Index, PrimaryGeneratedColumn, Unique } from "typeorm";

export type PlaylistVisibility = "public" | "private";
export type PlaylistEditPolicy = "everyone" | "invited_only";

@Entity({ name: "playlists" })
@Index("IDX_playlists_visibility", ["visibility"])
@Index("IDX_playlists_owner_updated", ["ownerUserId", "updatedAt"])
export class PlaylistEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "owner_user_id", type: "uuid" }) ownerUserId!: string;
  @Column({ type: "varchar", length: 160 }) title!: string;
  @Column({ type: "varchar", length: 1000, nullable: true }) description!:
    string | null;
  @Column({ type: "varchar", length: 16, default: "public" })
  visibility!: PlaylistVisibility;
  @Column({
    name: "edit_policy",
    type: "varchar",
    length: 16,
    default: "everyone",
  })
  editPolicy!: PlaylistEditPolicy;
  @Column({ name: "current_revision", type: "integer", default: 0 })
  currentRevision!: number;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
  @Column({ name: "updated_at", type: "timestamptz", default: () => "now()" })
  updatedAt!: Date;
}

@Entity({ name: "playlist_invitations" })
@Index("IDX_playlist_invitations_user", ["invitedUserId", "playlistId"])
export class PlaylistInvitationEntity {
  @Column({ name: "playlist_id", type: "uuid", primary: true })
  playlistId!: string;
  @Column({ name: "invited_user_id", type: "uuid", primary: true })
  invitedUserId!: string;
  @Column({ name: "invited_by_user_id", type: "uuid" })
  invitedByUserId!: string;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
}

@Entity({ name: "playlist_items" })
@Unique("UQ_playlist_items_order", ["playlistId", "position"])
export class PlaylistItemEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "playlist_id", type: "uuid" }) playlistId!: string;
  @Column({ name: "canonical_track_id", type: "uuid" })
  canonicalTrackId!: string;
  @Column({ type: "integer" }) position!: number;
  @Column({ name: "added_by_user_id", type: "uuid" }) addedByUserId!: string;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
}

@Entity({ name: "playlist_mutations" })
@Unique("UQ_playlist_mutations_playlist_revision", ["playlistId", "revision"])
@Unique("UQ_playlist_mutations_playlist_client", [
  "playlistId",
  "clientMutationId",
])
export class PlaylistMutationEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "playlist_id", type: "uuid" }) playlistId!: string;
  @Column({ type: "integer" }) revision!: number;
  @Column({ name: "client_mutation_id", type: "uuid" })
  clientMutationId!: string;
  @Column({ name: "actor_user_id", type: "uuid" }) actorUserId!: string;
  @Column({ name: "mutation_type", type: "varchar", length: 32 })
  mutationType!: string;
  @Column({ type: "jsonb" }) metadata!: Record<string, unknown>;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
}
