import { Column, Entity, PrimaryGeneratedColumn } from "typeorm";

@Entity({ name: "music_preferences" })
export class PreferenceEntity {
  @PrimaryGeneratedColumn("uuid") id!: string;
  @Column({ name: "user_id", type: "uuid" }) userId!: string;
  @Column({ type: "varchar", length: 16 }) kind!: "genre" | "artist" | "track";
  @Column({ type: "varchar", length: 160 }) value!: string;
  @Column({ name: "normalized_value", type: "varchar", length: 160 })
  normalizedValue!: string;
  @Column({ name: "created_at", type: "timestamptz", default: () => "now()" })
  createdAt!: Date;
}
