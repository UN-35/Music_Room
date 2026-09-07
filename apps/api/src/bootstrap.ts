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

interface OpenApiMetadata {
  serverUrl: string;
  version: string;
}

export async function createApplication(
  options: ApplicationOptions = {},
): Promise<INestApplication> {
  const app = await NestFactory.create(
    AppModule,
    options.preview ? { logger: false, preview: true } : {},
  );
  app.enableShutdownHooks();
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
  return app;
}

export function createOpenApiDocument(
  app: INestApplication,
  metadata: OpenApiMetadata,
): OpenAPIObject {
  return SwaggerModule.createDocument(
    app,
    new DocumentBuilder()
      .setTitle("Music Room API")
      .setDescription(
        "Authoritative HTTP API for Music Room clients and integrations.",
      )
      .setVersion(metadata.version)
      .addServer(metadata.serverUrl)
      .build(),
  );
}

export function setupOpenApi(
  app: INestApplication,
  metadata: OpenApiMetadata,
): void {
  SwaggerModule.setup("docs", app, () => createOpenApiDocument(app, metadata), {
    jsonDocumentUrl: "openapi.json",
  });
}
