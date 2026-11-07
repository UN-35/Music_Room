import type { MigrationInterface, QueryRunner } from "typeorm";

export class AddVoteEventAutoplay1788866192491 implements MigrationInterface {
  name = "AddVoteEventAutoplay1788866192491";

  async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `ALTER TABLE "vote_events" ADD "autoplay_enabled" boolean NOT NULL DEFAULT false`,
    );
    await queryRunner.query(
      `ALTER TABLE "vote_events" ADD "autoplay_advance_id" uuid`,
    );
    await queryRunner.query(
      `ALTER TABLE "vote_events" ADD "autoplay_track_started_at" TIMESTAMP WITH TIME ZONE`,
    );
    await queryRunner.query(
      `ALTER TABLE "vote_events" ADD "autoplay_check_at" TIMESTAMP WITH TIME ZONE`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_vote_events_autoplay_due" ON "vote_events" ("autoplay_check_at") WHERE "autoplay_enabled"`,
    );
  }

  async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`DROP INDEX "IDX_vote_events_autoplay_due"`);
    await queryRunner.query(
      `ALTER TABLE "vote_events" DROP COLUMN "autoplay_check_at"`,
    );
    await queryRunner.query(
      `ALTER TABLE "vote_events" DROP COLUMN "autoplay_track_started_at"`,
    );
    await queryRunner.query(
      `ALTER TABLE "vote_events" DROP COLUMN "autoplay_advance_id"`,
    );
    await queryRunner.query(
      `ALTER TABLE "vote_events" DROP COLUMN "autoplay_enabled"`,
    );
  }
}
