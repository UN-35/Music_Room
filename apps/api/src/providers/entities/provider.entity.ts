import { Column, Entity, PrimaryGeneratedColumn, Unique } from "typeorm";

@Entity({ name: "provider_connections" })
@Unique("UQ_provider_connections_user_provider", ["userId", "provider"])
@Unique("UQ_provider_connections_control_owner", ["id", "userId"])
export class ProviderConnectionEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "user_id", type: "uuid" }) userId!: string;
  @Column({ type: "varchar", length: 32 }) provider!: string;
  @Column({ type: "varchar", length: 32 }) status!:
    "connected" | "disconnected";
  @Column({
    name: "provider_subject",
    type: "varchar",
    length: 240,
    nullable: true,
  })
  providerSubject!: string | null;
  @Column({ type: "jsonb", default: () => "'[]'::jsonb" }) scopes!: string[];
  @Column({
    name: "encrypted_access_token",
    type: "text",
    nullable: true,
    select: false,
  })
  encryptedAccessToken!: string | null;
  @Column({
    name: "encrypted_refresh_token",
    type: "text",
    nullable: true,
    select: false,
  })
  encryptedRefreshToken!: string | null;
  @Column({ name: "token_expires_at", type: "timestamptz", nullable: true })
  tokenExpiresAt!: Date | null;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
  @Column({ name: "updated_at", type: "timestamptz", default: () => "now()" })
  updatedAt!: Date;
}

@Entity({ name: "mobile_installations" })
@Unique("UQ_mobile_installations_user_installation", [
  "userId",
  "installationId",
])
export class MobileInstallationEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "user_id", type: "uuid" }) userId!: string;
  @Column({ name: "installation_id", type: "varchar", length: 128 })
  installationId!: string;
  @Column({ type: "varchar", length: 32 }) platform!: string;
  @Column({ name: "app_version", type: "varchar", length: 80 })
  appVersion!: string;
  @Column({ name: "device_description", type: "varchar", length: 160 })
  deviceDescription!: string;
  @Column({ name: "last_seen_at", type: "timestamptz", default: () => "now()" })
  lastSeenAt!: Date;
  @Column({ type: "boolean", default: true }) active!: boolean;
}

@Entity({ name: "playback_devices" })
@Unique("UQ_playback_devices_connection_provider_id", [
  "connectionId",
  "providerDeviceId",
])
@Unique("UQ_playback_devices_control_reference", [
  "id",
  "connectionId",
  "providerDeviceId",
])
export class PlaybackDeviceEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "connection_id", type: "uuid" }) connectionId!: string;
  @Column({ name: "provider_device_id", type: "varchar", length: 240 })
  providerDeviceId!: string;
  @Column({ name: "display_name", type: "varchar", length: 160 })
  displayName!: string;
  @Column({ name: "device_type", type: "varchar", length: 64 })
  deviceType!: string;
  @Column({ name: "is_available", type: "boolean", default: false })
  isAvailable!: boolean;
  @Column({ name: "can_play", type: "boolean", default: false })
  canPlay!: boolean;
  @Column({
    name: "last_sync_error",
    type: "varchar",
    length: 64,
    nullable: true,
  })
  lastSyncError!: string | null;
  @Column({ name: "last_synced_at", type: "timestamptz", nullable: true })
  lastSyncedAt!: Date | null;
  @Column({
    name: "playback_status",
    type: "varchar",
    length: 16,
    default: "stopped",
  })
  playbackStatus!: string;
  @Column({ name: "canonical_track_id", type: "uuid", nullable: true })
  canonicalTrackId!: string | null;
  @Column({ name: "position_ms", type: "integer", default: 0 })
  positionMs!: number;
  @Column({ name: "updated_at", type: "timestamptz", default: () => "now()" })
  updatedAt!: Date;
}
