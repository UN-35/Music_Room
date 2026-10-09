import fs from "node:fs";
import path from "node:path";

import {
  ValidationPipe,
  VersioningType,
  type INestApplication,
} from "@nestjs/common";
import { NestFactory } from "@nestjs/core";
import {
  DocumentBuilder,
  SwaggerModule,
  type OpenAPIObject,
} from "@nestjs/swagger";
import { ConfigService } from "@nestjs/config";
import { json, urlencoded, type Request, type Response } from "express";
import helmet from "helmet";

import { AppModule } from "./app.module";
import { ApiExceptionFilter } from "./common/http/api-exception.filter";
import { bodyParserErrorMiddleware } from "./common/http/body-parser-error.middleware";
import { validationException } from "./common/http/validation-errors";
import { SecureIoAdapter } from "./common/realtime/secure-io.adapter";
import { requestContextMiddleware } from "./common/request/request-context";
import { AuditService } from "./audit/audit.service";

interface ApplicationOptions {
  preview?: boolean;
}

function readPackageVersion(): string {
  const packagePath = path.resolve(__dirname, "../package.json");
  const metadata = JSON.parse(fs.readFileSync(packagePath, "utf8")) as unknown;

  if (
    typeof metadata !== "object" ||
    metadata === null ||
    !("version" in metadata) ||
    typeof metadata.version !== "string"
  ) {
    throw new Error("API package.json must contain a version");
  }

  return metadata.version;
}

const API_CONTRACT_VERSION = readPackageVersion();

export async function createApplication(
  options: ApplicationOptions = {},
): Promise<INestApplication> {
  const app = await NestFactory.create(
    AppModule,
    options.preview ? { logger: false, preview: true } : {},
  );
  configureApplication(app, options);
  return app;
}

export function configureApplication(
  app: INestApplication,
  options: ApplicationOptions = {},
): void {
  app.enableShutdownHooks();
  if (!options.preview) {
    const config = app.get(ConfigService);
    const environment = config.getOrThrow<string>("APP_ENV");
    const allowedOrigins = new Set(
      config.getOrThrow<string[]>("CORS_ALLOWED_ORIGINS"),
    );
    const bodyLimit = config.getOrThrow<number>("REQUEST_BODY_LIMIT_BYTES");
    const express = app.getHttpAdapter().getInstance() as {
      set(name: string, value: boolean | number): void;
    };

    express.set(
      "trust proxy",
      config.getOrThrow<number>("TRUST_PROXY_HOPS") || false,
    );
    app.use(requestContextMiddleware);
    app.use(
      helmet({
        contentSecurityPolicy: {
          directives: {
            defaultSrc: ["'self'"],
            baseUri: ["'self'"],
            frameAncestors: ["'none'"],
            imgSrc: ["'self'", "data:"],
            objectSrc: ["'none'"],
            scriptSrc: ["'self'", "'unsafe-inline'"],
            styleSrc: ["'self'", "'unsafe-inline'"],
          },
        },
        crossOriginEmbedderPolicy: false,
        referrerPolicy: { policy: "no-referrer" },
        strictTransportSecurity:
          environment === "production"
            ? { includeSubDomains: true, maxAge: 31_536_000 }
            : false,
      }),
    );
    app.use(json({ limit: bodyLimit, strict: true }));
    app.use(urlencoded({ extended: false, limit: bodyLimit }));
    app.use(bodyParserErrorMiddleware);
    app.use((request: Request, response: Response, next: () => void) => {
      if (request.path.startsWith("/v1/auth")) {
        response.setHeader("cache-control", "no-store");
        response.setHeader("pragma", "no-cache");
      }
      next();
    });
    app.enableCors({
      credentials: false,
      origin: (
        origin: string | undefined,
        callback: (error: Error | null, allow?: boolean) => void,
      ) => callback(null, !origin || allowedOrigins.has(origin)),
    });
    app.useWebSocketAdapter(new SecureIoAdapter(app, allowedOrigins));
    app.useGlobalFilters(new ApiExceptionFilter(app.get(AuditService)));
  }
  app.enableVersioning({
    type: VersioningType.URI,
    defaultVersion: "1",
  });
  app.useGlobalPipes(
    new ValidationPipe({
      forbidNonWhitelisted: true,
      exceptionFactory: validationException,
      forbidUnknownValues: true,
      transform: true,
      whitelist: true,
    }),
  );
}

export function createOpenApiDocument(app: INestApplication): OpenAPIObject {
  return SwaggerModule.createDocument(
    app,
    new DocumentBuilder()
      .setTitle("Music Room API")
      .setDescription(
        "Authoritative HTTP API for Music Room clients and integrations.",
      )
      .setVersion(API_CONTRACT_VERSION)
      .addServer("/")
      .build(),
  );
}

export function setupOpenApi(app: INestApplication): void {
  SwaggerModule.setup("docs", app, () => createOpenApiDocument(app), {
    jsonDocumentUrl: "openapi.json",
  });
}
