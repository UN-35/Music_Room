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
  ACCESS_TOKEN_SIGNING_KEY: string;
  REFRESH_TOKEN_PEPPER: string;
  ACTION_TOKEN_PEPPER: string;
  FIELD_ENCRYPTION_KEY: string;
  CONTROL_WORKER_ENABLED: boolean;
  ACCESS_TOKEN_TTL_SECONDS: number;
  REFRESH_TOKEN_TTL_SECONDS: number;
  VERIFICATION_TOKEN_TTL_SECONDS: number;
  PASSWORD_RESET_TOKEN_TTL_SECONDS: number;
  RECENT_AUTH_WINDOW_SECONDS: number;
  SMTP_HOST: string;
  SMTP_PORT: number;
  SMTP_FROM: string;
  GOOGLE_ANDROID_CLIENT_ID: string;
  GOOGLE_IOS_CLIENT_ID: string;
  GOOGLE_WEB_CLIENT_ID: string;
}

function readSecret(config: Record<string, unknown>, key: string): string {
  const value = readRequiredString(config, key);
  if (value.length < 32) {
    throw new Error(`${key} must contain at least 32 characters`);
  }
  return value;
}

function readOptionalString(
  config: Record<string, unknown>,
  key: string,
): string {
  const value = config[key];
  if (value === undefined || value === null) return "";
  if (typeof value !== "string") throw new Error(`${key} must be a string`);
  return value.trim();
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

function readPositiveInteger(
  config: Record<string, unknown>,
  key: string,
): number {
  const raw = config[key];
  const value = typeof raw === "number" ? raw : Number(raw);
  if (!Number.isInteger(value) || value < 1) {
    throw new Error(`${key} must be a positive integer`);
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
    CONTROL_WORKER_ENABLED:
      rawConfig.CONTROL_WORKER_ENABLED ?? rawConfig.APP_ENV !== "test",
    ACCESS_TOKEN_TTL_SECONDS: rawConfig.ACCESS_TOKEN_TTL_SECONDS ?? 900,
    REFRESH_TOKEN_TTL_SECONDS: rawConfig.REFRESH_TOKEN_TTL_SECONDS ?? 2_592_000,
    VERIFICATION_TOKEN_TTL_SECONDS:
      rawConfig.VERIFICATION_TOKEN_TTL_SECONDS ?? 3_600,
    PASSWORD_RESET_TOKEN_TTL_SECONDS:
      rawConfig.PASSWORD_RESET_TOKEN_TTL_SECONDS ?? 1_800,
    RECENT_AUTH_WINDOW_SECONDS: rawConfig.RECENT_AUTH_WINDOW_SECONDS ?? 300,
    SMTP_HOST: rawConfig.SMTP_HOST ?? "localhost",
    SMTP_PORT: rawConfig.SMTP_PORT ?? 1025,
    SMTP_FROM: rawConfig.SMTP_FROM ?? "no-reply@music-room.local",
    GOOGLE_ANDROID_CLIENT_ID: rawConfig.GOOGLE_ANDROID_CLIENT_ID ?? "",
    GOOGLE_IOS_CLIENT_ID: rawConfig.GOOGLE_IOS_CLIENT_ID ?? "",
    GOOGLE_WEB_CLIENT_ID: rawConfig.GOOGLE_WEB_CLIENT_ID ?? "",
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
    ACCESS_TOKEN_SIGNING_KEY: readSecret(config, "ACCESS_TOKEN_SIGNING_KEY"),
    REFRESH_TOKEN_PEPPER: readSecret(config, "REFRESH_TOKEN_PEPPER"),
    ACTION_TOKEN_PEPPER: readSecret(config, "ACTION_TOKEN_PEPPER"),
    FIELD_ENCRYPTION_KEY: readSecret(config, "FIELD_ENCRYPTION_KEY"),
    CONTROL_WORKER_ENABLED: readBoolean(config, "CONTROL_WORKER_ENABLED"),
    ACCESS_TOKEN_TTL_SECONDS: readPositiveInteger(
      config,
      "ACCESS_TOKEN_TTL_SECONDS",
    ),
    REFRESH_TOKEN_TTL_SECONDS: readPositiveInteger(
      config,
      "REFRESH_TOKEN_TTL_SECONDS",
    ),
    VERIFICATION_TOKEN_TTL_SECONDS: readPositiveInteger(
      config,
      "VERIFICATION_TOKEN_TTL_SECONDS",
    ),
    PASSWORD_RESET_TOKEN_TTL_SECONDS: readPositiveInteger(
      config,
      "PASSWORD_RESET_TOKEN_TTL_SECONDS",
    ),
    RECENT_AUTH_WINDOW_SECONDS: readPositiveInteger(
      config,
      "RECENT_AUTH_WINDOW_SECONDS",
    ),
    SMTP_HOST: readRequiredString(config, "SMTP_HOST"),
    SMTP_PORT: readPort(config, "SMTP_PORT"),
    SMTP_FROM: readRequiredString(config, "SMTP_FROM"),
    GOOGLE_ANDROID_CLIENT_ID: readOptionalString(
      config,
      "GOOGLE_ANDROID_CLIENT_ID",
    ),
    GOOGLE_IOS_CLIENT_ID: readOptionalString(config, "GOOGLE_IOS_CLIENT_ID"),
    GOOGLE_WEB_CLIENT_ID: readOptionalString(config, "GOOGLE_WEB_CLIENT_ID"),
  };
}
