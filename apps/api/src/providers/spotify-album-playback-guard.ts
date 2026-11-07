import { ProviderError, type ProviderContext } from "./provider.types";

export interface AlbumPlaybackTrack {
  id: string;
  aliases: Set<string>;
  durationMs?: number | undefined;
}

export interface AlbumPlayback {
  device?: { id: string };
  context?: { uri: string } | null;
  is_playing: boolean;
  item?: {
    id: string;
    linked_from?: { id: string };
    duration_ms?: number;
  } | null;
  progress_ms?: number | null;
}

interface PlaybackGuard {
  context: ProviderContext;
  deviceId: string;
  albumUri: string;
  tracks: AlbumPlaybackTrack[];
  index: number;
  progress?: number;
  timer?: ReturnType<typeof setTimeout>;
}

/** Bounds album-context playback to the songs explicitly requested by the app. */
export class SpotifyAlbumPlaybackGuard {
  private readonly guards = new Map<string, PlaybackGuard>();

  constructor(
    private readonly read: (
      context: ProviderContext,
    ) => Promise<AlbumPlayback | null>,
    private readonly pause: (
      context: ProviderContext,
      deviceId: string,
    ) => Promise<unknown>,
  ) {}

  queuedIds(connectionId: string): Set<string> {
    const guard = this.guards.get(connectionId);
    return new Set(
      guard?.tracks
        .slice(guard.index + 1)
        .flatMap((track) => [...track.aliases]) ?? [],
    );
  }

  snapshot(
    connectionId: string,
    deviceId: string,
  ): { albumUri: string; tracks: AlbumPlaybackTrack[] } | undefined {
    const guard = this.guards.get(connectionId);
    if (guard?.deviceId !== deviceId) return undefined;
    return {
      albumUri: guard.albumUri,
      tracks: guard.tracks.slice(guard.index),
    };
  }

  cancel(connectionId: string): void {
    const guard = this.guards.get(connectionId);
    if (guard?.timer) clearTimeout(guard.timer);
    this.guards.delete(connectionId);
  }

  dispose(): void {
    for (const connectionId of this.guards.keys()) this.cancel(connectionId);
  }

  arm(
    context: ProviderContext,
    deviceId: string,
    albumUri: string,
    tracks: AlbumPlaybackTrack[],
  ): void {
    this.cancel(context.connectionId);
    const guard: PlaybackGuard = {
      context,
      deviceId,
      albumUri,
      tracks: [...tracks],
      index: 0,
    };
    this.guards.set(context.connectionId, guard);
    this.schedule(guard, 1000);
  }

  append(
    context: ProviderContext,
    deviceId: string,
    tracks: AlbumPlaybackTrack[],
  ): void {
    const guard = this.guards.get(context.connectionId);
    if (guard?.deviceId === deviceId) guard.tracks.push(...tracks);
  }

  resetProgress(connectionId: string): void {
    const guard = this.guards.get(connectionId);
    if (guard) delete guard.progress;
  }

  private active(guard: PlaybackGuard): boolean {
    return this.guards.get(guard.context.connectionId) === guard;
  }

  private schedule(guard: PlaybackGuard, delay: number): void {
    if (!this.active(guard)) return;
    guard.timer = setTimeout(() => void this.check(guard), delay);
    guard.timer.unref?.();
  }

  private matches(
    track: AlbumPlaybackTrack,
    item: NonNullable<AlbumPlayback["item"]>,
  ): boolean {
    return (
      track.aliases.has(item.id) ||
      !!(item.linked_from && track.aliases.has(item.linked_from.id))
    );
  }

  private async check(guard: PlaybackGuard): Promise<void> {
    try {
      const playback = await this.read(guard.context);
      // A new play command may supersede this guard while the read is pending.
      if (!this.active(guard)) return;
      if (
        !playback ||
        playback.device?.id !== guard.deviceId ||
        playback.context?.uri !== guard.albumUri
      ) {
        this.cancel(guard.context.connectionId);
        return;
      }
      const item = playback.item;
      if (!item || !playback.is_playing) {
        this.schedule(guard, 1000);
        return;
      }
      let index = guard.tracks.findIndex(
        (track, position) =>
          position >= guard.index && this.matches(track, item),
      );
      // Repeated copies of the same song have the same ID; detect its restart.
      if (
        index === guard.index &&
        guard.progress !== undefined &&
        (playback.progress_ms ?? 0) + 1000 < guard.progress &&
        guard.tracks[index + 1] &&
        this.matches(guard.tracks[index + 1]!, item)
      )
        index++;
      if (index < 0) {
        await this.pause(guard.context, guard.deviceId);
        if (this.active(guard)) this.cancel(guard.context.connectionId);
        return;
      }
      guard.index = index;
      guard.progress = playback.progress_ms ?? 0;
      const duration = item.duration_ms ?? guard.tracks[index]?.durationMs;
      const remaining =
        duration === undefined ? undefined : duration - guard.progress;
      if (
        index === guard.tracks.length - 1 &&
        remaining !== undefined &&
        remaining <= 200
      ) {
        await this.pause(guard.context, guard.deviceId);
        if (this.active(guard)) this.cancel(guard.context.connectionId);
        return;
      }
      this.schedule(
        guard,
        remaining !== undefined &&
          remaining > 200 &&
          index === guard.tracks.length - 1
          ? Math.min(1000, remaining - 150)
          : 1000,
      );
    } catch (error) {
      if (!this.active(guard)) return;
      if (
        error instanceof ProviderError &&
        (error.code === "authentication_required" ||
          error.code === "device_unavailable")
      ) {
        this.cancel(guard.context.connectionId);
        return;
      }
      this.schedule(
        guard,
        error instanceof ProviderError && error.retryAfterSeconds
          ? Math.max(1000, error.retryAfterSeconds * 1000)
          : 1000,
      );
    }
  }
}
