import { BadRequestException } from "@nestjs/common";
import type { Request } from "express";

import { extractClientMetadata } from "./client-metadata";

function requestWith(headers: Record<string, string>): Request {
  return {
    header: (name: string) => headers[name.toLowerCase()],
    ip: "127.0.0.1",
    socket: { remoteAddress: "127.0.0.1" },
    requestId: "server-request-id",
  } as unknown as Request;
}

describe("client metadata", () => {
  it("accepts bounded first-party metadata and uses server request context", () => {
    expect(
      extractClientMetadata(
        requestWith({
          "x-installation-id": "installation-1",
          "x-client-platform": "web",
          "x-client-device": "Chrome 140",
          "x-client-app-version": "0.1.0",
          "x-request-id": "untrusted-request-id",
        }),
      ),
    ).toMatchObject({
      installationId: "installation-1",
      platform: "web",
      device: "Chrome 140",
      appVersion: "0.1.0",
      requestId: "server-request-id",
      ipAddress: "127.0.0.1",
    });
  });

  it("uses explicit sentinels when optional metadata is absent", () => {
    expect(extractClientMetadata(requestWith({}))).toMatchObject({
      installationId: "api-unknown",
      platform: "api",
      device: "unknown",
      appVersion: "unknown",
    });
  });

  it("rejects oversized and control-character metadata", () => {
    for (const value of ["x".repeat(161), "forged\nvalue"]) {
      expect(() =>
        extractClientMetadata(requestWith({ "x-client-device": value })),
      ).toThrow(BadRequestException);
    }
  });
});
