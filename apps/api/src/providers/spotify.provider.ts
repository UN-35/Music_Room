import { Injectable } from "@nestjs/common";
import { SpotifyAccountsService } from "./spotify-accounts.service";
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
}
interface SpotifyPlayback {
  device?: { id: string; is_active?: boolean; volume_percent?: number };
  shuffle_state?: boolean;
  repeat_state?: "off" | "track" | "context";
  is_playing: boolean;
  item?: SpotifyTrack;
  progress_ms?: number;
}

@Injectable()
export class SpotifyProvider implements MusicProvider {
  readonly type = "spotify" as const;
  readonly capabilities = {
    search: true,
    deviceDiscovery: true,
    playback: true,
    pause: true,
    resume: true,
    skip: true,
  } as const;
  constructor(private readonly accounts: SpotifyAccountsService) {}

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
      .map((track) => this.track(track));
  }
  async resolveTrack(
    id: string,
    context?: ProviderContext,
  ): Promise<ProviderTrack> {
    const track = await this.accounts.request<SpotifyTrack>(
      this.requireContext(context),
      `/tracks/${encodeURIComponent(id)}`,
    );
    if (!track?.id)
      throw new ProviderError("unavailable", "Spotify track not found.");
    return this.track(track);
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
      .map((track) => this.track(track));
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
        ? { track: this.track(playback.item) }
        : {}),
    };
  }
  private async startPlayback(
    context: ProviderContext,
    deviceId: string,
    body: unknown,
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
    const playback = await this.accounts.request<SpotifyPlayback>(
      context,
      "/me/player",
    );
    if (playback?.device?.id !== deviceId || !playback.device.is_active) {
      await this.activateDevice(context, deviceId);
    }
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
      // The device can become inactive between the preflight read and play.
      await this.activateDevice(context, deviceId);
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
      play: true,
    });
    await new Promise((resolve) => setTimeout(resolve, 750));
  }

  private async confirmPlayback(
    context: ProviderContext,
    deviceId: string,
    trackIds: string[],
  ): Promise<ProviderPlaybackState> {
    for (let attempt = 0; attempt < 4; attempt++) {
      if (attempt > 0) await new Promise((resolve) => setTimeout(resolve, 500));
      const state = await this.getPlaybackState(context, deviceId);
      if (
        state.status === "playing" &&
        state.providerTrackId &&
        trackIds.includes(state.providerTrackId)
      )
        return state;
    }
    const devices = await this.listPlaybackDevices(context);
    if (!devices.some((device) => device.providerDeviceId === deviceId)) {
      throw new ProviderError(
        "device_unavailable",
        "Spotify cannot currently reach the selected device. Open Spotify on that device and try again.",
      );
    }
    throw new ProviderError(
      "playback_not_started",
      "Spotify accepted the request but did not start the requested music on the selected device.",
    );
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
    await this.startPlayback(context, deviceId, {
      uris: trackIds.map((id) => `spotify:track:${id}`),
      offset: { position: 0 },
      position_ms: 0,
    });
    return this.confirmPlayback(context, deviceId, trackIds);
  }

  async playTrack(
    context: ProviderContext,
    deviceId: string,
    trackId: string,
  ): Promise<ProviderPlaybackState> {
    await this.startPlayback(context, deviceId, {
      uris: [`spotify:track:${trackId}`],
    });
    return this.confirmPlayback(context, deviceId, [trackId]);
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
    // Spotify has pause, but no stop endpoint. Preserve the reported position.
    const paused = await this.pause(context, deviceId);
    return { ...paused, status: "stopped" };
  }
  async next(
    context: ProviderContext,
    deviceId: string,
  ): Promise<ProviderPlaybackState> {
    await this.accounts.request(context, this.target("next", deviceId), "POST");
    return this.readAfterCommand(context, deviceId);
  }
  async previous(
    context: ProviderContext,
    deviceId: string,
  ): Promise<ProviderPlaybackState> {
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
    await this.accounts.request(
      context,
      `/me/player/seek?${new URLSearchParams({ position_ms: String(positionMs), device_id: deviceId })}`,
      "PUT",
    );
    return this.readAfterCommand(context, deviceId);
  }
  async queue(
    context: ProviderContext,
    deviceId: string,
    trackId: string,
  ): Promise<ProviderPlaybackState> {
    await this.accounts.request(
      context,
      `/me/player/queue?${new URLSearchParams({ uri: `spotify:track:${trackId}`, device_id: deviceId })}`,
      "POST",
    );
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

  private target(action: string, deviceId: string): string {
    return `/me/player/${action}?${new URLSearchParams({ device_id: deviceId })}`;
  }
  private track(track: SpotifyTrack): ProviderTrack {
    return {
      providerTrackId: track.id,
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
