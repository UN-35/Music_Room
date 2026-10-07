import { Injectable } from "@nestjs/common";
import {
  MusicProvider,
  ProviderDevice,
  ProviderError,
  ProviderPlaybackState,
  ProviderContext,
  ProviderTrack,
} from "./provider.types";

const TRACKS: ProviderTrack[] = [
  {
    providerTrackId: "demo-track-blue-hour",
    title: "Blue Hour",
    artists: ["The Paper Moons"],
    durationMs: 214000,
    explicit: false,
  },
  {
    providerTrackId: "demo-track-static-gardens",
    title: "Static Gardens",
    artists: ["Northbound Signals"],
    durationMs: 248000,
    explicit: false,
  },
  {
    providerTrackId: "demo-track-signal-fire",
    title: "Signal Fire",
    artists: ["The Paper Moons", "Mira Vale"],
    durationMs: 191000,
    explicit: false,
  },
  {
    providerTrackId: "demo-track-night-operator",
    title: "Night Operator",
    artists: ["Mira Vale"],
    durationMs: 276000,
    explicit: false,
  },
];

const DEVICES: ProviderDevice[] = [
  {
    providerDeviceId: "demo-device-living-room",
    name: "Demo Living Room",
    type: "speaker",
    isAvailable: true,
    canPlay: true,
  },
  {
    providerDeviceId: "demo-device-headphones",
    name: "Demo Headphones",
    type: "headphones",
    isAvailable: true,
    canPlay: true,
  },
];

type Failure =
  | "unavailable"
  | "authentication_required"
  | "rate_limited"
  | "timeout"
  | "device_unavailable"
  | "unsupported";

export interface DemoProviderExecution {
  connectionId: string;
  providerDeviceId: string;
  command: "play" | "pause" | "resume" | "stop" | "next";
}

@Injectable()
export class DemoProvider implements MusicProvider {
  readonly type = "demo" as const;
  readonly capabilities = {
    search: true,
    deviceDiscovery: true,
    playback: true,
    pause: true,
    resume: true,
    skip: true,
  } as const;
  private failure: Failure | null = null;
  private readonly states = new Map<string, ProviderPlaybackState>();
  private readonly executions: DemoProviderExecution[] = [];
  private commandHook:
    ((execution: DemoProviderExecution) => Promise<void>) | undefined;

  setFailure(failure: Failure | null): void {
    this.failure = failure;
  }

  setCommandHook(
    hook?: (execution: DemoProviderExecution) => Promise<void>,
  ): void {
    this.commandHook = hook;
  }

  executionHistory(): DemoProviderExecution[] {
    return this.executions.map((execution) => ({ ...execution }));
  }

  resetTestState(): void {
    this.failure = null;
    this.commandHook = undefined;
    this.executions.length = 0;
    this.states.clear();
  }

  async searchTracks(query: string): Promise<ProviderTrack[]> {
    await Promise.resolve();
    this.checkFailure();
    const term = query.trim().toLocaleLowerCase();
    return TRACKS.filter((track) =>
      `${track.title} ${track.artists.join(" ")}`
        .toLocaleLowerCase()
        .includes(term),
    ).map((track) => ({ ...track, artists: [...track.artists] }));
  }

  async resolveTrack(providerTrackId: string): Promise<ProviderTrack> {
    await Promise.resolve();
    this.checkFailure();
    const track = TRACKS.find(
      (candidate) => candidate.providerTrackId === providerTrackId,
    );
    if (!track) throw new ProviderError("unavailable", "Demo track not found.");
    return { ...track, artists: [...track.artists] };
  }

  async listPlaybackDevices(
    context: ProviderContext,
  ): Promise<ProviderDevice[]> {
    await Promise.resolve();
    this.checkContext(context);
    this.checkFailure();
    return DEVICES.map((device) => ({ ...device }));
  }

  async getPlaybackState(
    context: ProviderContext,
    providerDeviceId: string,
  ): Promise<ProviderPlaybackState> {
    await Promise.resolve();
    this.checkDevice(context, providerDeviceId);
    return this.state(context, providerDeviceId);
  }

  async playTrack(
    context: ProviderContext,
    providerDeviceId: string,
    providerTrackId: string,
  ): Promise<ProviderPlaybackState> {
    this.checkDevice(context, providerDeviceId);
    await this.resolveTrack(providerTrackId);
    await this.beforeCommand(context, providerDeviceId, "play");
    const state = this.state(context, providerDeviceId);
    state.status = "playing";
    state.providerTrackId = providerTrackId;
    state.positionMs = 0;
    return { ...state };
  }

  async pause(
    context: ProviderContext,
    providerDeviceId: string,
  ): Promise<ProviderPlaybackState> {
    await Promise.resolve();
    this.checkDevice(context, providerDeviceId);
    await this.beforeCommand(context, providerDeviceId, "pause");
    const state = this.state(context, providerDeviceId);
    state.status = "paused";
    return { ...state };
  }

  async resume(
    context: ProviderContext,
    providerDeviceId: string,
  ): Promise<ProviderPlaybackState> {
    await Promise.resolve();
    this.checkDevice(context, providerDeviceId);
    await this.beforeCommand(context, providerDeviceId, "resume");
    const state = this.state(context, providerDeviceId);
    state.status = state.providerTrackId ? "playing" : "stopped";
    return { ...state };
  }

  async stop(
    context: ProviderContext,
    providerDeviceId: string,
  ): Promise<ProviderPlaybackState> {
    await Promise.resolve();
    this.checkDevice(context, providerDeviceId);
    await this.beforeCommand(context, providerDeviceId, "stop");
    const state = this.state(context, providerDeviceId);
    state.status = "stopped";
    state.positionMs = 0;
    return { ...state };
  }

  async next(
    context: ProviderContext,
    providerDeviceId: string,
  ): Promise<ProviderPlaybackState> {
    await Promise.resolve();
    this.checkDevice(context, providerDeviceId);
    await this.beforeCommand(context, providerDeviceId, "next");
    const state = this.state(context, providerDeviceId);
    const index = TRACKS.findIndex(
      (track) => track.providerTrackId === state.providerTrackId,
    );
    const next = TRACKS[(index + 1) % TRACKS.length]!;
    state.providerTrackId = next.providerTrackId;
    state.positionMs = 0;
    state.status = "playing";
    return { ...state };
  }

  private state(
    context: ProviderContext,
    providerDeviceId: string,
  ): ProviderPlaybackState {
    const key = `${context.connectionId}:${providerDeviceId}`;
    const existing = this.states.get(key);
    if (existing) return existing;
    const created: ProviderPlaybackState = {
      connectionId: context.connectionId,
      providerDeviceId,
      status: "stopped",
      providerTrackId: null,
      positionMs: 0,
    };
    this.states.set(key, created);
    return created;
  }

  private async beforeCommand(
    context: ProviderContext,
    providerDeviceId: string,
    command: DemoProviderExecution["command"],
  ): Promise<void> {
    const execution = {
      connectionId: context.connectionId,
      providerDeviceId,
      command,
    };
    this.executions.push(execution);
    await this.commandHook?.({ ...execution });
  }

  private checkFailure(): void {
    if (this.failure)
      throw new ProviderError(
        this.failure,
        "Demo provider failure.",
        this.failure === "rate_limited" ? 1 : undefined,
      );
  }

  private checkContext(context: ProviderContext): void {
    if (context.provider !== this.type)
      throw new ProviderError(
        "unsupported",
        "Provider context does not match DemoProvider.",
      );
  }

  private checkDevice(
    context: ProviderContext,
    providerDeviceId: string,
  ): void {
    this.checkContext(context);
    this.checkFailure();
    const device = DEVICES.find(
      (candidate) => candidate.providerDeviceId === providerDeviceId,
    );
    if (!device)
      throw new ProviderError(
        "device_unavailable",
        "Playback device unavailable.",
      );
  }
}
