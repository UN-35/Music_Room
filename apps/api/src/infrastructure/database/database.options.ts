import type { PostgresConnectionOptions } from "typeorm/driver/postgres/PostgresConnectionOptions";

export function createDatabaseOptions(
  databaseUrl: string,
  useSsl: boolean,
): PostgresConnectionOptions {
  return {
    type: "postgres",
    url: databaseUrl,
    ssl: useSsl ? { rejectUnauthorized: true } : false,
    entities: [__dirname + "/../../**/*.entity.{js,ts}"],
    synchronize: false,
    migrationsRun: false,
    migrations: [__dirname + "/migrations/*.{js,ts}"],
    logging: false,
  };
}
