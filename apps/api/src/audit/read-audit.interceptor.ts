import {
  Injectable,
  type CallHandler,
  type ExecutionContext,
  type NestInterceptor,
} from "@nestjs/common";
import { from, mergeMap, type Observable } from "rxjs";

import type { AuthenticatedRequest } from "../auth/guards/auth-principal";
import { extractClientMetadata } from "../common/request/client-metadata";
import { AUDIT_ACTIONS } from "./audit-actions";
import { isAuditedRead } from "./audit-route-catalog";
import { AuditService } from "./audit.service";

/**
 * Records every successful authenticated read (subject V.6: every mobile action is
 * logged with platform, device, and application version). Failed reads are recorded by
 * the exception filter, because guard rejections never reach an interceptor.
 *
 * The route template (for example `/v1/playlists/:id`) is stored instead of the raw
 * path, and query strings are never stored, so search terms stay out of the log.
 */
@Injectable()
export class ReadAuditInterceptor implements NestInterceptor {
  constructor(private readonly audit: AuditService) {}

  intercept(context: ExecutionContext, next: CallHandler): Observable<unknown> {
    if (context.getType() !== "http") return next.handle();
    const request = context.switchToHttp().getRequest<AuthenticatedRequest>();
    const principal = request.authPrincipal;
    if (!principal || !isAuditedRead(request.method, request.path)) {
      return next.handle();
    }

    return next.handle().pipe(
      mergeMap((body: unknown) =>
        from(
          this.audit
            .record({
              actorUserId: principal.userId,
              action: AUDIT_ACTIONS.ApiRead,
              outcome: "success",
              client: extractClientMetadata(request),
              metadata: { route: routeTemplate(request) },
            })
            .then(() => body),
        ),
      ),
    );
  }
}

function routeTemplate(request: AuthenticatedRequest): string {
  const route = (request as unknown as { route?: { path?: unknown } }).route;
  return typeof route?.path === "string" ? route.path : "unknown";
}
