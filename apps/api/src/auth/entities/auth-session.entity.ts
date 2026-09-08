import {
  Column,
  CreateDateColumn,
  Entity,
  PrimaryGeneratedColumn,
} from "typeorm";

@Entity({ name: "auth_sessions" })
export class AuthSessionEntity {
  @PrimaryGeneratedColumn("uuid")
  id!: string;

  @Column({ name: "user_id", type: "uuid" })
  userId!: string;

  @Column({ name: "installation_id", type: "varchar", length: 128 })
  installationId!: string;

  @Column({ type: "varchar", length: 32 })
  platform!: string;

  @Column({ type: "varchar", length: 160 })
  device!: string;

  @Column({ name: "app_version", type: "varchar", length: 64 })
  appVersion!: string;

  @Column({ name: "ip_hash", type: "char", length: 64 })
  ipHash!: string;

  @Column({ name: "authenticated_at", type: "timestamptz" })
  authenticatedAt!: Date;

  @Column({ name: "last_used_at", type: "timestamptz" })
  lastUsedAt!: Date;

  @Column({ name: "expires_at", type: "timestamptz" })
  expiresAt!: Date;

  @Column({ name: "revoked_at", type: "timestamptz", nullable: true })
  revokedAt!: Date | null;

  @Column({
    name: "revoked_reason",
    type: "varchar",
    length: 64,
    nullable: true,
  })
  revokedReason!: string | null;

  @CreateDateColumn({ name: "created_at", type: "timestamptz" })
  createdAt!: Date;
}
