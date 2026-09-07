export type AppEnvironment = "development" | "test" | "production";

export interface EnvironmentVariables extends Record<string, unknown> {
  APP_ENV: AppEnvironment;
  APP_VERSION: string;
  API_HOST: string;
  API_PORT: number;
  API_PUBLIC_URL: string;
  DATABASE_URL: string;
  DATABASE_SSL: boolean;
  REDIS_URL: string;
}

function readRequiredString(
  config: Record<string, unknown>,
  key: string,
): string {
  const value = config[key];
  if (typeof value !== "string" || value.trim() === "") {
    throw new Error(`${key} must be a non-empty string`);
  }
  return value.trim();
}

function readUrl(
  config: Record<string, unknown>,
  key: string,
  protocols: readonly string[],
): string {
  const value = readRequiredString(config, key);
  let parsed: URL;

  try {
    parsed = new URL(value);
  } catch {
    throw new Error(`${key} must be a valid URL`);
  }

  if (!protocols.includes(parsed.protocol)) {
    throw new Error(`${key} must use ${protocols.join(" or ")}`);
  }
  return value;
}

function readPort(config: Record<string, unknown>, key: string): number {
  const raw = config[key];
  const value = typeof raw === "number" ? raw : Number(raw);
  if (!Number.isInteger(value) || value < 1 || value > 65_535) {
    throw new Error(`${key} must be an integer between 1 and 65535`);
  }
  return value;
}

function readBoolean(config: Record<string, unknown>, key: string): boolean {
  const raw = config[key];
  if (raw === true || raw === "true") return true;
  if (raw === false || raw === "false") return false;
  throw new Error(`${key} must be true or false`);
}

export function validateEnvironment(
  rawConfig: Record<string, unknown>,
): EnvironmentVariables {
  const config = {
    ...rawConfig,
    APP_ENV: rawConfig.APP_ENV ?? "development",
    APP_VERSION: rawConfig.APP_VERSION ?? "0.1.0",
    API_HOST: rawConfig.API_HOST ?? "0.0.0.0",
    API_PORT: rawConfig.API_PORT ?? 3000,
    API_PUBLIC_URL: rawConfig.API_PUBLIC_URL ?? "http://localhost:3000",
    DATABASE_SSL: rawConfig.DATABASE_SSL ?? false,
  };

  const appEnvironment = readRequiredString(config, "APP_ENV");
  if (!["development", "test", "production"].includes(appEnvironment)) {
    throw new Error("APP_ENV must be development, test, or production");
  }

  return {
    ...config,
    APP_ENV: appEnvironment as AppEnvironment,
    APP_VERSION: readRequiredString(config, "APP_VERSION"),
    API_HOST: readRequiredString(config, "API_HOST"),
    API_PORT: readPort(config, "API_PORT"),
    API_PUBLIC_URL: readUrl(config, "API_PUBLIC_URL", ["http:", "https:"]),
    DATABASE_URL: readUrl(config, "DATABASE_URL", ["postgres:", "postgresql:"]),
    DATABASE_SSL: readBoolean(config, "DATABASE_SSL"),
    REDIS_URL: readUrl(config, "REDIS_URL", ["redis:", "rediss:"]),
  };
}
