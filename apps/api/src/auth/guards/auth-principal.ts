import { createParamDecorator, type ExecutionContext } from "@nestjs/common";
import type { Request } from "express";

export interface AuthPrincipal {
  userId: string;
  sessionId: string;
  authenticatedAt: Date;
}

export interface AuthenticatedRequest extends Request {
  authPrincipal?: AuthPrincipal;
}

export const CurrentPrincipal = createParamDecorator(
  (_data: unknown, context: ExecutionContext): AuthPrincipal => {
    const request = context.switchToHttp().getRequest<AuthenticatedRequest>();
    if (!request.authPrincipal)
      throw new Error("Auth principal is unavailable");
    return request.authPrincipal;
  },
);
