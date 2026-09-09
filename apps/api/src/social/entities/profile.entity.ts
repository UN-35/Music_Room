import { Column, Entity, PrimaryColumn, UpdateDateColumn } from "typeorm";

@Entity({ name: "profiles" })
export class ProfileEntity {
  @PrimaryColumn({ name: "user_id", type: "uuid" }) userId!: string;
  @Column({
    name: "public_display_name",
    type: "varchar",
    length: 80,
    default: "",
  })
  publicDisplayName!: string;
  @Column({ name: "public_bio", type: "varchar", length: 500, default: "" })
  publicBio!: string;
  @Column({ name: "friends_note", type: "varchar", length: 500, default: "" })
  friendsNote!: string;
  @Column({ name: "private_note", type: "varchar", length: 500, default: "" })
  privateNote!: string;
  @UpdateDateColumn({ name: "updated_at", type: "timestamptz" })
  updatedAt!: Date;
}
