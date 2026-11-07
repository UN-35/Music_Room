import { Injectable, type OnModuleDestroy } from "@nestjs/common";
import { SpotifyAccountsService } from "./spotify-accounts.service";
import {
  SpotifyAlbumPlaybackGuard,
  type AlbumPlaybackTrack,
} from "./spotify-album-playback-guard";
import {
  ProviderError,
  type MusicProvider,
  type ProviderContext,
  type ProviderTrack,
  type ProviderDevice,
  type ProviderPlaybackState,
} from "./provider.types";

interface SpotifyTrack {
  id: string;
  name: string;
  artists: { name: string }[];
  duration_ms?: number;
  explicit?: boolean;
  type?: string;
  uri?: string;
  album?: { uri: string };
  linked_from?: { id: string; uri?: string };
}
interface SpotifyPlayback {
  device?: { id: string; is_active?: boolean; volume_percent?: number };
  shuffle_state?: boolean;
  repeat_state?: "off" | "track" | "context";
  is_playing: boolean;
  item?: SpotifyTrack;
  context?: { uri: string } | null;
  progress_ms?: number;
}

interface PlaybackTrack extends AlbumPlaybackTrack {
  uri: string;
  albumUri?: string | undefined;
}

@Injectable()
export class SpotifyProvider implements MusicProvider, OnModuleDestroy {
  readonly type = "spotify" as const;
  readonly capabilities = {
    search: true,
    deviceDiscovery: true,
    playback: true,
    pause: true,
    resume: true,
    skip: true,
  } as const;
  private readonly tracks = new Map<string, PlaybackTrack>();
  private readonly albumModeUntil = new Map<string, number>();
  private readonly playbackVersions = new Map<string, number>();
  private version = 0;
  private readonly albumGuard: SpotifyAlbumPlaybackGuard;

  constructor(private readonly accounts: SpotifyAccountsService) {
    this.albumGuard = new SpotifyAlbumPlaybackGuard(
      (context) =>
        this.accounts.request<SpotifyPlayback>(context, "/me/player"),
      (context, deviceId) =>
        this.accounts.request(context, this.target("pause", deviceId), "PUT"),
    );
  }

  onModuleDestroy(): void {
    this.albumGuard.dispose();
    this.tracks.clear();
    this.albumModeUntil.clear();
    this.playbackVersions.clear();
  }

  async searchTracks(
    query: string,
    context?: ProviderContext,
  ): Promise<ProviderTrack[]> {
    const response = await this.accounts.request<{
      tracks: { items: SpotifyTrack[] };
    }>(
      this.requireContext(context),
      `/search?${new URLSearchParams({ q: query, type: "track", limit: "10" })}`,
    );
    return (response?.tracks?.items ?? [])
      .filter((track) => track?.id)
      .map((track) => this.track(track, context));
  }
  async resolveTrack(
    id: string,
    context?: ProviderContext,
  ): Promise<ProviderTrack> {
    const track = await this.accounts.request<SpotifyTrack>(
      this.requireContext(context),
      `/tracks/${encodeURIComponent(id)}?market=from_token`,
    );
    if (!track?.id)
      throw new ProviderError("unavailable", "Spotify track not found.");
    return this.track(track, context, id);
  }
  async listPlaybackDevices(
    context: ProviderContext,
  ): Promise<ProviderDevice[]> {
    const response = await this.accounts.request<{
      devices: {
        id: string | null;
        name: string;
        type: string;
        is_restricted: boolean;
      }[];
    }>(context, "/me/player/devices");
    return (response?.devices ?? [])
      .filter((device) => device.id)
      .map((device) => ({
        providerDeviceId: device.id!,
        name: device.name,
        type: device.type.toLowerCase(),
        isAvailable: true,
        canPlay: !device.is_restricted,
      }));
  }
  async getQueue(context: ProviderContext): Promise<ProviderTrack[]> {
    const result = await this.accounts.request<{ queue: SpotifyTrack[] }>(
      context,
      "/me/player/queue",
    );
    return (result?.queue ?? [])
      .filter((track) => track?.id && track.type === "track")
      .map((track) => this.track(track, context));
  }

  async getPlaybackState(
    context: ProviderContext,
    deviceId: string,
  ): Promise<ProviderPlaybackState> {
    const playback = await this.accounts.request<SpotifyPlayback>(
      context,
      "/me/player",
    );
    if (!playback || playback.device?.id !== deviceId)
      return this.state(context, deviceId, "stopped");
    return {
      ...this.state(
        context,
        deviceId,
        playback.is_playing ? "playing" : "paused",
      ),
      providerTrackId:
        playback.item?.type === "track" ? playback.item.id : null,
      ...(playback.item?.linked_from
        ? { linkedFromProviderTrackId: playback.item.linked_from.id }
        : {}),
      ...(playback.context?.uri
        ? { playbackContextUri: playback.context.uri }
        : {}),
      positionMs: playback.progress_ms ?? 0,
      ...(playback.device?.volume_percent === undefined
        ? {}
        : { volumePercent: playback.device.volume_percent }),
      ...(playback.shuffle_state === undefined
        ? {}
        : { shuffleEnabled: playback.shuffle_state }),
      ...(playback.repeat_state === undefined
        ? {}
        : { repeatMode: playback.repeat_state }),
      ...(playback.item?.type === "track" &&
      playback.item.name &&
      playback.item.artists
        ? { track: this.track(playback.item, context) }
        : {}),
    };
  }
  private async startPlayback(
    context: ProviderContext,
    deviceId: string,
    body: unknown,
    generation: number,
  ): Promise<void> {
    // Spotify device IDs are only persistent "to some extent". Refresh the
    // provider list immediately before issuing a play command so a stale row
    // in our database cannot receive a misleading 204 response.
    const devices = await this.listPlaybackDevices(context);
    const selected = devices.find(
      (device) => device.providerDeviceId === deviceId,
    );
    if (!selected || !selected.canPlay)
      throw new ProviderError(
        "device_unavailable",
        "Spotify no longer lists the selected device. Open Spotify on it, resync devices, and try again.",
      );
    this.assertPlaybackVersion(context, generation);
    try {
      await this.accounts.request(
        context,
        this.target("play", deviceId),
        "PUT",
        body,
      );
    } catch (error) {
      if (
        !(error instanceof ProviderError) ||
        error.code !== "device_unavailable"
      )
        throw error;
      // A discoverable device may still need waking after NO_ACTIVE_DEVICE.
      this.assertPlaybackVersion(context, generation);
      await this.activateDevice(context, deviceId);
      this.assertPlaybackVersion(context, generation);
      await this.accounts.request(
        context,
        this.target("play", deviceId),
        "PUT",
        body,
      );
    }
  }

  private async activateDevice(
    context: ProviderContext,
    deviceId: string,
  ): Promise<void> {
    await this.accounts.request(context, "/me/player", "PUT", {
      device_ids: [deviceId],
    });
    await new Promise((resolve) => setTimeout(resolve, 750));
  }

  private async verifyPlayback(
    context: ProviderContext,
    deviceId: string,
    track: PlaybackTrack,
  ): Promise<{ state: ProviderPlaybackState; matches: boolean }> {
    await new Promise((resolve) => setTimeout(resolve, 2500));
    try {
      const state = await this.getPlaybackState(context, deviceId);
      return {
        state,
        matches: state.status === "playing" && this.matchesTrack(track, state),
      };
    } catch (error) {
      if (
        !(error instanceof ProviderError) ||
        !["unavailable", "timeout"].includes(error.code)
      )
        throw error;
      return {
        state: {
          ...this.state(context, deviceId, "stopped"),
          stateUnavailable: true,
        },
        matches: false,
      };
    }
  }

  private matchesTrack(
    track: AlbumPlaybackTrack,
    state: ProviderPlaybackState,
  ): boolean {
    return !!(
      (state.providerTrackId && track.aliases.has(state.providerTrackId)) ||
      (state.linkedFromProviderTrackId &&
        track.aliases.has(state.linkedFromProviderTrackId))
    );
  }

  private cachedTrack(context: ProviderContext, id: string): PlaybackTrack {
    return (
      this.tracks.get(`${context.connectionId}:${id}`) ?? {
        id,
        uri: `spotify:track:${id}`,
        aliases: new Set([id]),
      }
    );
  }

  private async albumTrack(
    context: ProviderContext,
    id: string,
  ): Promise<PlaybackTrack> {
    if (!this.cachedTrack(context, id).albumUri)
      await this.resolveTrack(id, context);
    const track = this.cachedTrack(context, id);
    if (!track.albumUri)
      throw new ProviderError(
        "playback_not_started",
        "Spotify did not provide an album for the requested song.",
      );
    return track;
  }

  private async playAlbum(
    context: ProviderContext,
    deviceId: string,
    first: PlaybackTrack,
    staleQueuedIds: Set<string>,
    generation: number,
  ): Promise<ProviderPlaybackState> {
    const body = { context_uri: first.albumUri!, offset: { uri: first.uri } };
    await this.startPlayback(context, deviceId, body, generation);
    let fallback = await this.verifyPlayback(context, deviceId, first);
    this.assertPlaybackVersion(context, generation);
    // Only skip a stale song that this app explicitly queued in its previous
    // managed session. Album-generated upcoming songs are never a queue to clear.
    if (
      !fallback.matches &&
      fallback.state.status === "playing" &&
      ((fallback.state.providerTrackId &&
        staleQueuedIds.has(fallback.state.providerTrackId)) ||
        (fallback.state.linkedFromProviderTrackId &&
          staleQueuedIds.has(fallback.state.linkedFromProviderTrackId)))
    ) {
      await this.accounts.request(
        context,
        this.target("next", deviceId),
        "POST",
      );
      await this.startPlayback(context, deviceId, body, generation);
      fallback = await this.verifyPlayback(context, deviceId, first);
      this.assertPlaybackVersion(context, generation);
    }
    if (!fallback.matches) {
      if (
        fallback.state.playbackContextUri === first.albumUri ||
        fallback.state.stateUnavailable
      ) {
        try {
          await this.accounts.request(
            context,
            this.target("pause", deviceId),
            "PUT",
          );
        } catch {
          /* Preserve the original verification failure. */
        }
      }
      throw new ProviderError(
        "playback_not_started",
        "Spotify did not start the requested song through its album either.",
      );
    }
    return fallback.state;
  }

  private async playRequestedTracks(
    context: ProviderContext,
    deviceId: string,
    trackIds: string[],
    singleSong = false,
  ): Promise<ProviderPlaybackState> {
    const staleQueuedIds = this.albumGuard.queuedIds(context.connectionId);
    const generation = this.cancelManagedPlayback(context);
    const modeKey = `${context.connectionId}:${deviceId}`;
    let first = this.cachedTrack(context, trackIds[0]!);
    if ((this.albumModeUntil.get(modeKey) ?? 0) <= Date.now()) {
      await this.startPlayback(
        context,
        deviceId,
        {
          uris: (singleSong ? trackIds.slice(0, 1) : trackIds).map(
            (id) => this.cachedTrack(context, id).uri,
          ),
        },
        generation,
      );
      const normal = await this.verifyPlayback(context, deviceId, first);
      this.assertPlaybackVersion(context, generation);
      if (normal.matches) {
        this.albumModeUntil.delete(modeKey);
        if (singleSong && trackIds.length > 1)
          await this.queueTracks(context, deviceId, trackIds.slice(1));
        return normal.state;
      }
    }
    first = await this.albumTrack(context, trackIds[0]!);
    this.assertPlaybackVersion(context, generation);
    const fallbackState = await this.playAlbum(
      context,
      deviceId,
      first,
      staleQueuedIds,
      generation,
    );
    this.assertPlaybackVersion(context, generation);
    this.albumModeUntil.set(modeKey, Date.now() + 10 * 60 * 1000);
    this.albumGuard.arm(context, deviceId, first.albumUri!, [first]);
    if (trackIds.length > 1) {
      // queueTracks extends the guard only after each queue write is accepted.
      await this.queueTracks(context, deviceId, trackIds.slice(1));
    }
    return fallbackState;
  }

  async playTracks(
    context: ProviderContext,
    deviceId: string,
    trackIds: string[],
  ): Promise<ProviderPlaybackState> {
    if (!trackIds.length || trackIds.length > 100)
      throw new ProviderError(
        "unsupported",
        "Playlist must contain 1 to 100 tracks.",
      );
    return this.playRequestedTracks(context, deviceId, trackIds);
  }

  async playTrack(
    context: ProviderContext,
    deviceId: string,
    trackId: string,
    nextTrackId?: string,
  ): Promise<ProviderPlaybackState> {
    return this.playRequestedTracks(
      context,
      deviceId,
      nextTrackId ? [trackId, nextTrackId] : [trackId],
      true,
    );
  }
  async pause(
    context: ProviderContext,
    deviceId: string,
  ): Promise<ProviderPlaybackState> {
    await this.accounts.request(context, this.target("pause", deviceId), "PUT");
    return this.readAfterCommand(context, deviceId);
  }
  async resume(
    context: ProviderContext,
    deviceId: string,
  ): Promise<ProviderPlaybackState> {
    await this.accounts.request(context, this.target("play", deviceId), "PUT");
    return this.readAfterCommand(context, deviceId);
  }
  async stop(
    context: ProviderContext,
    deviceId: string,
  ): Promise<ProviderPlaybackState> {
    this.cancelManagedPlayback(context);
    // Spotify has pause, but no stop endpoint. Preserve the reported position.
    const paused = await this.pause(context, deviceId);
    return { ...paused, status: "stopped" };
  }
  async next(
    context: ProviderContext,
    deviceId: string,
  ): Promise<ProviderPlaybackState> {
    this.cancelManagedPlayback(context);
    await this.accounts.request(context, this.target("next", deviceId), "POST");
    return this.readAfterCommand(context, deviceId);
  }
  async previous(
    context: ProviderContext,
    deviceId: string,
  ): Promise<ProviderPlaybackState> {
    this.cancelManagedPlayback(context);
    await this.accounts.request(
      context,
      this.target("previous", deviceId),
      "POST",
    );
    return this.readAfterCommand(context, deviceId);
  }
  async setShuffle(
    context: ProviderContext,
    deviceId: string,
    enabled: boolean,
  ): Promise<ProviderPlaybackState> {
    await this.accounts.request(
      context,
      `/me/player/shuffle?${new URLSearchParams({ state: String(enabled), device_id: deviceId })}`,
      "PUT",
    );
    return this.readAfterCommand(context, deviceId);
  }
  async setRepeat(
    context: ProviderContext,
    deviceId: string,
    mode: "off" | "track" | "context",
  ): Promise<ProviderPlaybackState> {
    await this.accounts.request(
      context,
      `/me/player/repeat?${new URLSearchParams({ state: mode, device_id: deviceId })}`,
      "PUT",
    );
    return this.readAfterCommand(context, deviceId);
  }
  async setVolume(
    context: ProviderContext,
    deviceId: string,
    percent: number,
  ): Promise<ProviderPlaybackState> {
    await this.accounts.request(
      context,
      `/me/player/volume?${new URLSearchParams({ volume_percent: String(percent), device_id: deviceId })}`,
      "PUT",
    );
    return this.readAfterCommand(context, deviceId);
  }
  async seek(
    context: ProviderContext,
    deviceId: string,
    positionMs: number,
  ): Promise<ProviderPlaybackState> {
    const plan = this.albumGuard.snapshot(context.connectionId, deviceId);
    let remainingTracks = plan?.tracks;
    const generation =
      this.playbackVersions.get(context.connectionId) ??
      this.cancelManagedPlayback(context);
    if (plan) this.albumGuard.cancel(context.connectionId);
    const sendSeek = (): Promise<unknown> =>
      this.accounts.request(
        context,
        `/me/player/seek?${new URLSearchParams({ position_ms: String(positionMs), device_id: deviceId })}`,
        "PUT",
      );
    try {
      await sendSeek();
      let state = await this.readAfterCommand(context, deviceId);
      const current = plan?.tracks[0];
      const staleIds = new Set(
        plan?.tracks.slice(1).flatMap((track) => [...track.aliases]) ?? [],
      );
      if (
        current &&
        !this.matchesTrack(current, state) &&
        ((state.providerTrackId && staleIds.has(state.providerTrackId)) ||
          (state.linkedFromProviderTrackId &&
            staleIds.has(state.linkedFromProviderTrackId)))
      ) {
        if (this.playbackVersions.get(context.connectionId) !== generation)
          return state;
        await this.accounts.request(
          context,
          this.target("next", deviceId),
          "POST",
        );
        const track = this.cachedTrack(context, current.id);
        await this.playAlbum(
          context,
          deviceId,
          { ...track, albumUri: plan.albumUri },
          new Set(),
          generation,
        );
        await sendSeek();
        state = await this.readAfterCommand(context, deviceId);
        // The skip consumed a managed queued item. Without an API queue-clear
        // operation, do not promise those old queue entries as the next song.
        remainingTracks = [current];
      }
      return state;
    } finally {
      // A seek must not lose the stop-after-track guard, including on a read
      // failure, and must never resurrect a guard replaced by a newer play.
      if (
        plan &&
        this.playbackVersions.get(context.connectionId) === generation
      )
        this.albumGuard.arm(context, deviceId, plan.albumUri, remainingTracks!);
    }
  }
  async queue(
    context: ProviderContext,
    deviceId: string,
    trackId: string,
  ): Promise<ProviderPlaybackState> {
    return this.queueTracks(context, deviceId, [trackId]);
  }
  async queueTracks(
    context: ProviderContext,
    deviceId: string,
    trackIds: string[],
  ): Promise<ProviderPlaybackState> {
    let added = 0;
    for (const trackId of trackIds) {
      try {
        await this.accounts.request(
          context,
          `/me/player/queue?${new URLSearchParams({ uri: `spotify:track:${trackId}`, device_id: deviceId })}`,
          "POST",
        );
        added++;
        this.albumGuard.append(context, deviceId, [
          this.cachedTrack(context, trackId),
        ]);
      } catch (error) {
        if (added > 0)
          throw new ProviderError(
            "queue_partially_added",
            "Some songs were added before queuing stopped. Check the queue before trying again.",
          );
        throw error;
      }
    }
    return this.readAfterCommand(context, deviceId);
  }
  private async readAfterCommand(
    context: ProviderContext,
    deviceId: string,
  ): Promise<ProviderPlaybackState> {
    try {
      return await this.getPlaybackState(context, deviceId);
    } catch (error) {
      if (!(error instanceof ProviderError)) throw error;
      // The write was accepted. A separate state read must not turn it into a
      // failed command or encourage replaying a queue/skip operation.
      return {
        ...this.state(context, deviceId, "stopped"),
        stateUnavailable: true,
      };
    }
  }

  private assertPlaybackVersion(
    context: ProviderContext,
    generation: number,
  ): void {
    if (this.playbackVersions.get(context.connectionId) !== generation)
      throw new ProviderError(
        "playback_not_started",
        "A newer playback request replaced this one.",
      );
  }

  private cancelManagedPlayback(context: ProviderContext): number {
    this.albumGuard.cancel(context.connectionId);
    const generation = ++this.version;
    this.playbackVersions.set(context.connectionId, generation);
    return generation;
  }

  private target(action: string, deviceId: string): string {
    return `/me/player/${action}?${new URLSearchParams({ device_id: deviceId })}`;
  }
  private track(
    track: SpotifyTrack,
    context?: ProviderContext,
    requestedId?: string,
  ): ProviderTrack {
    if (context) {
      const aliases = new Set([
        track.id,
        ...(track.linked_from ? [track.linked_from.id] : []),
        ...(requestedId ? [requestedId] : []),
      ]);
      const previous = this.cachedTrack(context, requestedId ?? track.id);
      const cached: PlaybackTrack = {
        id: track.id,
        uri: track.uri ?? `spotify:track:${track.id}`,
        albumUri: track.album?.uri ?? previous.albumUri,
        durationMs: track.duration_ms ?? previous.durationMs,
        aliases: new Set([...previous.aliases, ...aliases]),
      };
      for (const id of cached.aliases)
        this.tracks.set(`${context.connectionId}:${id}`, cached);
    }
    return {
      providerTrackId: track.linked_from?.id ?? track.id,
      title: track.name,
      artists: track.artists.map((artist) => artist.name),
      durationMs: track.duration_ms ?? null,
      explicit: track.explicit ?? null,
    };
  }
  private requireContext(context?: ProviderContext): ProviderContext {
    if (!context)
      throw new ProviderError(
        "authentication_required",
        "Connect Spotify in Music and devices before searching.",
      );
    return context;
  }
  private state(
    context: ProviderContext,
    deviceId: string,
    status: ProviderPlaybackState["status"],
  ): ProviderPlaybackState {
    return {
      connectionId: context.connectionId,
      providerDeviceId: deviceId,
      status,
      providerTrackId: null,
      positionMs: 0,
    };
  }
}
