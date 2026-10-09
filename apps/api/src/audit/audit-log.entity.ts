import {
  Column,
  CreateDateColumn,
  Entity,
  PrimaryGeneratedColumn,
} from "typeorm";
import type { AuditMetadata } from "./audit-metadata";

@Entity({ name: "audit_logs" })
export class AuditLogEntity {
  @PrimaryGeneratedColumn("uuid")
  id!: string;

  @Column({ name: "actor_user_id", type: "uuid", nullable: true })
  actorUserId!: string | null;

  @Column({ name: "installation_id", type: "varchar", length: 128 })
  installationId!: string;

  @Column({ type: "varchar", length: 32 })
  platform!: string;

  @Column({ type: "varchar", length: 160 })
  device!: string;

  @Column({ name: "app_version", type: "varchar", length: 64 })
  appVersion!: string;

  @Column({ name: "request_id", type: "varchar", length: 128 })
  requestId!: string;

  @Column({ name: "ip_hash", type: "char", length: 64 })
  ipHash!: string;

  @Column({ type: "varchar", length: 96 })
  action!: string;

  @Column({ type: "varchar", length: 32 })
  outcome!: string;

  @Column({ type: "jsonb", default: () => "'{}'::jsonb" })
  metadata!: AuditMetadata;

  @CreateDateColumn({ name: "created_at", type: "timestamptz" })
  createdAt!: Date;
}
