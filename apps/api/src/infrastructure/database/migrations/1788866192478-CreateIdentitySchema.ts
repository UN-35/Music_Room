import type { MigrationInterface, QueryRunner } from "typeorm";

export class CreateIdentitySchema1788866192478 implements MigrationInterface {
  name = "CreateIdentitySchema1788866192478";

  async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`
      CREATE TABLE "users" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "email" varchar(320) NOT NULL,
        "email_normalized" varchar(320) NOT NULL,
        "status" varchar(32) NOT NULL DEFAULT 'active',
        "email_verified_at" timestamptz,
        "created_at" timestamptz NOT NULL DEFAULT now(),
        "updated_at" timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT "CHK_users_status" CHECK ("status" IN ('active', 'disabled')),
        CONSTRAINT "UQ_users_email_normalized" UNIQUE ("email_normalized")
      )
    `);
    await queryRunner.query(`
      CREATE TABLE "password_credentials" (
        "user_id" uuid PRIMARY KEY REFERENCES "users"("id") ON DELETE CASCADE,
        "password_hash" text NOT NULL,
        "password_changed_at" timestamptz NOT NULL,
        "created_at" timestamptz NOT NULL DEFAULT now()
      )
    `);
    await queryRunner.query(`
      CREATE TABLE "external_identities" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "provider" varchar(32) NOT NULL,
        "subject" varchar(255) NOT NULL,
        "provider_email" varchar(320),
        "provider_email_verified" boolean NOT NULL DEFAULT false,
        "created_at" timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT "CHK_external_identities_provider" CHECK ("provider" IN ('google')),
        CONSTRAINT "UQ_external_identities_provider_subject" UNIQUE ("provider", "subject"),
        CONSTRAINT "UQ_external_identities_user_provider" UNIQUE ("user_id", "provider")
      )
    `);
    await queryRunner.query(`
      CREATE TABLE "auth_sessions" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "installation_id" varchar(128) NOT NULL,
        "platform" varchar(32) NOT NULL,
        "device" varchar(160) NOT NULL,
        "app_version" varchar(64) NOT NULL,
        "ip_hash" char(64) NOT NULL,
        "authenticated_at" timestamptz NOT NULL,
        "last_used_at" timestamptz NOT NULL,
        "expires_at" timestamptz NOT NULL,
        "revoked_at" timestamptz,
        "revoked_reason" varchar(64),
        "created_at" timestamptz NOT NULL DEFAULT now()
      )
    `);
    await queryRunner.query(`
      CREATE INDEX "IDX_auth_sessions_user_active"
      ON "auth_sessions" ("user_id", "created_at" DESC)
      WHERE "revoked_at" IS NULL
    `);
    await queryRunner.query(`
      CREATE TABLE "refresh_tokens" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "session_id" uuid NOT NULL REFERENCES "auth_sessions"("id") ON DELETE CASCADE,
        "token_hash" char(64) NOT NULL,
        "status" varchar(32) NOT NULL DEFAULT 'active',
        "expires_at" timestamptz NOT NULL,
        "rotated_at" timestamptz,
        "created_at" timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT "CHK_refresh_tokens_status" CHECK ("status" IN ('active', 'rotated', 'revoked')),
        CONSTRAINT "UQ_refresh_tokens_hash" UNIQUE ("token_hash")
      )
    `);
    await queryRunner.query(`
      CREATE UNIQUE INDEX "UQ_refresh_tokens_one_active_per_session"
      ON "refresh_tokens" ("session_id") WHERE "status" = 'active'
    `);
    await queryRunner.query(`
      CREATE TABLE "email_verification_tokens" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "token_hash" char(64) NOT NULL UNIQUE,
        "expires_at" timestamptz NOT NULL,
        "used_at" timestamptz,
        "created_at" timestamptz NOT NULL DEFAULT now()
      )
    `);
    await queryRunner.query(`
      CREATE INDEX "IDX_email_verification_tokens_user"
      ON "email_verification_tokens" ("user_id", "created_at" DESC)
    `);
    await queryRunner.query(`
      CREATE TABLE "password_reset_tokens" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
        "token_hash" char(64) NOT NULL UNIQUE,
        "expires_at" timestamptz NOT NULL,
        "used_at" timestamptz,
        "created_at" timestamptz NOT NULL DEFAULT now()
      )
    `);
    await queryRunner.query(`
      CREATE INDEX "IDX_password_reset_tokens_user"
      ON "password_reset_tokens" ("user_id", "created_at" DESC)
    `);
    await queryRunner.query(`
      CREATE TABLE "audit_logs" (
        "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        "actor_user_id" uuid REFERENCES "users"("id") ON DELETE SET NULL,
        "installation_id" varchar(128) NOT NULL,
        "platform" varchar(32) NOT NULL,
        "device" varchar(160) NOT NULL,
        "app_version" varchar(64) NOT NULL,
        "request_id" varchar(128) NOT NULL,
        "ip_hash" char(64) NOT NULL,
        "action" varchar(96) NOT NULL,
        "outcome" varchar(32) NOT NULL,
        "metadata" jsonb NOT NULL DEFAULT '{}'::jsonb,
        "created_at" timestamptz NOT NULL DEFAULT now()
      )
    `);
    await queryRunner.query(`
      CREATE INDEX "IDX_audit_logs_actor_created"
      ON "audit_logs" ("actor_user_id", "created_at" DESC)
    `);
    await queryRunner.query(`
      CREATE INDEX "IDX_audit_logs_action_created"
      ON "audit_logs" ("action", "created_at" DESC)
    `);
  }

  async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`DROP TABLE "audit_logs"`);
    await queryRunner.query(`DROP TABLE "password_reset_tokens"`);
    await queryRunner.query(`DROP TABLE "email_verification_tokens"`);
    await queryRunner.query(`DROP TABLE "refresh_tokens"`);
    await queryRunner.query(`DROP TABLE "auth_sessions"`);
    await queryRunner.query(`DROP TABLE "external_identities"`);
    await queryRunner.query(`DROP TABLE "password_credentials"`);
    await queryRunner.query(`DROP TABLE "users"`);
  }
}
