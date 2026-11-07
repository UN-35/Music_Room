export type ProviderType = "demo" | "spotify";
export type PlaybackStatus = "playing" | "paused" | "stopped";

export interface ProviderTrack {
  providerTrackId: string;
  title: string;
  artists: string[];
  durationMs: number | null;
  explicit: boolean | null;
}

export interface ProviderDevice {
  providerDeviceId: string;
  name: string;
  type: string;
  isAvailable: boolean;
  canPlay: boolean;
}

export interface ProviderPlaybackState {
  connectionId: string;
  providerDeviceId: string;
  status: PlaybackStatus;
  providerTrackId: string | null;
  linkedFromProviderTrackId?: string;
  playbackContextUri?: string;
  positionMs: number;
  stateUnavailable?: boolean;
  track?: ProviderTrack;
  volumePercent?: number;
  shuffleEnabled?: boolean;
  repeatMode?: "off" | "track" | "context";
}

export interface ProviderContext {
  readonly connectionId: string;
  readonly userId: string;
  readonly provider: ProviderType;
  readonly providerSubject: string | null;
  readonly scopes: readonly string[];
  readonly loadCredentials: () => Promise<ProviderCredentials | null>;
}

export interface ProviderCredentials {
  readonly accessToken: string | null;
  readonly refreshToken: string | null;
}

export interface ProviderCapabilities {
  search: boolean;
  deviceDiscovery: boolean;
  playback: boolean;
  pause: boolean;
  resume: boolean;
  skip: boolean;
}

export type ProviderFailureCode =
  | "unavailable"
  | "authentication_required"
  | "rate_limited"
  | "timeout"
  | "unsupported"
  | "playback_not_started"
  | "queue_partially_added"
  | "playback_forbidden"
  | "device_unavailable";

export class ProviderError extends Error {
  constructor(
    readonly code: ProviderFailureCode,
    message: string,
    readonly retryAfterSeconds?: number,
  ) {
    super(message);
    this.name = "ProviderError";
  }
}

export interface MusicProvider {
  readonly type: ProviderType;
  readonly capabilities: ProviderCapabilities;
  searchTracks(
    query: string,
    context?: ProviderContext,
  ): Promise<ProviderTrack[]>;
  resolveTrack(
    providerTrackId: string,
    context?: ProviderContext,
  ): Promise<ProviderTrack>;
  listPlaybackDevices(context: ProviderContext): Promise<ProviderDevice[]>;
  getQueue?(context: ProviderContext): Promise<ProviderTrack[]>;
  getPlaybackState(
    context: ProviderContext,
    providerDeviceId: string,
  ): Promise<ProviderPlaybackState>;
  playTracks?(
    context: ProviderContext,
    providerDeviceId: string,
    providerTrackIds: string[],
  ): Promise<ProviderPlaybackState>;
  playTrack(
    context: ProviderContext,
    providerDeviceId: string,
    providerTrackId: string,
    nextProviderTrackId?: string,
  ): Promise<ProviderPlaybackState>;
  pause(
    context: ProviderContext,
    providerDeviceId: string,
  ): Promise<ProviderPlaybackState>;
  resume(
    context: ProviderContext,
    providerDeviceId: string,
  ): Promise<ProviderPlaybackState>;
  stop(
    context: ProviderContext,
    providerDeviceId: string,
  ): Promise<ProviderPlaybackState>;
  next(
    context: ProviderContext,
    providerDeviceId: string,
  ): Promise<ProviderPlaybackState>;
  previous?(
    context: ProviderContext,
    providerDeviceId: string,
  ): Promise<ProviderPlaybackState>;
  setShuffle?(
    context: ProviderContext,
    providerDeviceId: string,
    enabled: boolean,
  ): Promise<ProviderPlaybackState>;
  setRepeat?(
    context: ProviderContext,
    providerDeviceId: string,
    mode: "off" | "track" | "context",
  ): Promise<ProviderPlaybackState>;
  setVolume?(
    context: ProviderContext,
    providerDeviceId: string,
    percent: number,
  ): Promise<ProviderPlaybackState>;
  seek?(
    context: ProviderContext,
    providerDeviceId: string,
    positionMs: number,
  ): Promise<ProviderPlaybackState>;
  queueTracks?(
    context: ProviderContext,
    providerDeviceId: string,
    providerTrackIds: string[],
  ): Promise<ProviderPlaybackState>;
  queue?(
    context: ProviderContext,
    providerDeviceId: string,
    providerTrackId: string,
  ): Promise<ProviderPlaybackState>;
}
