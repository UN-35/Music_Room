import {
  Column,
  CreateDateColumn,
  Entity,
  PrimaryGeneratedColumn,
} from "typeorm";

import { ExternalIdentityProvider } from "../auth.constants";

@Entity({ name: "external_identities" })
export class ExternalIdentityEntity {
  @PrimaryGeneratedColumn("uuid")
  id!: string;

  @Column({ name: "user_id", type: "uuid" })
  userId!: string;

  @Column({ type: "varchar", length: 32 })
  provider!: ExternalIdentityProvider;

  @Column({ type: "varchar", length: 255 })
  subject!: string;

  @Column({
    name: "provider_email",
    type: "varchar",
    length: 320,
    nullable: true,
  })
  providerEmail!: string | null;

  @Column({ name: "provider_email_verified", type: "boolean", default: false })
  providerEmailVerified!: boolean;

  @CreateDateColumn({ name: "created_at", type: "timestamptz" })
  createdAt!: Date;
}
