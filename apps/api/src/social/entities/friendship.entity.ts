import { Column, Entity, PrimaryGeneratedColumn } from "typeorm";

@Entity({ name: "friendships" })
export class FriendshipEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "user_a_id", type: "uuid" }) userAId!: string;
  @Column({ name: "user_b_id", type: "uuid" }) userBId!: string;
  @Column({ name: "requester_id", type: "uuid" }) requesterId!: string;
  @Column({ type: "varchar", length: 16 }) status!: "pending" | "accepted";
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
  @Column({ name: "updated_at", type: "timestamptz", default: () => "now()" })
  updatedAt!: Date;
}
