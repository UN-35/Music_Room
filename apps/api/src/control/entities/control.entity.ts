import {
  Column,
  Entity,
  Index,
  PrimaryColumn,
  PrimaryGeneratedColumn,
  Unique,
} from "typeorm";

import type {
  ControlCommandStatus,
  ControlCommandType,
  ControlPermission,
  ControlRequestContext,
} from "../control.types";

@Entity({ name: "device_control_grants" })
@Index("IDX_control_grants_owner", ["ownerUserId", "createdAt"])
@Index("IDX_control_grants_grantee", ["granteeUserId", "createdAt"])
export class DeviceControlGrantEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "owner_user_id", type: "uuid" }) ownerUserId!: string;
  @Column({ name: "grantee_user_id", type: "uuid" }) granteeUserId!: string;
  @Column({ name: "provider_connection_id", type: "uuid" })
  providerConnectionId!: string;
  @Column({ name: "device_id", type: "uuid" }) deviceId!: string;
  @Column({ name: "provider_device_id", type: "varchar", length: 240 })
  providerDeviceId!: string;
  @Column({ type: "jsonb" }) permissions!: ControlPermission[];
  @Column({ name: "expires_at", type: "timestamptz", nullable: true })
  expiresAt!: Date | null;
  @Column({ name: "revoked_at", type: "timestamptz", nullable: true })
  revokedAt!: Date | null;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
  @Column({ name: "updated_at", type: "timestamptz", default: () => "now()" })
  updatedAt!: Date;
}

@Entity({ name: "control_device_queues" })
export class ControlDeviceQueueEntity {
  @PrimaryColumn({ name: "device_id", type: "uuid" }) deviceId!: string;
  @Column({ name: "next_sequence", type: "integer", default: 1 })
  nextSequence!: number;
  @Column({ name: "lease_command_id", type: "uuid", nullable: true })
  leaseCommandId!: string | null;
  @Column({ name: "lease_owner", type: "uuid", nullable: true })
  leaseOwner!: string | null;
  @Column({ name: "lease_expires_at", type: "timestamptz", nullable: true })
  leaseExpiresAt!: Date | null;
  @Column({ name: "updated_at", type: "timestamptz", default: () => "now()" })
  updatedAt!: Date;
}

@Entity({ name: "control_commands" })
@Unique("UQ_control_commands_device_sequence", ["deviceId", "sequence"])
@Unique("UQ_control_commands_actor_mutation", [
  "actorUserId",
  "clientMutationId",
])
@Index("IDX_control_commands_device_status_sequence", [
  "deviceId",
  "status",
  "sequence",
])
export class ControlCommandEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "owner_user_id", type: "uuid" }) ownerUserId!: string;
  @Column({ name: "actor_user_id", type: "uuid" }) actorUserId!: string;
  @Column({ name: "grant_id", type: "uuid", nullable: true })
  grantId!: string | null;
  @Column({ name: "provider_connection_id", type: "uuid" })
  providerConnectionId!: string;
  @Column({ name: "device_id", type: "uuid" }) deviceId!: string;
  @Column({ name: "provider_device_id", type: "varchar", length: 240 })
  providerDeviceId!: string;
  @Column({ name: "command_type", type: "varchar", length: 24 })
  commandType!: ControlCommandType;
  @Column({ type: "jsonb", default: () => "'{}'::jsonb" })
  payload!: Record<string, unknown>;
  @Column({ type: "integer" }) sequence!: number;
  @Column({ name: "client_mutation_id", type: "uuid" })
  clientMutationId!: string;
  @Column({ type: "varchar", length: 16, default: "pending" })
  status!: ControlCommandStatus;
  @Column({ name: "execution_attempts", type: "integer", default: 0 })
  executionAttempts!: number;
  @Column({
    name: "provider_error_code",
    type: "varchar",
    length: 64,
    nullable: true,
  })
  providerErrorCode!: string | null;
  @Column({ name: "provider_result", type: "jsonb", nullable: true })
  providerResult!: Record<string, unknown> | null;
  @Column({ name: "request_context", type: "jsonb" })
  requestContext!: ControlRequestContext;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
  @Column({ name: "started_at", type: "timestamptz", nullable: true })
  startedAt!: Date | null;
  @Column({ name: "completed_at", type: "timestamptz", nullable: true })
  completedAt!: Date | null;
}
