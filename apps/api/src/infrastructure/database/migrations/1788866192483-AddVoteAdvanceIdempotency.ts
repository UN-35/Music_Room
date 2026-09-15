import { MigrationInterface, QueryRunner } from "typeorm";
export class AddVoteAdvanceIdempotency1788866192483 implements MigrationInterface {
  name = "AddVoteAdvanceIdempotency1788866192483";
  async up(q: QueryRunner): Promise<void> {
    await q.query(
      "ALTER TABLE vote_advances ADD COLUMN client_mutation_id uuid NOT NULL DEFAULT gen_random_uuid()",
    );
    await q.query(
      "CREATE UNIQUE INDEX UQ_vote_advances_event_mutation ON vote_advances(event_id, client_mutation_id)",
    );
  }
  async down(q: QueryRunner): Promise<void> {
    await q.query("DROP INDEX UQ_vote_advances_event_mutation");
    await q.query("ALTER TABLE vote_advances DROP COLUMN client_mutation_id");
  }
}
