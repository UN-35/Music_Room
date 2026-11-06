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
  device?: { id: string };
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
      ...(playback.item?.type === "track" &&
      playback.item.name &&
      playback.item.artists
        ? { track: this.track(playback.item) }
        : {}),
    };
  }
  async playTrack(
    context: ProviderContext,
    deviceId: string,
    trackId: string,
  ): Promise<ProviderPlaybackState> {
    await this.accounts.request(context, this.target("play", deviceId), "PUT", {
      uris: [`spotify:track:${trackId}`],
    });
    return {
      ...this.state(context, deviceId, "playing"),
      providerTrackId: trackId,
    };
  }
  async pause(
    context: ProviderContext,
    deviceId: string,
  ): Promise<ProviderPlaybackState> {
    const previous = await this.getPlaybackState(context, deviceId);
    await this.accounts.request(context, this.target("pause", deviceId), "PUT");
    return { ...previous, status: "paused" };
  }
  async resume(
    context: ProviderContext,
    deviceId: string,
  ): Promise<ProviderPlaybackState> {
    const previous = await this.getPlaybackState(context, deviceId);
    await this.accounts.request(context, this.target("play", deviceId), "PUT");
    return { ...previous, status: "playing" };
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
    return this.getPlaybackState(context, deviceId);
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
    return this.getPlaybackState(context, deviceId);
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
    return this.getPlaybackState(context, deviceId);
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
    return this.getPlaybackState(context, deviceId);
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
    return this.getPlaybackState(context, deviceId);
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
    return this.getPlaybackState(context, deviceId);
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
    return this.getPlaybackState(context, deviceId);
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
