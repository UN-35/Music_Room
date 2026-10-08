import { randomUUID } from "node:crypto";

import { HttpException, NotFoundException } from "@nestjs/common";
import type { INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import { DataSource } from "typeorm";

import { AppModule } from "../../src/app.module";
import { AccountStatus } from "../../src/auth/auth.constants";
import { UserEntity } from "../../src/auth/entities/user.entity";
import { CanonicalTrackEntity } from "../../src/providers/entities/catalog.entity";
import { BlockEntity } from "../../src/social/entities/block.entity";
import { PreferenceEntity } from "../../src/social/entities/preference.entity";
import {
  AddPlaylistItemDto,
  CreatePlaylistDto,
  MovePlaylistItemDto,
  PlaylistMutationDto,
  RemovePlaylistItemDto,
  UpdatePlaylistDto,
} from "../../src/playlists/playlists.dto";
import { PlaylistsService } from "../../src/playlists/playlists.service";

describe("playlists with PostgreSQL", () => {
  let app: INestApplication;
  let dataSource: DataSource;
  let service: PlaylistsService;
  let createdTrackIds: string[] = [];

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({
      imports: [AppModule],
    }).compile();
    app = moduleRef.createNestApplication();
    await app.listen(0, "127.0.0.1");
    dataSource = app.get(DataSource);
    service = app.get(PlaylistsService);
    await dataSource.query(
      "TRUNCATE TABLE users, audit_logs RESTART IDENTITY CASCADE",
    );
    await dataSource.query(
      "DELETE FROM canonical_tracks WHERE title = ANY($1::varchar[])",
      [
        [
          "Hidden track",
          "Invite track",
          "Open track",
          "Repeat track",
          "Idempotent item",
          "Concurrent item",
          "Signal Bloom",
          "Quiet Circuit",
        ],
      ],
    );
  });

  afterAll(async () => app.close());

  beforeEach(async () => {
    createdTrackIds = [];
    await dataSource.query(
      "TRUNCATE TABLE users, audit_logs RESTART IDENTITY CASCADE",
    );
  });

  afterEach(async () => {
    await dataSource.query(
      "TRUNCATE TABLE users, audit_logs RESTART IDENTITY CASCADE",
    );
    if (createdTrackIds.length) {
      await dataSource.query(
        "DELETE FROM canonical_tracks WHERE id = ANY($1::uuid[])",
        [createdTrackIds],
      );
    }
  });

  async function user(): Promise<string> {
    const id = randomUUID();
    await dataSource.getRepository(UserEntity).insert({
      id,
      email: `${id}@example.com`,
      emailNormalized: `${id}@example.com`,
      status: AccountStatus.Active,
      emailVerifiedAt: new Date(),
    });
    return id;
  }

  async function track(title: string): Promise<string> {
    const id = randomUUID();
    createdTrackIds.push(id);
    await dataSource.getRepository(CanonicalTrackEntity).insert({
      id,
      title,
      normalizedTitle: title.toLowerCase(),
      identityKey: randomUUID(),
      durationMs: 180_000,
      explicit: false,
    });
    return id;
  }

  async function playlist(
    ownerId: string,
    editPolicy: "everyone" | "invited_only" = "everyone",
    visibility: "public" | "private" = "public",
  ): Promise<{ id: string; currentRevision: number }> {
    return (await service.create(
      ownerId,
      Object.assign(new CreatePlaylistDto(), {
        title: "Shared set",
        visibility,
        editPolicy,
      }),
    )) as { id: string; currentRevision: number };
  }

  function mutation(
    baseRevision: number,
    extra: Record<string, unknown> = {},
  ): PlaylistMutationDto {
    return Object.assign(new PlaylistMutationDto(), {
      clientMutationId: randomUUID(),
      baseRevision,
      ...extra,
    });
  }

  it("applies public/private visibility, invitation editing, blocks, and default-deny", async () => {
    const owner = await user();
    const invited = await user();
    const stranger = await user();
    const privatePlaylist = await playlist(owner, "invited_only", "private");

    await expect(
      service.get(stranger, privatePlaylist.id),
    ).rejects.toBeInstanceOf(NotFoundException);
    const hiddenTrackId = await track("Hidden track");
    await expect(
      service.add(
        invited,
        privatePlaylist.id,
        Object.assign(new AddPlaylistItemDto(), mutation(0), {
          canonicalTrackId: hiddenTrackId,
        }),
      ),
    ).rejects.toBeInstanceOf(NotFoundException);

    await service.invite(owner, privatePlaylist.id, invited, mutation(0));
    const visible = await service.get(invited, privatePlaylist.id);
    expect(visible.id).toBe(privatePlaylist.id);
    expect(visible.canEdit).toBe(true);
    expect((await service.discover(invited)).map((row) => row.id)).toContain(
      privatePlaylist.id,
    );
    expect(
      (await service.discover(stranger)).map((row) => row.id),
    ).not.toContain(privatePlaylist.id);

    const trackId = await track("Invite track");
    const edit = await service.add(
      invited,
      privatePlaylist.id,
      Object.assign(new AddPlaylistItemDto(), mutation(1), {
        canonicalTrackId: trackId,
      }),
    );
    expect(edit.revision).toBe(2);
    await dataSource.getRepository(BlockEntity).insert({
      blockerId: owner,
      blockedId: invited,
    });
    expect(
      (await service.discover(invited)).map((row) => row.id),
    ).not.toContain(privatePlaylist.id);
    await expect(
      service.get(invited, privatePlaylist.id),
    ).rejects.toBeInstanceOf(NotFoundException);
    await expect(
      service.add(
        invited,
        privatePlaylist.id,
        Object.assign(new AddPlaylistItemDto(), mutation(2), {
          canonicalTrackId: trackId,
        }),
      ),
    ).rejects.toBeInstanceOf(NotFoundException);
  });

  it("allows public everyone edits and conceals blocked playlists in discovery", async () => {
    const owner = await user();
    const editor = await user();
    const viewer = await user();
    const publicPlaylist = await playlist(owner, "everyone", "public");
    await service.add(
      editor,
      publicPlaylist.id,
      Object.assign(new AddPlaylistItemDto(), mutation(0), {
        canonicalTrackId: await track("Open track"),
      }),
    );
    const discovered = await service.discover(viewer);
    expect(discovered.map((row) => row.id)).toContain(publicPlaylist.id);

    await dataSource.getRepository(BlockEntity).insert({
      blockerId: owner,
      blockedId: viewer,
    });
    expect((await service.discover(viewer)).map((row) => row.id)).not.toContain(
      publicPlaylist.id,
    );
    await expect(service.get(viewer, publicPlaylist.id)).rejects.toBeInstanceOf(
      NotFoundException,
    );
  });

  it("applies invited-only editing on public playlists and removes edit access immediately", async () => {
    const owner = await user();
    const invited = await user();
    const publicPlaylist = await playlist(owner, "invited_only", "public");
    const trackId = await track("Invitation policy track");

    await expect(
      service.add(
        invited,
        publicPlaylist.id,
        Object.assign(new AddPlaylistItemDto(), mutation(0), {
          canonicalTrackId: trackId,
        }),
      ),
    ).rejects.toBeInstanceOf(NotFoundException);
    await service.invite(owner, publicPlaylist.id, invited, mutation(0));
    await service.add(
      invited,
      publicPlaylist.id,
      Object.assign(new AddPlaylistItemDto(), mutation(1), {
        canonicalTrackId: trackId,
      }),
    );
    await service.removeInvite(owner, publicPlaylist.id, invited, mutation(2));
    expect((await service.get(invited, publicPlaylist.id)).id).toBe(
      publicPlaylist.id,
    );
    await expect(
      service.add(
        invited,
        publicPlaylist.id,
        Object.assign(new AddPlaylistItemDto(), mutation(3), {
          canonicalTrackId: trackId,
        }),
      ),
    ).rejects.toBeInstanceOf(NotFoundException);
  });

  it("preserves duplicate tracks as distinct stable items and orders add, move, and remove", async () => {
    const owner = await user();
    const id = (await playlist(owner)).id;
    const trackId = await track("Repeat track");
    const first = await service.add(
      owner,
      id,
      Object.assign(new AddPlaylistItemDto(), mutation(0), {
        canonicalTrackId: trackId,
      }),
    );
    const second = await service.add(
      owner,
      id,
      Object.assign(new AddPlaylistItemDto(), mutation(1), {
        canonicalTrackId: trackId,
      }),
    );
    const firstItem = (first.item as { id: string }).id;
    const secondItem = (second.item as { id: string }).id;
    expect(firstItem).not.toBe(secondItem);

    const moved = await service.move(
      owner,
      id,
      Object.assign(new MovePlaylistItemDto(), mutation(2), {
        itemId: secondItem,
        position: 0,
      }),
    );
    expect(moved.position).toBe(0);
    const snapshot = (await service.get(owner, id)) as {
      items: {
        id: string;
        position: number;
        title: string;
        artists: string[];
      }[];
      currentRevision: number;
    };
    expect(snapshot.items.map((item) => item.id)).toEqual([
      secondItem,
      firstItem,
    ]);
    expect(snapshot.items.map((item) => item.position)).toEqual([0, 1]);
    expect(snapshot.items[0]).toMatchObject({
      title: "Repeat track",
      artists: [],
    });

    await service.removeItem(
      owner,
      id,
      Object.assign(new RemovePlaylistItemDto(), mutation(3), {
        itemId: secondItem,
      }),
    );
    const final = (await service.get(owner, id)) as {
      items: { id: string; position: number }[];
      currentRevision: number;
    };
    expect(final.items).toEqual([
      expect.objectContaining({ id: firstItem, position: 0 }),
    ]);
    expect(final.currentRevision).toBe(4);
  });

  it("returns exact prior results for retries and rejects stale or reused mutations", async () => {
    const owner = await user();
    const id = (await playlist(owner)).id;
    const trackId = await track("Idempotent item");
    const request = Object.assign(new AddPlaylistItemDto(), mutation(0), {
      canonicalTrackId: trackId,
    });
    const first = await service.add(owner, id, request);
    const retry = await service.add(owner, id, request);
    expect(retry).toEqual(first);

    const staleError = await captureError(
      service.add(
        owner,
        id,
        Object.assign(new AddPlaylistItemDto(), mutation(0), {
          canonicalTrackId: trackId,
        }),
      ),
    );
    expect(staleError).toBeInstanceOf(HttpException);
    expect((staleError as HttpException).getResponse()).toMatchObject({
      code: "PLAYLIST_REVISION_CONFLICT",
    });

    const reusedError = await captureError(
      service.add(
        owner,
        id,
        Object.assign(new AddPlaylistItemDto(), {
          clientMutationId: request.clientMutationId,
          baseRevision: 0,
          canonicalTrackId: randomUUID(),
        }),
      ),
    );
    expect(reusedError).toBeInstanceOf(HttpException);
    expect((reusedError as HttpException).getResponse()).toMatchObject({
      code: "PLAYLIST_MUTATION_ID_REUSED",
    });
  });

  it("increments metadata revisions and serializes conflicting concurrent writes", async () => {
    const owner = await user();
    const id = (await playlist(owner)).id;
    const updated = await service.update(
      owner,
      id,
      Object.assign(new UpdatePlaylistDto(), mutation(0), { title: "Renamed" }),
    );
    expect(updated.revision).toBe(1);
    expect(
      updated.playlist as { title: string; currentRevision: number },
    ).toMatchObject({ title: "Renamed", currentRevision: 1 });

    const trackId = await track("Concurrent item");
    let arrivals = 0;
    let open!: () => void;
    const gate = new Promise<void>((resolve) => {
      open = resolve;
    });
    const writers = Array.from({ length: 8 }, async () => {
      arrivals += 1;
      if (arrivals === 8) open();
      await gate;
      return service.add(
        owner,
        id,
        Object.assign(new AddPlaylistItemDto(), mutation(1), {
          canonicalTrackId: trackId,
        }),
      );
    });
    const results = await Promise.allSettled(writers);
    expect(
      results.filter((result) => result.status === "fulfilled"),
    ).toHaveLength(1);
    expect(
      results.filter((result) => result.status === "rejected"),
    ).toHaveLength(7);
    for (const result of results) {
      if (result.status === "rejected") {
        expect(result.reason).toBeInstanceOf(HttpException);
        if (result.reason instanceof HttpException) {
          expect(result.reason.getResponse()).toMatchObject({
            code: "PLAYLIST_REVISION_CONFLICT",
          });
        }
      }
    }
    const snapshot = (await service.get(owner, id)) as {
      currentRevision: number;
      items: unknown[];
    };
    expect(snapshot.currentRevision).toBe(2);
    expect(snapshot.items).toHaveLength(1);
  });

  it("updates updatedAt exactly once for a committed mutation and not for retries or stale edits", async () => {
    type TimestampRow = {
      createdAt: Date;
      updatedAt: Date;
      revision?: number;
    };
    const owner = await user();
    const id = (await playlist(owner)).id;
    await dataSource.query(
      `UPDATE playlists SET updated_at = now() - interval '1 hour' WHERE id = $1`,
      [id],
    );
    const before = await dataSource.query<TimestampRow[]>(
      `SELECT created_at AS "createdAt", updated_at AS "updatedAt" FROM playlists WHERE id = $1`,
      [id],
    );
    const trackId = await track("Timestamp track");
    const request = Object.assign(new AddPlaylistItemDto(), mutation(0), {
      canonicalTrackId: trackId,
    });
    const committed = await service.add(owner, id, request);
    const afterCommit = await dataSource.query<TimestampRow[]>(
      `SELECT created_at AS "createdAt", updated_at AS "updatedAt", current_revision AS "revision" FROM playlists WHERE id = $1`,
      [id],
    );
    expect(new Date(afterCommit[0]!.createdAt).getTime()).toBe(
      new Date(before[0]!.createdAt).getTime(),
    );
    expect(new Date(afterCommit[0]!.updatedAt).getTime()).toBeGreaterThan(
      new Date(before[0]!.updatedAt).getTime(),
    );
    expect(afterCommit[0]!.revision).toBe(1);
    const committedUpdatedAt = afterCommit[0]!.updatedAt;
    expect(await service.add(owner, id, request)).toEqual(committed);
    const afterRetry = await dataSource.query<TimestampRow[]>(
      `SELECT updated_at AS "updatedAt" FROM playlists WHERE id = $1`,
      [id],
    );
    expect(new Date(afterRetry[0]!.updatedAt).getTime()).toBe(
      new Date(committedUpdatedAt).getTime(),
    );

    const stale = Object.assign(new AddPlaylistItemDto(), mutation(0), {
      canonicalTrackId: await track("Stale timestamp track"),
    });
    const staleError = await captureError(service.add(owner, id, stale));
    expect(staleError).toBeInstanceOf(HttpException);
    expect((staleError as HttpException).getResponse()).toMatchObject({
      code: "PLAYLIST_REVISION_CONFLICT",
    });
    const afterFailure = await dataSource.query<TimestampRow[]>(
      `SELECT updated_at AS "updatedAt" FROM playlists WHERE id = $1`,
      [id],
    );
    expect(new Date(afterFailure[0]!.updatedAt).getTime()).toBe(
      new Date(committedUpdatedAt).getTime(),
    );
  });

  it("serializes simultaneous same-item and different-item moves without corrupting order", async () => {
    const owner = await user();
    const id = (await playlist(owner)).id;
    const itemIds: string[] = [];
    for (let position = 0; position < 3; position += 1) {
      const result = await service.add(
        owner,
        id,
        Object.assign(new AddPlaylistItemDto(), mutation(position), {
          canonicalTrackId: await track(`Move track ${position}`),
        }),
      );
      itemIds.push((result.item as { id: string }).id);
    }

    let arrivals = 0;
    let open!: () => void;
    const gate = new Promise<void>((resolve) => {
      open = resolve;
    });
    const moves = [
      { itemId: itemIds[0]!, position: 2 },
      { itemId: itemIds[2]!, position: 0 },
    ].map(async (move) => {
      arrivals += 1;
      if (arrivals === 2) open();
      await gate;
      return service.move(
        owner,
        id,
        Object.assign(new MovePlaylistItemDto(), mutation(3), move),
      );
    });
    const results = await Promise.allSettled(moves);
    expect(
      results.filter((result) => result.status === "fulfilled"),
    ).toHaveLength(1);
    const snapshot = (await service.get(owner, id)) as {
      currentRevision: number;
      items: { id: string; position: number }[];
    };
    expect(snapshot.currentRevision).toBe(4);
    expect(snapshot.items.map((item) => item.id).sort()).toEqual(
      [...itemIds].sort(),
    );
    expect(snapshot.items.map((item) => item.position)).toEqual([0, 1, 2]);

    arrivals = 0;
    const sameItemGate = new Promise<void>((resolve) => {
      open = resolve;
    });
    const sameItemMoves = [0, 2].map(async (position) => {
      arrivals += 1;
      if (arrivals === 2) open();
      await sameItemGate;
      return service.move(
        owner,
        id,
        Object.assign(new MovePlaylistItemDto(), mutation(4), {
          itemId: itemIds[1]!,
          position,
        }),
      );
    });
    const sameItemResults = await Promise.allSettled(sameItemMoves);
    expect(
      sameItemResults.filter((result) => result.status === "fulfilled"),
    ).toHaveLength(1);
    const final = (await service.get(owner, id)) as {
      currentRevision: number;
      items: { id: string; position: number }[];
    };
    expect(final.currentRevision).toBe(5);
    expect(final.items.map((item) => item.position)).toEqual([0, 1, 2]);
    expect(final.items.map((item) => item.id).sort()).toEqual(
      [...itemIds].sort(),
    );
  });

  it("ranks public discovery by deterministic provider-neutral preference overlap", async () => {
    const viewer = await user();
    const owner = await user();
    const matching = await playlist(owner);
    const other = await playlist(owner);
    const preferredTrack = await track("Signal Bloom");
    const otherTrack = await track("Quiet Circuit");
    await service.add(
      owner,
      matching.id,
      Object.assign(new AddPlaylistItemDto(), mutation(0), {
        canonicalTrackId: preferredTrack,
      }),
    );
    await service.add(
      owner,
      other.id,
      Object.assign(new AddPlaylistItemDto(), mutation(0), {
        canonicalTrackId: otherTrack,
      }),
    );
    await dataSource.getRepository(PreferenceEntity).insert({
      userId: viewer,
      kind: "track",
      value: "Signal Bloom",
      normalizedValue: "signal bloom",
    });
    const discovery = (await service.discover(viewer)) as {
      id: string;
      tasteOverlap: { score: number; sharedCount: number };
    }[];
    expect(discovery[0]?.id).toBe(matching.id);
    expect(discovery[0]?.tasteOverlap).toEqual({ score: 100, sharedCount: 1 });
    expect(
      discovery.find((row) => row.id === other.id)?.tasteOverlap.score,
    ).toBe(0);
  });
});

async function captureError(action: Promise<unknown>): Promise<unknown> {
  try {
    await action;
  } catch (error) {
    return error;
  }
  throw new Error("Expected operation to fail");
}
