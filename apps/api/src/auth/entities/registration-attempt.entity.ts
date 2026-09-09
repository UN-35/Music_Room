import {
  Column,
  CreateDateColumn,
  Entity,
  PrimaryGeneratedColumn,
} from "typeorm";

@Entity({ name: "registration_attempts" })
export class RegistrationAttemptEntity {
  @PrimaryGeneratedColumn("uuid")
  id!: string;

  @Column({ name: "email", type: "varchar", length: 320 })
  email!: string;

  @Column({ name: "email_normalized", type: "varchar", length: 320 })
  emailNormalized!: string;

  @Column({ name: "password_hash", type: "text" })
  passwordHash!: string;

  @Column({ name: "proof_hash", type: "char", length: 64 })
  proofHash!: string;

  @Column({ name: "verification_token_id", type: "uuid" })
  verificationTokenId!: string;

  @Column({ name: "verification_token_hash", type: "char", length: 64 })
  verificationTokenHash!: string;

  @Column({ name: "expires_at", type: "timestamptz" })
  expiresAt!: Date;

  @Column({ name: "consumed_at", type: "timestamptz", nullable: true })
  consumedAt!: Date | null;

  @CreateDateColumn({ name: "created_at", type: "timestamptz" })
  createdAt!: Date;
}
