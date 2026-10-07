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

import { AppModule } from "./app.module";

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
  configureApplication(app);
  return app;
}

export function configureApplication(app: INestApplication): void {
  app.enableShutdownHooks();
  // The Flutter web client sends authenticated requests from its dev origin.
  // Tokens are carried in headers, so credentialed browser cookies are not needed.
  app.enableCors({
    credentials: false,
    origin: true,
  });
  app.enableVersioning({
    type: VersioningType.URI,
    defaultVersion: "1",
  });
  app.useGlobalPipes(
    new ValidationPipe({
      forbidNonWhitelisted: true,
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
