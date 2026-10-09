import { CanActivate, ExecutionContext, Injectable } from "@nestjs/common";
import { Reflector } from "@nestjs/core";

import type { AuthenticatedRequest } from "./auth-principal";
import { RATE_LIMIT_CLASS, type RateLimitClass } from "./rate-limit.decorator";
import { RateLimitService } from "../services/rate-limit.service";

@Injectable()
export class RateLimitPolicyGuard implements CanActivate {
  constructor(
    private readonly reflector: Reflector,
    private readonly rateLimits: RateLimitService,
  ) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    let policy = this.reflector.getAllAndOverride<RateLimitClass>(
      RATE_LIMIT_CLASS,
      [context.getHandler(), context.getClass()],
    );
    if (context.getType() !== "http") return true;

    const request = context.switchToHttp().getRequest<AuthenticatedRequest>();
    if (!policy) {
      if (
        request.path.startsWith("/v1/auth") ||
        request.path.startsWith("/v1/health")
      ) {
        return true;
      }
      policy = request.method === "GET" ? "read" : "moderate";
    }
    const actor = request.authPrincipal?.userId ?? "anonymous";
    const address = request.ip || request.socket.remoteAddress || "unknown";
    const route = (request as unknown as { route?: unknown }).route;
    const routePath =
      typeof route === "object" &&
      route !== null &&
      "path" in route &&
      typeof route.path === "string"
        ? route.path
        : request.path;
    await this.rateLimits.consumePolicy({
      policy,
      scope: `${request.method}:${routePath}`,
      subject: `${actor}:${address}`,
    });
    return true;
  }
}
