import type { MigrationInterface, QueryRunner } from "typeorm";

export class CreateSocialSchema1788866192480 implements MigrationInterface {
  name = "CreateSocialSchema1788866192480";

  async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`
      CREATE TABLE "profiles" (
        "user_id" uuid PRIMARY KEY REFERENCES "users"("id") ON DELETE CASCADE,
        "public_display_name" varchar(80) NOT NULL DEFAULT '',
        "public_bio" varchar(500) NOT NULL DEFAULT '',
        "friends_note" varchar(500) NOT NULL DEFAULT '',
        "private_note" varchar(500) NOT NULL DEFAULT '',
        "updated_at" timestamptz NOT NULL DEFAULT now()
      )
    `);
    await queryRunner.query(`
      CREATE TABLE "friendships" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "user_a_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "user_b_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "requester_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "status" varchar(16) NOT NULL,
        "created_at" timestamptz NOT NULL DEFAULT now(),
        "updated_at" timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT "CHK_friendships_order" CHECK ("user_a_id" < "user_b_id"),
        CONSTRAINT "CHK_friendships_requester" CHECK ("requester_id" = "user_a_id" OR "requester_id" = "user_b_id"),
        CONSTRAINT "CHK_friendships_status" CHECK ("status" IN ('pending', 'accepted')),
        CONSTRAINT "UQ_friendships_pair" UNIQUE ("user_a_id", "user_b_id")
      )
    `);
    await queryRunner.query(
      `CREATE INDEX "IDX_friendships_requester_status" ON "friendships" ("requester_id", "status")`,
    );
    await queryRunner.query(`
      CREATE TABLE "user_blocks" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "blocker_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "blocked_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "created_at" timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT "CHK_user_blocks_self" CHECK ("blocker_id" <> "blocked_id"),
        CONSTRAINT "UQ_user_blocks_pair" UNIQUE ("blocker_id", "blocked_id")
      )
    `);
    await queryRunner.query(
      `CREATE INDEX "IDX_user_blocks_blocked" ON "user_blocks" ("blocked_id")`,
    );
    await queryRunner.query(`
      CREATE TABLE "music_preferences" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "kind" varchar(16) NOT NULL,
        "value" varchar(160) NOT NULL,
        "normalized_value" varchar(160) NOT NULL,
        "created_at" timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT "CHK_music_preferences_kind" CHECK ("kind" IN ('genre', 'artist', 'track')),
        CONSTRAINT "UQ_music_preferences_value" UNIQUE ("user_id", "kind", "normalized_value")
      )
    `);
    await queryRunner.query(
      `CREATE INDEX "IDX_music_preferences_lookup" ON "music_preferences" ("kind", "normalized_value")`,
    );
  }

  async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`DROP TABLE "music_preferences"`);
    await queryRunner.query(`DROP TABLE "user_blocks"`);
    await queryRunner.query(`DROP TABLE "friendships"`);
    await queryRunner.query(`DROP TABLE "profiles"`);
  }
}
