import {
  createHmac,
  randomBytes,
  randomUUID,
  timingSafeEqual,
} from "node:crypto";

import { Injectable } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";

export interface IssuedOpaqueToken {
  id: string;
  raw: string;
  hash: string;
  expiresAt: Date;
}

@Injectable()
export class OpaqueTokenService {
  private readonly actionPepper: string;
  private readonly refreshPepper: string;

  constructor(config: ConfigService) {
    this.actionPepper = config.getOrThrow<string>("ACTION_TOKEN_PEPPER");
    this.refreshPepper = config.getOrThrow<string>("REFRESH_TOKEN_PEPPER");
  }

  issueAction(ttlSeconds: number): IssuedOpaqueToken {
    return this.issue(this.actionPepper, ttlSeconds);
  }

  issueRefresh(ttlSeconds: number): IssuedOpaqueToken {
    return this.issue(this.refreshPepper, ttlSeconds);
  }

  parseId(raw: string): string | null {
    const [id, secret, extra] = raw.split(".");
    if (
      extra !== undefined ||
      !id ||
      !secret ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
        id,
      ) ||
      secret.length < 40
    ) {
      return null;
    }
    return id;
  }

  matchesAction(raw: string, expectedHash: string): boolean {
    return this.matches(this.actionPepper, raw, expectedHash);
  }

  matchesRefresh(raw: string, expectedHash: string): boolean {
    return this.matches(this.refreshPepper, raw, expectedHash);
  }

  private issue(pepper: string, ttlSeconds: number): IssuedOpaqueToken {
    const id = randomUUID();
    const raw = `${id}.${randomBytes(32).toString("base64url")}`;
    return {
      id,
      raw,
      hash: this.hash(pepper, raw),
      expiresAt: new Date(Date.now() + ttlSeconds * 1_000),
    };
  }

  private matches(pepper: string, raw: string, expectedHash: string): boolean {
    const actual = Buffer.from(this.hash(pepper, raw), "hex");
    const expected = Buffer.from(expectedHash, "hex");
    return (
      actual.length === expected.length && timingSafeEqual(actual, expected)
    );
  }

  private hash(pepper: string, raw: string): string {
    return createHmac("sha256", pepper).update(raw).digest("hex");
  }
}
