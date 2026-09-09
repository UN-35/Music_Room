import type { MigrationInterface, QueryRunner } from "typeorm";

export class CreateRegistrationAttempts1788866192479 implements MigrationInterface {
  name = "CreateRegistrationAttempts1788866192479";

  async up(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`
      CREATE TABLE "registration_attempts" (
        "id" uuid PRIMARY KEY,
        "email" varchar(320) NOT NULL,
        "email_normalized" varchar(320) NOT NULL,
        "password_hash" text NOT NULL,
        "proof_hash" char(64) NOT NULL,
        "verification_token_id" uuid NOT NULL,
        "verification_token_hash" char(64) NOT NULL,
        "expires_at" timestamptz NOT NULL,
        "consumed_at" timestamptz,
        "created_at" timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT "UQ_registration_attempts_proof_hash" UNIQUE ("proof_hash"),
        CONSTRAINT "UQ_registration_attempts_token_hash" UNIQUE ("verification_token_hash"),
        CONSTRAINT "UQ_registration_attempts_token_id" UNIQUE ("verification_token_id")
      )
    `);
    await queryRunner.query(`
      CREATE INDEX "IDX_registration_attempts_email"
      ON "registration_attempts" ("email_normalized", "created_at" DESC)
    `);
    // Old unverified users have an ambiguous pending credential. Requiring a
    // fresh attempt is the only safe migration for that pre-attempt state.
    await queryRunner.query(
      `DELETE FROM "users" WHERE "email_verified_at" IS NULL`,
    );
    await queryRunner.query(`DROP TABLE "email_verification_tokens"`);
  }

  async down(queryRunner: QueryRunner): Promise<void> {
    await queryRunner.query(`CREATE TABLE "email_verification_tokens" (
      "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      "user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
      "token_hash" char(64) NOT NULL UNIQUE,
      "expires_at" timestamptz NOT NULL,
      "used_at" timestamptz,
      "created_at" timestamptz NOT NULL DEFAULT now()
    )`);
    await queryRunner.query(`DROP INDEX "IDX_registration_attempts_email"`);
    await queryRunner.query(`DROP TABLE "registration_attempts"`);
  }
}
