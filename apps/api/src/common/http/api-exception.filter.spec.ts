import {
  BadRequestException,
  ConflictException,
  HttpException,
  HttpStatus,
  type ArgumentsHost,
} from "@nestjs/common";
import type { Request, Response } from "express";

import type { AuditService } from "../../audit/audit.service";
import { ApiExceptionFilter } from "./api-exception.filter";

interface FilterHarness {
  host: ArgumentsHost;
  headers: Record<string, string | number>;
  result: () => { status: number; body: unknown };
}

function harness(
  options: {
    path?: string;
    method?: string;
    principal?: { userId: string; sessionId: string; authenticatedAt: Date };
  } = {},
): FilterHarness {
  const headers: Record<string, string | number> = {};
  let status = 0;
  let body: unknown;
  const request = {
    method: options.method ?? "POST",
    path: options.path ?? "/v1/auth/login",
    requestId: "request-under-test",
    authPrincipal: options.principal,
    ip: "127.0.0.1",
    socket: { remoteAddress: "127.0.0.1" },
    header: (name: string) =>
      ({
        "x-installation-id": "test-installation",
        "x-client-platform": "android",
        "x-client-device": "test-device",
        "x-client-app-version": "0.1.0-test",
      })[name.toLowerCase()],
  } as unknown as Request;
  const response = {
    setHeader: (name: string, value: string | number): void => {
      headers[name] = value;
    },
    status: (value: number): Response => {
      status = value;
      return response;
    },
    json: (value: unknown): Response => {
      body = value;
      return response;
    },
  } as unknown as Response;
  const host = {
    switchToHttp: () => ({
      getRequest: (): Request => request,
      getResponse: (): Response => response,
    }),
  } as unknown as ArgumentsHost;
  return {
    host,
    headers,
    result: (): { status: number; body: unknown } => ({ status, body }),
  };
}

describe("ApiExceptionFilter", () => {
  it("preserves domain codes and request correlation for 4xx/409", async () => {
    const test = harness();
    await new ApiExceptionFilter().catch(
      new ConflictException({
        code: "PLAYLIST_REVISION_CONFLICT",
        message: "Playlist revision is stale.",
      }),
      test.host,
    );
    expect(test.result()).toEqual({
      status: 409,
      body: {
        statusCode: 409,
        code: "PLAYLIST_REVISION_CONFLICT",
        message: "Playlist revision is stale.",
        requestId: "request-under-test",
      },
    });
  });

  it("returns deterministic validation field errors", async () => {
    const test = harness();
    await new ApiExceptionFilter().catch(
      new BadRequestException({
        code: "VALIDATION_FAILED",
        message: "Request validation failed.",
        fieldErrors: [
          {
            field: "email",
            code: "isEmail",
            message: "email must be an email",
          },
        ],
      }),
      test.host,
    );
    expect(test.result().body).toMatchObject({
      statusCode: 400,
      code: "VALIDATION_FAILED",
      fieldErrors: [{ field: "email", code: "isEmail" }],
    });
  });

  it("sets Retry-After for stable redacted 429 responses", async () => {
    const test = harness();
    await new ApiExceptionFilter().catch(
      new HttpException(
        {
          code: "RATE_LIMITED",
          message: "Too many attempts. Try again later.",
          retryAfterSeconds: 60,
          accessToken: "must-not-leak",
        },
        HttpStatus.TOO_MANY_REQUESTS,
      ),
      test.host,
    );
    expect(test.headers["retry-after"]).toBe(60);
    expect(test.result().body).toEqual({
      statusCode: 429,
      code: "RATE_LIMITED",
      message: "Too many attempts. Try again later.",
      requestId: "request-under-test",
    });
  });

  it("redacts unexpected exception details and audits only safe context", async () => {
    const auditRecord = jest.fn().mockResolvedValue(undefined);
    const audit = {
      record: auditRecord,
    } as unknown as AuditService;
    const test = harness({
      path: "/v1/control/devices/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/commands",
      principal: {
        userId: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
        sessionId: "cccccccc-cccc-4ccc-8ccc-cccccccccccc",
        authenticatedAt: new Date(),
      },
    });
    await new ApiExceptionFilter(audit).catch(
      new Error(
        "password=secret postgresql://admin:pw@db/internal /workspace/source.ts",
      ),
      test.host,
    );
    expect(test.result()).toEqual({
      status: 500,
      body: {
        statusCode: 500,
        code: "INTERNAL_ERROR",
        message: "An unexpected error occurred.",
        requestId: "request-under-test",
      },
    });
    expect(auditRecord).toHaveBeenCalledWith(
      expect.objectContaining({
        actorUserId: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
        outcome: "failed",
        metadata: { errorCode: "INTERNAL_ERROR", statusCode: 500 },
      }),
    );
    expect(JSON.stringify(auditRecord.mock.calls)).not.toContain("postgresql");
  });
});
