import { randomUUID } from "node:crypto";

import type { NextFunction, Request, Response } from "express";

const REQUEST_ID_PATTERN = /^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$/;

export interface RequestWithContext extends Request {
  requestId?: string;
}

export function validRequestId(value: string | undefined): string | null {
  const candidate = value?.trim();
  return candidate && REQUEST_ID_PATTERN.test(candidate) ? candidate : null;
}

export function requestContextMiddleware(
  request: RequestWithContext,
  response: Response,
  next: NextFunction,
): void {
  request.requestId =
    validRequestId(request.header("x-request-id")) ?? randomUUID();
  response.setHeader("x-request-id", request.requestId);
  next();
}
