import type { MigrationInterface, QueryRunner } from "typeorm";

export class HardenAuditImmutability1788866192489 implements MigrationInterface {
  name = "HardenAuditImmutability1788866192489";

  async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`
      CREATE OR REPLACE FUNCTION guard_audit_log_mutation()
      RETURNS trigger AS $$
      BEGIN
        IF TG_OP = 'UPDATE' THEN
          RAISE EXCEPTION 'audit records are immutable' USING ERRCODE = '55000';
        END IF;
        IF current_setting('music_room.audit_retention', true) IS DISTINCT FROM 'enabled' THEN
          RAISE EXCEPTION 'audit records may only be deleted by retention' USING ERRCODE = '55000';
        END IF;
        RETURN OLD;
      END;
      $$ LANGUAGE plpgsql
    `);
    await queryRunner.query(`
      CREATE TRIGGER "TR_audit_logs_immutable"
      BEFORE UPDATE OR DELETE ON "audit_logs"
      FOR EACH ROW EXECUTE FUNCTION guard_audit_log_mutation()
    `);
  }

  async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `DROP TRIGGER "TR_audit_logs_immutable" ON "audit_logs"`,
    );
    await queryRunner.query(`DROP FUNCTION guard_audit_log_mutation()`);
  }
}
