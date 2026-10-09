import type { NextFunction, Request, Response } from "express";

import type { RequestWithContext } from "../request/request-context";

export function bodyParserErrorMiddleware(
  error: unknown,
  request: Request,
  response: Response,
  next: NextFunction,
): void {
  if (!isBodyParserError(error)) {
    next(error);
    return;
  }
  const tooLarge = error.type === "entity.too.large";
  response.status(tooLarge ? 413 : 400).json({
    statusCode: tooLarge ? 413 : 400,
    code: tooLarge ? "PAYLOAD_TOO_LARGE" : "MALFORMED_JSON",
    message: tooLarge
      ? "Request body is too large."
      : "Request body is not valid JSON.",
    requestId: (request as RequestWithContext).requestId ?? "unavailable",
  });
}

function isBodyParserError(
  value: unknown,
): value is { type: "entity.parse.failed" | "entity.too.large" } {
  return (
    value instanceof Error &&
    "type" in value &&
    (value.type === "entity.parse.failed" || value.type === "entity.too.large")
  );
}
