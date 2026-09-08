import type { ConfigService } from "@nestjs/config";

import { OpaqueTokenService } from "./opaque-token.service";

describe("OpaqueTokenService", () => {
  const config = {
    getOrThrow: (key: string): string => `${key}-`.padEnd(48, "x"),
  } as ConfigService;
  const service = new OpaqueTokenService(config);

  it("issues parseable high-entropy tokens and stores only a hash", () => {
    const issued = service.issueAction(60);

    expect(service.parseId(issued.raw)).toBe(issued.id);
    expect(issued.hash).toMatch(/^[a-f0-9]{64}$/);
    expect(issued.hash).not.toContain(issued.raw);
    expect(service.matchesAction(issued.raw, issued.hash)).toBe(true);
    expect(service.matchesAction(`${issued.raw}x`, issued.hash)).toBe(false);
  });

  it("rejects malformed tokens", () => {
    expect(service.parseId("not-a-token")).toBeNull();
  });
});
