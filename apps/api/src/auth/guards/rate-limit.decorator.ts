import { SetMetadata } from "@nestjs/common";

export type RateLimitClass = "moderate" | "read";
export const RATE_LIMIT_CLASS = "music-room:rate-limit-class";

export const RateLimited = (policy: RateLimitClass): MethodDecorator =>
  SetMetadata(RATE_LIMIT_CLASS, policy);
