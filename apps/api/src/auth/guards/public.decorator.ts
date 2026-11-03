import { SetMetadata } from "@nestjs/common";

export const IS_PUBLIC_ROUTE = "isPublicRoute";
export const Public = (): MethodDecorator & ClassDecorator =>
  SetMetadata(IS_PUBLIC_ROUTE, true);

/**
 * Allows anonymous callers, but a supplied bearer token must still be valid so a
 * stale credential is never silently downgraded to an anonymous identity.
 */
export const IS_OPTIONAL_AUTH_ROUTE = "isOptionalAuthRoute";
export const OptionalAuth = (): MethodDecorator & ClassDecorator =>
  SetMetadata(IS_OPTIONAL_AUTH_ROUTE, true);
