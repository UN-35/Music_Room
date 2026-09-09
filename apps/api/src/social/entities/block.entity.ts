import { Column, Entity, PrimaryGeneratedColumn } from "typeorm";

@Entity({ name: "user_blocks" })
export class BlockEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "blocker_id", type: "uuid" }) blockerId!: string;
  @Column({ name: "blocked_id", type: "uuid" }) blockedId!: string;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
}
