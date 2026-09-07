import type { PostgresConnectionOptions } from "typeorm/driver/postgres/PostgresConnectionOptions";

export function createDatabaseOptions(
  databaseUrl: string,
  useSsl: boolean,
): PostgresConnectionOptions {
  return {
    type: "postgres",
    url: databaseUrl,
    ssl: useSsl ? { rejectUnauthorized: true } : false,
    entities: [],
    synchronize: false,
    migrationsRun: false,
    migrations: [__dirname + "/migrations/*.{js,ts}"],
    logging: false,
  };
}
