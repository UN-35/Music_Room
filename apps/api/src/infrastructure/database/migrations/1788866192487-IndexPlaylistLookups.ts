import type { MigrationInterface, QueryRunner } from "typeorm";

export class IndexPlaylistLookups1788866192487 implements MigrationInterface {
  name = "IndexPlaylistLookups1788866192487";

  async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `CREATE INDEX "IDX_playlists_owner_updated" ON "playlists" ("owner_user_id", "updated_at")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_playlist_invitations_user" ON "playlist_invitations" ("invited_user_id", "playlist_id")`,
    );
  }

  async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`DROP INDEX "IDX_playlist_invitations_user"`);
    await queryRunner.query(`DROP INDEX "IDX_playlists_owner_updated"`);
  }
}
