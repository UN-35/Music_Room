import {
  BadRequestException,
  createParamDecorator,
  type ExecutionContext,
} from "@nestjs/common";
import type { Request } from "express";

import type { RequestWithContext } from "./request-context";

export interface ClientMetadata {
  installationId: string;
  platform: string;
  device: string;
  appVersion: string;
  requestId: string;
  ipAddress: string;
}

const SAFE_METADATA = /^[\p{L}\p{N} ._():/@+-]+$/u;

function header(request: Request, name: string, fallback: string): string {
  const value = request.header(name)?.trim();
  if (!value) return fallback;
  if (value.length > 160 || !SAFE_METADATA.test(value)) {
    throw new BadRequestException({
      code: "CLIENT_METADATA_INVALID",
      message: "Client metadata is invalid.",
    });
  }
  return value;
}

export function extractClientMetadata(request: Request): ClientMetadata {
  return {
    installationId: header(request, "x-installation-id", "api-unknown"),
    platform: header(request, "x-client-platform", "api"),
    device: header(request, "x-client-device", "unknown"),
    appVersion: header(request, "x-client-app-version", "unknown"),
    requestId:
      (request as RequestWithContext).requestId ??
      header(request, "x-request-id", "api-unknown"),
    ipAddress: request.ip || request.socket.remoteAddress || "unknown",
  };
}

export const ClientMetadataParameter = createParamDecorator(
  (_data: unknown, context: ExecutionContext): ClientMetadata =>
    extractClientMetadata(context.switchToHttp().getRequest<Request>()),
);
