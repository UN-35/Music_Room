import type { MigrationInterface, QueryRunner } from "typeorm";

export class CreateControlDelegationSchema1788866192488 implements MigrationInterface {
  name = "CreateControlDelegationSchema1788866192488";

  async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(
      `ALTER TABLE "provider_connections" ADD CONSTRAINT "UQ_provider_connections_control_owner" UNIQUE ("id", "user_id")`,
    );
    await queryRunner.query(
      `ALTER TABLE "playback_devices" ADD CONSTRAINT "UQ_playback_devices_control_reference" UNIQUE ("id", "connection_id", "provider_device_id")`,
    );
    await queryRunner.query(`
      CREATE TABLE "device_control_grants" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "owner_user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "grantee_user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "provider_connection_id" uuid NOT NULL REFERENCES "provider_connections"("id") ON DELETE CASCADE,
        "device_id" uuid NOT NULL REFERENCES "playback_devices"("id") ON DELETE CASCADE,
        "provider_device_id" varchar(240) NOT NULL,
        "permissions" jsonb NOT NULL,
        "expires_at" timestamptz,
        "revoked_at" timestamptz,
        "created_at" timestamptz NOT NULL DEFAULT now(),
        "updated_at" timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT "CHK_control_grants_not_self" CHECK ("owner_user_id" <> "grantee_user_id"),
        CONSTRAINT "FK_control_grants_connection_owner" FOREIGN KEY ("provider_connection_id", "owner_user_id") REFERENCES "provider_connections"("id", "user_id") ON DELETE CASCADE,
        CONSTRAINT "FK_control_grants_device_reference" FOREIGN KEY ("device_id", "provider_connection_id", "provider_device_id") REFERENCES "playback_devices"("id", "connection_id", "provider_device_id") ON DELETE CASCADE,
        CONSTRAINT "CHK_control_grants_permissions" CHECK (
          jsonb_typeof("permissions") = 'array'
          AND jsonb_array_length("permissions") > 0
          AND "permissions" <@ '["play","pause","resume","stop","next"]'::jsonb
        )
      )
    `);
    await queryRunner.query(
      `CREATE INDEX "IDX_control_grants_owner" ON "device_control_grants" ("owner_user_id", "created_at")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_control_grants_grantee" ON "device_control_grants" ("grantee_user_id", "created_at")`,
    );
    await queryRunner.query(
      `CREATE UNIQUE INDEX "UQ_control_grants_active_device_friend" ON "device_control_grants" ("owner_user_id", "grantee_user_id", "device_id") WHERE "revoked_at" IS NULL`,
    );

    await queryRunner.query(`
      CREATE TABLE "control_device_queues" (
        "device_id" uuid PRIMARY KEY REFERENCES "playback_devices"("id") ON DELETE CASCADE,
        "next_sequence" integer NOT NULL DEFAULT 1 CHECK ("next_sequence" > 0),
        "lease_command_id" uuid,
        "lease_owner" uuid,
        "lease_expires_at" timestamptz,
        "updated_at" timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT "CHK_control_queue_lease" CHECK (
          ("lease_command_id" IS NULL AND "lease_owner" IS NULL AND "lease_expires_at" IS NULL)
          OR ("lease_command_id" IS NOT NULL AND "lease_owner" IS NOT NULL AND "lease_expires_at" IS NOT NULL)
        )
      )
    `);

    await queryRunner.query(`
      CREATE TABLE "control_commands" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "owner_user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "actor_user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "grant_id" uuid REFERENCES "device_control_grants"("id") ON DELETE SET NULL,
        "provider_connection_id" uuid NOT NULL REFERENCES "provider_connections"("id") ON DELETE CASCADE,
        "device_id" uuid NOT NULL REFERENCES "playback_devices"("id") ON DELETE CASCADE,
        "provider_device_id" varchar(240) NOT NULL,
        "command_type" varchar(24) NOT NULL,
        "payload" jsonb NOT NULL DEFAULT '{}',
        "sequence" integer NOT NULL CHECK ("sequence" > 0),
        "client_mutation_id" uuid NOT NULL,
        "status" varchar(16) NOT NULL DEFAULT 'pending',
        "execution_attempts" integer NOT NULL DEFAULT 0 CHECK ("execution_attempts" >= 0),
        "provider_error_code" varchar(64),
        "provider_result" jsonb,
        "request_context" jsonb NOT NULL,
        "created_at" timestamptz NOT NULL DEFAULT now(),
        "started_at" timestamptz,
        "completed_at" timestamptz,
        CONSTRAINT "CHK_control_commands_type" CHECK ("command_type" IN ('play','pause','resume','stop','next')),
        CONSTRAINT "CHK_control_commands_status" CHECK ("status" IN ('pending','processing','succeeded','failed')),
        CONSTRAINT "FK_control_commands_connection_owner" FOREIGN KEY ("provider_connection_id", "owner_user_id") REFERENCES "provider_connections"("id", "user_id") ON DELETE CASCADE,
        CONSTRAINT "FK_control_commands_device_reference" FOREIGN KEY ("device_id", "provider_connection_id", "provider_device_id") REFERENCES "playback_devices"("id", "connection_id", "provider_device_id") ON DELETE CASCADE,
        CONSTRAINT "UQ_control_commands_device_sequence" UNIQUE ("device_id", "sequence"),
        CONSTRAINT "UQ_control_commands_actor_mutation" UNIQUE ("actor_user_id", "client_mutation_id")
      )
    `);
    await queryRunner.query(
      `CREATE INDEX "IDX_control_commands_device_status_sequence" ON "control_commands" ("device_id", "status", "sequence")`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_control_commands_owner_created" ON "control_commands" ("owner_user_id", "created_at" DESC)`,
    );
    await queryRunner.query(
      `CREATE INDEX "IDX_control_commands_actor_created" ON "control_commands" ("actor_user_id", "created_at" DESC)`,
    );
  }

  async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`DROP TABLE "control_commands"`);
    await queryRunner.query(`DROP TABLE "control_device_queues"`);
    await queryRunner.query(`DROP TABLE "device_control_grants"`);
    await queryRunner.query(
      `ALTER TABLE "playback_devices" DROP CONSTRAINT "UQ_playback_devices_control_reference"`,
    );
    await queryRunner.query(
      `ALTER TABLE "provider_connections" DROP CONSTRAINT "UQ_provider_connections_control_owner"`,
    );
  }
}
