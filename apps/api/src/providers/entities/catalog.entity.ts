import { Column, Entity, PrimaryGeneratedColumn, Unique } from "typeorm";

@Entity({ name: "canonical_artists" })
@Unique("UQ_canonical_artists_normalized_name", ["normalizedName"])
export class CanonicalArtistEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "display_name", type: "varchar", length: 160 })
  displayName!: string;
  @Column({ name: "normalized_name", type: "varchar", length: 160 })
  normalizedName!: string;
}

@Entity({ name: "canonical_tracks" })
@Unique("UQ_canonical_tracks_identity_key", ["identityKey"])
export class CanonicalTrackEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ type: "varchar", length: 240 }) title!: string;
  @Column({ name: "duration_ms", type: "integer", nullable: true })
  durationMs!: number | null;
  @Column({ type: "boolean", nullable: true }) explicit!: boolean | null;
  @Column({ name: "normalized_title", type: "varchar", length: 240 })
  normalizedTitle!: string;
  @Column({ name: "identity_key", type: "varchar", length: 700 })
  identityKey!: string;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
}

@Entity({ name: "track_artists" })
@Unique("UQ_track_artists_pair", ["trackId", "artistId"])
export class TrackArtistEntity {
  @Column({ name: "track_id", type: "uuid", primary: true }) trackId!: string;
  @Column({ name: "artist_id", type: "uuid", primary: true }) artistId!: string;
}

@Entity({ name: "provider_track_mappings" })
@Unique("UQ_provider_track_mappings_identity", ["provider", "providerTrackId"])
export class ProviderTrackMappingEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ type: "varchar", length: 32 }) provider!: string;
  @Column({ name: "provider_track_id", type: "varchar", length: 240 })
  providerTrackId!: string;
  @Column({ name: "canonical_track_id", type: "uuid" })
  canonicalTrackId!: string;
  @Column({ name: "provider_title", type: "varchar", length: 240 })
  providerTitle!: string;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
}
