import {
  CanActivate,
  ExecutionContext,
  Injectable,
  UnauthorizedException,
} from "@nestjs/common";
import { Reflector } from "@nestjs/core";
import { InjectRepository } from "@nestjs/typeorm";
import type { Request } from "express";
import type { Repository } from "typeorm";

import { ACCESS_TOKEN_TYPE, AccountStatus } from "../auth.constants";
import { AuthSessionEntity } from "../entities/auth-session.entity";
import { UserEntity } from "../entities/user.entity";
import { AccessTokenService } from "../services/access-token.service";
import type { AuthenticatedRequest } from "./auth-principal";
import { IS_OPTIONAL_AUTH_ROUTE, IS_PUBLIC_ROUTE } from "./public.decorator";

@Injectable()
export class AccessTokenGuard implements CanActivate {
  constructor(
    private readonly reflector: Reflector,
    private readonly accessTokens: AccessTokenService,
    @InjectRepository(AuthSessionEntity)
    private readonly sessions: Repository<AuthSessionEntity>,
    @InjectRepository(UserEntity)
    private readonly users: Repository<UserEntity>,
  ) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const isPublic = this.reflector.getAllAndOverride<boolean>(
      IS_PUBLIC_ROUTE,
      [context.getHandler(), context.getClass()],
    );
    if (isPublic) return true;

    const request = context.switchToHttp().getRequest<AuthenticatedRequest>();
    const token = this.readBearerToken(request);
    if (!token) {
      const isOptional = this.reflector.getAllAndOverride<boolean>(
        IS_OPTIONAL_AUTH_ROUTE,
        [context.getHandler(), context.getClass()],
      );
      if (isOptional && request.header("authorization") === undefined) {
        return true;
      }
      throw this.unauthorized();
    }

    let claims: Awaited<ReturnType<AccessTokenService["verify"]>>;
    try {
      claims = await this.accessTokens.verify(token);
    } catch {
      throw this.unauthorized();
    }
    if (claims.typ !== ACCESS_TOKEN_TYPE || claims.email_verified !== true) {
      throw this.unauthorized();
    }
    // Lookup failures (for example a PostgreSQL outage) must surface as server errors,
    // never as 401: clients sign the user out on 401, so an outage would otherwise
    // end every session.
    const [session, user] = await Promise.all([
      this.sessions.findOneBy({ id: claims.sid, userId: claims.sub }),
      this.users.findOneBy({ id: claims.sub }),
    ]);
    const now = new Date();
    if (
      !session ||
      !user ||
      session.revokedAt ||
      session.expiresAt <= now ||
      user.status !== AccountStatus.Active ||
      !user.emailVerifiedAt
    ) {
      throw this.unauthorized();
    }
    request.authPrincipal = {
      userId: user.id,
      sessionId: session.id,
      authenticatedAt: session.authenticatedAt,
    };
    return true;
  }

  private readBearerToken(request: Request): string | null {
    const authorization = request.header("authorization");
    const [scheme, token, extra] = authorization?.split(" ") ?? [];
    return scheme?.toLowerCase() === "bearer" && token && !extra ? token : null;
  }

  private unauthorized(): UnauthorizedException {
    return new UnauthorizedException({
      code: "INVALID_ACCESS_TOKEN",
      message: "Authentication is required.",
    });
  }
}
