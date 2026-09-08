import { Injectable } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { JwtService } from "@nestjs/jwt";

import {
  ACCESS_TOKEN_AUDIENCE,
  ACCESS_TOKEN_ISSUER,
  ACCESS_TOKEN_TYPE,
} from "../auth.constants";

export interface AccessTokenClaims {
  sub: string;
  sid: string;
  typ: typeof ACCESS_TOKEN_TYPE;
  email_verified: boolean;
  iat: number;
  exp: number;
}

@Injectable()
export class AccessTokenService {
  private readonly secret: string;
  readonly ttlSeconds: number;

  constructor(
    config: ConfigService,
    private readonly jwt: JwtService,
  ) {
    this.secret = config.getOrThrow<string>("ACCESS_TOKEN_SIGNING_KEY");
    this.ttlSeconds = config.getOrThrow<number>("ACCESS_TOKEN_TTL_SECONDS");
  }

  sign(userId: string, sessionId: string): Promise<string> {
    return this.jwt.signAsync(
      {
        sub: userId,
        sid: sessionId,
        typ: ACCESS_TOKEN_TYPE,
        email_verified: true,
      },
      {
        secret: this.secret,
        algorithm: "HS256",
        issuer: ACCESS_TOKEN_ISSUER,
        audience: ACCESS_TOKEN_AUDIENCE,
        expiresIn: this.ttlSeconds,
      },
    );
  }

  verify(token: string): Promise<AccessTokenClaims> {
    return this.jwt.verifyAsync<AccessTokenClaims>(token, {
      secret: this.secret,
      algorithms: ["HS256"],
      issuer: ACCESS_TOKEN_ISSUER,
      audience: ACCESS_TOKEN_AUDIENCE,
    });
  }
}
