import path from "node:path";

import dotenv from "dotenv";
import { DataSource } from "typeorm";

import { validateEnvironment } from "../../config/environment";
import { createDatabaseOptions } from "./database.options";

dotenv.config({
  path: process.env.ENV_FILE ?? path.resolve(process.cwd(), "../../.env"),
  quiet: true,
});

const environment = validateEnvironment(process.env);
const options = createDatabaseOptions(
  environment.DATABASE_URL,
  environment.DATABASE_SSL,
);

export default new DataSource({
  ...options,
});
