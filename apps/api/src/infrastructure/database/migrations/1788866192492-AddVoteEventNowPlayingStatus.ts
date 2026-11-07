import type { MigrationInterface, QueryRunner } from "typeorm";

/**
 * The event now tracks what its device is really doing: the watched advance is
 * kept for any started song (not only under autoplay) and cleared when the song
 * ends, so "now playing" never outlives the music.
 */
export class AddVoteEventNowPlayingStatus1788866192492 implements MigrationInterface {
  name = "AddVoteEventNowPlayingStatus1788866192492";

  async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `ALTER TABLE "vote_events" ADD "now_playing_status" varchar(16)`,
    );
    await queryRunner.query(
      `ALTER TABLE "vote_events" ADD CONSTRAINT "CHK_vote_events_now_playing_status" CHECK ("now_playing_status" IS NULL OR "now_playing_status" IN ('playing','paused'))`,
    );
    await queryRunner.query(
      `UPDATE "vote_events" SET "now_playing_status" = 'playing' WHERE "autoplay_advance_id" IS NOT NULL`,
    );
    await queryRunner.query(`DROP INDEX "IDX_vote_events_autoplay_due"`);
    await queryRunner.query(
      `CREATE INDEX "IDX_vote_events_autoplay_due" ON "vote_events" ("autoplay_check_at") WHERE "autoplay_enabled" OR "autoplay_advance_id" IS NOT NULL`,
    );
  }

  async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`DROP INDEX "IDX_vote_events_autoplay_due"`);
    await queryRunner.query(
      `CREATE INDEX "IDX_vote_events_autoplay_due" ON "vote_events" ("autoplay_check_at") WHERE "autoplay_enabled"`,
    );
    await queryRunner.query(
      `ALTER TABLE "vote_events" DROP CONSTRAINT "CHK_vote_events_now_playing_status"`,
    );
    await queryRunner.query(
      `ALTER TABLE "vote_events" DROP COLUMN "now_playing_status"`,
    );
  }
}
