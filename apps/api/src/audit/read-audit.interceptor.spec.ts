import type { CallHandler, ExecutionContext } from "@nestjs/common";
import { firstValueFrom, of, throwError } from "rxjs";

import { AUDIT_ACTIONS } from "./audit-actions";
import { auditActionForRequest, isAuditedRead } from "./audit-route-catalog";
import type { AuditService } from "./audit.service";
import { ReadAuditInterceptor } from "./read-audit.interceptor";

function httpContext(request: Record<string, unknown>): ExecutionContext {
  return {
    getType: () => "http",
    switchToHttp: () => ({ getRequest: () => request }),
  } as unknown as ExecutionContext;
}

function request(
  overrides: Record<string, unknown> = {},
): Record<string, unknown> {
  const headers: Record<string, string> = {
    "x-installation-id": "installation-1",
    "x-client-platform": "android",
    "x-client-device": "Pixel 8 / Android 16",
    "x-client-app-version": "1.0.0+1",
  };
  return {
    method: "GET",
    path: "/v1/playlists/7f9c0f4e-2c39-4b3a-8a43-0e3f5a0d3c11",
    route: { path: "/v1/playlists/:id" },
    requestId: "request-1",
    ip: "127.0.0.1",
    socket: {},
    authPrincipal: { userId: "user-1", sessionId: "session-1" },
    header: (name: string): string | undefined => headers[name],
    ...overrides,
  };
}

describe("read audit", () => {
  let record: jest.Mock;
  let interceptor: ReadAuditInterceptor;

  beforeEach(() => {
    record = jest.fn().mockResolvedValue(undefined);
    interceptor = new ReadAuditInterceptor({
      record,
    } as unknown as AuditService);
  });

  it("records a successful authenticated read with client metadata and route template", async () => {
    const handler: CallHandler = { handle: () => of({ id: "playlist" }) };
    const body = await firstValueFrom(
      interceptor.intercept(httpContext(request()), handler),
    );

    expect(body).toEqual({ id: "playlist" });
    expect(record).toHaveBeenCalledWith(
      expect.objectContaining({
        actorUserId: "user-1",
        action: AUDIT_ACTIONS.ApiRead,
        outcome: "success",
        client: expect.objectContaining({
          platform: "android",
          device: "Pixel 8 / Android 16",
          appVersion: "1.0.0+1",
        }) as unknown,
        metadata: { route: "/v1/playlists/:id" },
      }),
    );
  });

  it("skips anonymous requests, health probes, and mutations", async () => {
    const handler: CallHandler = { handle: () => of(null) };
    for (const overrides of [
      { authPrincipal: undefined },
      { path: "/v1/health/ready", route: { path: "/v1/health/ready" } },
      { method: "POST" },
    ]) {
      await firstValueFrom(
        interceptor.intercept(httpContext(request(overrides)), handler),
      );
    }
    expect(record).not.toHaveBeenCalled();
  });

  it("leaves failed reads to the exception filter", async () => {
    const handler: CallHandler = {
      handle: () => throwError(() => new Error("not found")),
    };
    await expect(
      firstValueFrom(interceptor.intercept(httpContext(request()), handler)),
    ).rejects.toThrow("not found");
    expect(record).not.toHaveBeenCalled();
  });

  it("maps failed reads and telemetry batches to audit actions", () => {
    expect(isAuditedRead("GET", "/v1/playlists")).toBe(true);
    expect(isAuditedRead("GET", "/v1/health")).toBe(false);
    expect(isAuditedRead("GET", "/v1/healthcheck")).toBe(true);
    expect(isAuditedRead("GET", "/docs")).toBe(false);
    expect(auditActionForRequest("GET", "/v1/control/grants")).toBe(
      AUDIT_ACTIONS.ApiRead,
    );
    expect(auditActionForRequest("POST", "/v1/telemetry/events")).toBe(
      AUDIT_ACTIONS.ClientTelemetry,
    );
    expect(auditActionForRequest("PUT", "/v1/playlists")).toBeNull();
  });
});
