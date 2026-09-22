import { MigrationInterface, QueryRunner } from "typeorm";

export class CreatePlaylistSchema1788866192485 implements MigrationInterface {
  name = "CreatePlaylistSchema1788866192485";
  async up(q: QueryRunner): Promise<void> {
    await q.query(
      `CREATE TABLE playlists (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), owner_user_id uuid NOT NULL REFERENCES users(id), title varchar(160) NOT NULL, description varchar(1000), visibility varchar(16) NOT NULL DEFAULT 'public' CHECK (visibility IN ('public','private')), edit_policy varchar(16) NOT NULL DEFAULT 'everyone' CHECK (edit_policy IN ('everyone','invited_only')), current_revision integer NOT NULL DEFAULT 0 CHECK (current_revision >= 0), created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()); CREATE INDEX IDX_playlists_visibility ON playlists(visibility); CREATE TABLE playlist_invitations (playlist_id uuid NOT NULL REFERENCES playlists(id) ON DELETE CASCADE, invited_user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE, invited_by_user_id uuid NOT NULL REFERENCES users(id), created_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(playlist_id, invited_user_id)); CREATE TABLE playlist_items (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), playlist_id uuid NOT NULL REFERENCES playlists(id) ON DELETE CASCADE, canonical_track_id uuid NOT NULL REFERENCES canonical_tracks(id), position integer NOT NULL CHECK(position >= 0), added_by_user_id uuid NOT NULL REFERENCES users(id), created_at timestamptz NOT NULL DEFAULT now()); CREATE INDEX IDX_playlist_items_order ON playlist_items(playlist_id, position); CREATE TABLE playlist_mutations (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), playlist_id uuid NOT NULL REFERENCES playlists(id) ON DELETE CASCADE, revision integer NOT NULL, client_mutation_id uuid NOT NULL, actor_user_id uuid NOT NULL REFERENCES users(id), mutation_type varchar(32) NOT NULL, metadata jsonb NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(playlist_id, revision), UNIQUE(playlist_id, client_mutation_id));`,
    );
  }
  async down(q: QueryRunner): Promise<void> {
    await q.query(
      "DROP TABLE playlist_mutations; DROP TABLE playlist_items; DROP TABLE playlist_invitations; DROP TABLE playlists;",
    );
  }
}
