export const CONTROL_PERMISSIONS = [
  "play",
  "pause",
  "resume",
  "stop",
  "next",
  "previous",
  "shuffle",
  "repeat",
  "volume",
  "seek",
  "queue",
] as const;

export type ControlPermission = (typeof CONTROL_PERMISSIONS)[number];
export type ControlCommandType = ControlPermission;
export type ControlCommandStatus =
  "pending" | "processing" | "succeeded" | "failed";

export interface ControlRequestContext {
  installationId: string;
  platform: string;
  device: string;
  appVersion: string;
  requestId: string;
  ipHash: string;
}

export const CONTROL_LEASE_MS = 15_000;
export const CONTROL_POLL_MS = 500;
export const CONTROL_BATCH_SIZE = 25;
