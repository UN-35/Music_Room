import { randomUUID } from "node:crypto";

import { createParamDecorator, type ExecutionContext } from "@nestjs/common";
import type { Request } from "express";

export interface ClientMetadata {
  installationId: string;
  platform: string;
  device: string;
  appVersion: string;
  requestId: string;
  ipAddress: string;
}

function header(request: Request, name: string, fallback: string): string {
  const value = request.header(name)?.trim();
  return value && value.length <= 160 ? value : fallback;
}

export function extractClientMetadata(request: Request): ClientMetadata {
  return {
    installationId: header(request, "x-installation-id", "api-unknown"),
    platform: header(request, "x-client-platform", "api"),
    device: header(request, "x-client-device", "unknown"),
    appVersion: header(request, "x-client-app-version", "unknown"),
    requestId: header(request, "x-request-id", randomUUID()),
    ipAddress: request.ip || request.socket.remoteAddress || "unknown",
  };
}

export const ClientMetadataParameter = createParamDecorator(
  (_data: unknown, context: ExecutionContext): ClientMetadata =>
    extractClientMetadata(context.switchToHttp().getRequest<Request>()),
);
