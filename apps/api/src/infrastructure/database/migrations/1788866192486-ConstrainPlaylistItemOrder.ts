import type { MigrationInterface, QueryRunner } from "typeorm";

export class ConstrainPlaylistItemOrder1788866192486 implements MigrationInterface {
  name = "ConstrainPlaylistItemOrder1788866192486";

  async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`
      ALTER TABLE "playlist_items"
      ADD CONSTRAINT "UQ_playlist_items_order"
      UNIQUE ("playlist_id", "position")
      DEFERRABLE INITIALLY DEFERRED
    `);
    await queryRunner.query(`
      ALTER TABLE "playlists"
      ADD CONSTRAINT "CHK_playlists_title_nonempty"
      CHECK (length(btrim("title")) > 0)
    `);
  }

  async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `ALTER TABLE "playlists" DROP CONSTRAINT "CHK_playlists_title_nonempty"`,
    );
    await queryRunner.query(
      `ALTER TABLE "playlist_items" DROP CONSTRAINT "UQ_playlist_items_order"`,
    );
  }
}
