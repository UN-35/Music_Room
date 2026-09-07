import fs from "node:fs/promises";
import path from "node:path";

import dotenv from "dotenv";
import YAML from "yaml";

import { createApplication, createOpenApiDocument } from "./bootstrap";
import { validateEnvironment } from "./config/environment";

async function generateOpenApi(): Promise<void> {
  dotenv.config({
    path: process.env.ENV_FILE ?? path.resolve(process.cwd(), "../../.env"),
    quiet: true,
  });
  const environment = validateEnvironment(process.env);
  const app = await createApplication({ preview: true });

  try {
    const content = YAML.stringify(
      createOpenApiDocument(app, {
        serverUrl: environment.API_PUBLIC_URL,
        version: environment.APP_VERSION,
      }),
      { lineWidth: 100 },
    );
    const outputPath = path.resolve(
      process.cwd(),
      "../../openapi/music-room.yaml",
    );

    if (process.argv.includes("--check")) {
      const committed = await fs.readFile(outputPath, "utf8");
      if (committed !== content) {
        throw new Error(
          "OpenAPI contract is stale. Run npm run openapi:generate and commit the result.",
        );
      }
      return;
    }

    await fs.mkdir(path.dirname(outputPath), { recursive: true });
    await fs.writeFile(outputPath, content, "utf8");
  } finally {
    await app.close();
  }
}

void generateOpenApi();
