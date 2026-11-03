import { UnauthorizedException, type ExecutionContext } from "@nestjs/common";
import type { Reflector } from "@nestjs/core";
import type { Repository } from "typeorm";

import { ACCESS_TOKEN_TYPE, AccountStatus } from "../auth.constants";
import type { AuthSessionEntity } from "../entities/auth-session.entity";
import type { UserEntity } from "../entities/user.entity";
import type { AccessTokenService } from "../services/access-token.service";
import { AccessTokenGuard } from "./access-token.guard";

function context(authorization?: string): ExecutionContext {
  const request = {
    header: (name: string): string | undefined =>
      name === "authorization" ? authorization : undefined,
  };
  return {
    getHandler: () => undefined,
    getClass: () => undefined,
    switchToHttp: () => ({ getRequest: () => request }),
  } as unknown as ExecutionContext;
}

function guard(options: {
  verify?: () => Promise<unknown>;
  lookup?: () => Promise<unknown>;
}): AccessTokenGuard {
  const reflector = { getAllAndOverride: () => false } as unknown as Reflector;
  const tokens = {
    verify:
      options.verify ??
      ((): Promise<unknown> =>
        Promise.resolve({
          typ: ACCESS_TOKEN_TYPE,
          email_verified: true,
          sub: "user-1",
          sid: "session-1",
        })),
  } as unknown as AccessTokenService;
  const lookup =
    options.lookup ??
    ((): Promise<unknown> =>
      Promise.resolve({
        id: "user-1",
        status: AccountStatus.Active,
        emailVerifiedAt: new Date(),
        revokedAt: null,
        expiresAt: new Date(Date.now() + 60_000),
        authenticatedAt: new Date(),
      }));
  const repository = { findOneBy: lookup };
  return new AccessTokenGuard(
    reflector,
    tokens,
    repository as unknown as Repository<AuthSessionEntity>,
    repository as unknown as Repository<UserEntity>,
  );
}

describe("AccessTokenGuard", () => {
  it("accepts a valid token for a live session", async () => {
    await expect(guard({}).canActivate(context("Bearer token"))).resolves.toBe(
      true,
    );
  });

  it("rejects missing, malformed, and invalid tokens with 401", async () => {
    await expect(guard({}).canActivate(context())).rejects.toBeInstanceOf(
      UnauthorizedException,
    );
    await expect(
      guard({}).canActivate(context("Token abc")),
    ).rejects.toBeInstanceOf(UnauthorizedException);
    await expect(
      guard({
        verify: () => Promise.reject(new Error("invalid signature")),
      }).canActivate(context("Bearer forged")),
    ).rejects.toBeInstanceOf(UnauthorizedException);
  });

  it("rejects a revoked session with 401", async () => {
    await expect(
      guard({
        lookup: () =>
          Promise.resolve({
            id: "user-1",
            status: AccountStatus.Active,
            emailVerifiedAt: new Date(),
            revokedAt: new Date(),
            expiresAt: new Date(Date.now() + 60_000),
          }),
      }).canActivate(context("Bearer token")),
    ).rejects.toBeInstanceOf(UnauthorizedException);
  });

  it("surfaces a database outage as a server error, never as 401", async () => {
    const outage = new Error("connect ECONNREFUSED 127.0.0.1:5432");
    const result = guard({
      lookup: () => Promise.reject(outage),
    }).canActivate(context("Bearer token"));
    await expect(result).rejects.toBe(outage);
    await expect(result).rejects.not.toBeInstanceOf(UnauthorizedException);
  });
});
