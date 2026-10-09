import {
  ArgumentsHost,
  Catch,
  HttpException,
  HttpStatus,
  Logger,
  type ExceptionFilter,
} from "@nestjs/common";
import type { Response } from "express";

import type { RequestWithContext } from "../request/request-context";
import { auditActionForRequest } from "../../audit/audit-route-catalog";
import type { AuditService } from "../../audit/audit.service";
import { extractClientMetadata } from "../request/client-metadata";
import type { ClientMetadata } from "../request/client-metadata";
import type { AuthenticatedRequest } from "../../auth/guards/auth-principal";

export interface ApiFieldError {
  field: string;
  code: string;
  message: string;
}

export interface ApiErrorBody {
  statusCode: number;
  code: string;
  message: string;
  requestId: string;
  fieldErrors?: ApiFieldError[];
}

interface ExceptionPayload {
  code?: unknown;
  message?: unknown;
  fieldErrors?: unknown;
  retryAfterSeconds?: unknown;
}

const STATUS_CODES: Record<number, string> = {
  400: "BAD_REQUEST",
  401: "UNAUTHORIZED",
  403: "FORBIDDEN",
  404: "NOT_FOUND",
  409: "CONFLICT",
  413: "PAYLOAD_TOO_LARGE",
  429: "RATE_LIMITED",
};

@Catch()
export class ApiExceptionFilter implements ExceptionFilter {
  private readonly logger = new Logger(ApiExceptionFilter.name);

  constructor(private readonly audit?: AuditService) {}

  async catch(exception: unknown, host: ArgumentsHost): Promise<void> {
    const http = host.switchToHttp();
    const request = http.getRequest<RequestWithContext>();
    const response = http.getResponse<Response>();
    const requestId = request.requestId ?? "unavailable";
    const { status, payload } = this.describe(exception);

    if (status === 500) {
      const type =
        exception instanceof Error ? exception.name : typeof exception;
      this.logger.error(
        `Unexpected request failure requestId=${requestId} type=${type}`,
      );
    }

    if (status === 429 && typeof payload.retryAfterSeconds === "number") {
      response.setHeader("retry-after", Math.max(1, payload.retryAfterSeconds));
    }

    const body: ApiErrorBody = {
      statusCode: status,
      code:
        typeof payload.code === "string"
          ? payload.code
          : (STATUS_CODES[status] ?? "INTERNAL_ERROR"),
      message: this.publicMessage(status, payload.message),
      requestId,
    };
    if (this.isFieldErrors(payload.fieldErrors)) {
      body.fieldErrors = payload.fieldErrors;
    }
    await this.auditFailure(request, status, body.code);
    response.status(status).json(body);
  }

  private async auditFailure(
    request: RequestWithContext,
    status: number,
    errorCode: string,
  ): Promise<void> {
    const action = auditActionForRequest(
      request.method,
      request.path,
      request.body,
    );
    if (!action || !this.audit) return;
    try {
      const authenticated = request as AuthenticatedRequest;
      await this.audit.record({
        actorUserId: authenticated.authPrincipal?.userId ?? null,
        action,
        outcome: status >= 500 ? "failed" : "denied",
        client: this.auditClient(request),
        metadata: { errorCode, statusCode: status },
      });
    } catch (auditError: unknown) {
      const type =
        auditError instanceof Error ? auditError.name : typeof auditError;
      this.logger.error(
        `Audit failure requestId=${request.requestId ?? "unavailable"} type=${type}`,
      );
    }
  }

  private auditClient(request: RequestWithContext): ClientMetadata {
    try {
      return extractClientMetadata(request);
    } catch {
      return {
        installationId: "invalid-metadata",
        platform: "unknown",
        device: "unknown",
        appVersion: "unknown",
        requestId: request.requestId ?? "unavailable",
        ipAddress: request.ip || request.socket.remoteAddress || "unknown",
      };
    }
  }

  private describe(exception: unknown): {
    status: number;
    payload: ExceptionPayload;
  } {
    if (exception instanceof HttpException) {
      return {
        status: exception.getStatus(),
        payload: this.payload(exception.getResponse()),
      };
    }
    if (this.isBodyParserError(exception)) {
      return {
        status:
          exception.type === "entity.too.large"
            ? HttpStatus.PAYLOAD_TOO_LARGE
            : HttpStatus.BAD_REQUEST,
        payload: {
          code:
            exception.type === "entity.too.large"
              ? "PAYLOAD_TOO_LARGE"
              : "MALFORMED_JSON",
          message:
            exception.type === "entity.too.large"
              ? "Request body is too large."
              : "Request body is not valid JSON.",
        },
      };
    }
    return {
      status: HttpStatus.INTERNAL_SERVER_ERROR,
      payload: {
        code: "INTERNAL_ERROR",
        message: "An unexpected error occurred.",
      },
    };
  }

  private payload(value: string | object): ExceptionPayload {
    if (typeof value === "string") return { message: value };
    return value;
  }

  private publicMessage(status: number, message: unknown): string {
    if (status === 500) {
      return "An unexpected error occurred.";
    }
    if (typeof message === "string") return message;
    return status === 400
      ? "Request validation failed."
      : "The request could not be completed.";
  }

  private isFieldErrors(value: unknown): value is ApiFieldError[] {
    return (
      Array.isArray(value) &&
      value.every(
        (item) =>
          typeof item === "object" &&
          item !== null &&
          typeof (item as ApiFieldError).field === "string" &&
          typeof (item as ApiFieldError).code === "string" &&
          typeof (item as ApiFieldError).message === "string",
      )
    );
  }

  private isBodyParserError(
    value: unknown,
  ): value is { type: "entity.parse.failed" | "entity.too.large" } {
    return (
      value instanceof Error &&
      "type" in value &&
      (value.type === "entity.parse.failed" ||
        value.type === "entity.too.large")
    );
  }
}
