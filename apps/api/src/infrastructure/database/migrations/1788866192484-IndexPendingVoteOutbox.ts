import { MigrationInterface, QueryRunner } from "typeorm";

export class IndexPendingVoteOutbox1788866192484 implements MigrationInterface {
  name = "IndexPendingVoteOutbox1788866192484";

  async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `CREATE INDEX "IDX_outbox_pending_created_at" ON "outbox_events" ("created_at") WHERE "published_at" IS NULL`,
    );
  }

  async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `DROP INDEX "public"."IDX_outbox_pending_created_at"`,
    );
  }
}
