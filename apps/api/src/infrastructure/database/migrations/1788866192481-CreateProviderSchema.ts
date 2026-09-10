import type { MigrationInterface, QueryRunner } from "typeorm";

export class CreateProviderSchema1788866192481 implements MigrationInterface {
  name = "CreateProviderSchema1788866192481";

  async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`
      CREATE TABLE "canonical_artists" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "display_name" varchar(160) NOT NULL,
        "normalized_name" varchar(160) NOT NULL,
        CONSTRAINT "UQ_canonical_artists_normalized_name" UNIQUE ("normalized_name")
      )
    `);
    await queryRunner.query(`
      CREATE TABLE "canonical_tracks" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "title" varchar(240) NOT NULL,
        "duration_ms" integer,
        "explicit" boolean,
        "normalized_title" varchar(240) NOT NULL,
        "identity_key" varchar(700) NOT NULL,
        "created_at" timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT "UQ_canonical_tracks_identity_key" UNIQUE ("identity_key")
      )
    `);
    await queryRunner.query(`
      CREATE TABLE "track_artists" (
        "track_id" uuid NOT NULL REFERENCES "canonical_tracks"("id") ON DELETE CASCADE,
        "artist_id" uuid NOT NULL REFERENCES "canonical_artists"("id") ON DELETE CASCADE,
        PRIMARY KEY ("track_id", "artist_id")
      )
    `);
    await queryRunner.query(`
      CREATE TABLE "provider_track_mappings" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "provider" varchar(32) NOT NULL,
        "provider_track_id" varchar(240) NOT NULL,
        "canonical_track_id" uuid NOT NULL REFERENCES "canonical_tracks"("id") ON DELETE CASCADE,
        "provider_title" varchar(240) NOT NULL,
        "created_at" timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT "UQ_provider_track_mappings_identity" UNIQUE ("provider", "provider_track_id")
      )
    `);
    await queryRunner.query(`
      CREATE TABLE "provider_connections" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "provider" varchar(32) NOT NULL,
        "status" varchar(32) NOT NULL,
        "provider_subject" varchar(240),
        "scopes" jsonb NOT NULL DEFAULT '[]',
        "encrypted_access_token" text,
        "encrypted_refresh_token" text,
        "token_expires_at" timestamptz,
        "created_at" timestamptz NOT NULL DEFAULT now(),
        "updated_at" timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT "UQ_provider_connections_user_provider" UNIQUE ("user_id", "provider"),
        CONSTRAINT "CHK_provider_connections_status" CHECK ("status" IN ('connected', 'disconnected'))
      )
    `);
    await queryRunner.query(`
      CREATE TABLE "mobile_installations" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "installation_id" varchar(128) NOT NULL,
        "platform" varchar(32) NOT NULL,
        "app_version" varchar(80) NOT NULL,
        "device_description" varchar(160) NOT NULL,
        "last_seen_at" timestamptz NOT NULL DEFAULT now(),
        "active" boolean NOT NULL DEFAULT true,
        CONSTRAINT "UQ_mobile_installations_user_installation" UNIQUE ("user_id", "installation_id")
      )
    `);
    await queryRunner.query(`
      CREATE TABLE "playback_devices" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "connection_id" uuid NOT NULL REFERENCES "provider_connections"("id") ON DELETE CASCADE,
        "provider_device_id" varchar(240) NOT NULL,
        "display_name" varchar(160) NOT NULL,
        "device_type" varchar(64) NOT NULL,
        "is_available" boolean NOT NULL DEFAULT false,
        "can_play" boolean NOT NULL DEFAULT false,
        "last_sync_error" varchar(64),
        "last_synced_at" timestamptz,
        "playback_status" varchar(16) NOT NULL DEFAULT 'stopped',
        "canonical_track_id" uuid REFERENCES "canonical_tracks"("id") ON DELETE SET NULL,
        "position_ms" integer NOT NULL DEFAULT 0,
        "updated_at" timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT "UQ_playback_devices_connection_provider_id" UNIQUE ("connection_id", "provider_device_id"),
        CONSTRAINT "CHK_playback_devices_status" CHECK ("playback_status" IN ('playing', 'paused', 'stopped'))
      )
    `);
    await queryRunner.query(
      `CREATE INDEX "IDX_provider_mappings_canonical" ON "provider_track_mappings" ("canonical_track_id")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_playback_devices_connection" ON "playback_devices" ("connection_id")`,
    );
  }

  async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`DROP TABLE "playback_devices"`);
    await queryRunner.query(`DROP TABLE "mobile_installations"`);
    await queryRunner.query(`DROP TABLE "provider_connections"`);
    await queryRunner.query(`DROP TABLE "provider_track_mappings"`);
    await queryRunner.query(`DROP TABLE "track_artists"`);
    await queryRunner.query(`DROP TABLE "canonical_tracks"`);
    await queryRunner.query(`DROP TABLE "canonical_artists"`);
  }
}
