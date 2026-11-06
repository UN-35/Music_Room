import type { MigrationInterface, QueryRunner } from "typeorm";

export class ExpandSpotifyControlCommands1788866192490 implements MigrationInterface {
  name = "ExpandSpotifyControlCommands1788866192490";

  async up(queryRunner: QueryRunner): Promise<void> {
    const permissions = JSON.stringify([
      "play", "pause", "resume", "stop", "next", "previous",
      "shuffle", "repeat", "volume", "seek", "queue",
    ]);
    await queryRunner.query(`ALTER TABLE "device_control_grants" DROP CONSTRAINT "CHK_control_grants_permissions"`);
    await queryRunner.query(`ALTER TABLE "device_control_grants" ADD CONSTRAINT "CHK_control_grants_permissions" CHECK (jsonb_typeof("permissions") = 'array' AND jsonb_array_length("permissions") > 0 AND "permissions" <@ '${permissions}'::jsonb)`);
    await queryRunner.query(`ALTER TABLE "control_commands" DROP CONSTRAINT "CHK_control_commands_type"`);
    await queryRunner.query(`ALTER TABLE "control_commands" ADD CONSTRAINT "CHK_control_commands_type" CHECK ("command_type" IN ('play','pause','resume','stop','next','previous','shuffle','repeat','volume','seek','queue'))`);
  }

  async down(queryRunner: QueryRunner): Promise<void> {
    const [{ count }] = await queryRunner.query(`SELECT count(*)::int AS count FROM "control_commands" WHERE "command_type" IN ('previous','shuffle','repeat','volume','seek','queue')`);
    if (count > 0) throw new Error("Cannot revert Spotify commands after commands have been recorded.");
    const [{ grants }] = await queryRunner.query(`SELECT count(*)::int AS grants FROM "device_control_grants" WHERE "permissions" ?| ARRAY['previous','shuffle','repeat','volume','seek','queue']`);
    if (grants > 0) throw new Error("Remove expanded control grants before reverting this migration.");
    await queryRunner.query(`ALTER TABLE "device_control_grants" DROP CONSTRAINT "CHK_control_grants_permissions"`);
    await queryRunner.query(`ALTER TABLE "device_control_grants" ADD CONSTRAINT "CHK_control_grants_permissions" CHECK (jsonb_typeof("permissions") = 'array' AND jsonb_array_length("permissions") > 0 AND "permissions" <@ '["play","pause","resume","stop","next"]'::jsonb)`);
    await queryRunner.query(`ALTER TABLE "control_commands" DROP CONSTRAINT "CHK_control_commands_type"`);
    await queryRunner.query(`ALTER TABLE "control_commands" ADD CONSTRAINT "CHK_control_commands_type" CHECK ("command_type" IN ('play','pause','resume','stop','next'))`);
  }
}
