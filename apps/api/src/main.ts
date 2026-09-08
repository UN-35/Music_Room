import { ConfigService } from "@nestjs/config";

import { createApplication, setupOpenApi } from "./bootstrap";

async function bootstrap(): Promise<void> {
  const app = await createApplication();
  const config = app.get(ConfigService);
  setupOpenApi(app);

  await app.listen(
    config.getOrThrow<number>("API_PORT"),
    config.getOrThrow<string>("API_HOST"),
  );
}

void bootstrap();
