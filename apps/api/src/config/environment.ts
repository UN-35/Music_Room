export type AppEnvironment = "development" | "test" | "production";

export interface EnvironmentVariables extends Record<string, unknown> {
  APP_ENV: AppEnvironment;
  APP_VERSION: string;
  API_HOST: string;
  API_PORT: number;
  API_PUBLIC_URL: string;
  CORS_ALLOWED_ORIGINS: string[];
  TRUST_PROXY_HOPS: number;
  REQUEST_BODY_LIMIT_BYTES: number;
  DATABASE_URL: string;
  DATABASE_SSL: boolean;
  REDIS_URL: string;
  ACCESS_TOKEN_SIGNING_KEY: string;
  REFRESH_TOKEN_PEPPER: string;
  ACTION_TOKEN_PEPPER: string;
  FIELD_ENCRYPTION_KEY: string;
  CONTROL_WORKER_ENABLED: boolean;
  AUDIT_RETENTION_DAYS: number;
  RATE_LIMIT_MODERATE_MAX: number;
  RATE_LIMIT_READ_MAX: number;
  RATE_LIMIT_SOCKET_MAX: number;
  RATE_LIMIT_WINDOW_SECONDS: number;
  ACCESS_TOKEN_TTL_SECONDS: number;
  REFRESH_TOKEN_TTL_SECONDS: number;
  VERIFICATION_TOKEN_TTL_SECONDS: number;
  PASSWORD_RESET_TOKEN_TTL_SECONDS: number;
  RECENT_AUTH_WINDOW_SECONDS: number;
  SMTP_HOST: string;
  SMTP_PORT: number;
  SMTP_FROM: string;
  SMTP_USER: string;
  SMTP_PASSWORD: string;
  GOOGLE_ANDROID_CLIENT_ID: string;
  GOOGLE_IOS_CLIENT_ID: string;
  GOOGLE_WEB_CLIENT_ID: string;
  MUSIC_PROVIDER: "demo" | "spotify";
  SPOTIFY_CLIENT_ID: string;
  SPOTIFY_CLIENT_SECRET: string;
  SPOTIFY_REDIRECT_URI: string;
}

function readSecret(config: Record<string, unknown>, key: string): string {
  const value = readRequiredString(config, key);
  if (value.length < 32) {
    throw new Error(`${key} must contain at least 32 characters`);
  }
  return value;
}

function assertProductionSecret(value: string, key: string): void {
  const normalized = value.toLowerCase().replace(/[^a-z0-9]/g, "");
  const unsafe = [
    "changeme",
    "placeholder",
    "development",
    "defaultsecret",
    "replacewith",
  ];
  if (unsafe.some((candidate) => normalized.includes(candidate))) {
    throw new Error(`${key} must not use a placeholder value in production`);
  }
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

function readIntegerRange(
  config: Record<string, unknown>,
  key: string,
  minimum: number,
  maximum: number,
): number {
  const raw = config[key];
  const value = typeof raw === "number" ? raw : Number(raw);
  if (!Number.isInteger(value) || value < minimum || value > maximum) {
    throw new Error(
      `${key} must be an integer between ${minimum} and ${maximum}`,
    );
  }
  return value;
}

function readOrigins(
  config: Record<string, unknown>,
  appEnvironment: AppEnvironment,
): string[] {
  const raw = readRequiredString(config, "CORS_ALLOWED_ORIGINS");
  const origins = [...new Set(raw.split(",").map((value) => value.trim()))];
  if (origins.some((origin) => origin === "" || origin === "*")) {
    throw new Error("CORS_ALLOWED_ORIGINS must contain explicit origins");
  }
  for (const origin of origins) {
    let parsed: URL;
    try {
      parsed = new URL(origin);
    } catch {
      throw new Error("CORS_ALLOWED_ORIGINS must contain valid origins");
    }
    if (
      !["http:", "https:"].includes(parsed.protocol) ||
      parsed.origin !== origin ||
      (appEnvironment === "production" && parsed.protocol !== "https:")
    ) {
      throw new Error(
        "CORS_ALLOWED_ORIGINS must contain exact HTTPS origins in production",
      );
    }
  }
  return origins;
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
    CORS_ALLOWED_ORIGINS:
      rawConfig.CORS_ALLOWED_ORIGINS ??
      "http://localhost:3000,http://localhost:8080,http://127.0.0.1:8080",
    TRUST_PROXY_HOPS: rawConfig.TRUST_PROXY_HOPS ?? 0,
    REQUEST_BODY_LIMIT_BYTES: rawConfig.REQUEST_BODY_LIMIT_BYTES ?? 65_536,
    DATABASE_SSL: rawConfig.DATABASE_SSL ?? false,
    CONTROL_WORKER_ENABLED:
      rawConfig.CONTROL_WORKER_ENABLED ?? rawConfig.APP_ENV !== "test",
    AUDIT_RETENTION_DAYS: rawConfig.AUDIT_RETENTION_DAYS ?? 365,
    RATE_LIMIT_MODERATE_MAX: rawConfig.RATE_LIMIT_MODERATE_MAX ?? 60,
    RATE_LIMIT_READ_MAX: rawConfig.RATE_LIMIT_READ_MAX ?? 180,
    RATE_LIMIT_SOCKET_MAX: rawConfig.RATE_LIMIT_SOCKET_MAX ?? 120,
    RATE_LIMIT_WINDOW_SECONDS: rawConfig.RATE_LIMIT_WINDOW_SECONDS ?? 60,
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
    SMTP_USER: rawConfig.SMTP_USER ?? "",
    SMTP_PASSWORD: rawConfig.SMTP_PASSWORD ?? "",
    GOOGLE_ANDROID_CLIENT_ID: rawConfig.GOOGLE_ANDROID_CLIENT_ID ?? "",
    GOOGLE_IOS_CLIENT_ID: rawConfig.GOOGLE_IOS_CLIENT_ID ?? "",
    GOOGLE_WEB_CLIENT_ID: rawConfig.GOOGLE_WEB_CLIENT_ID ?? "",
  };

  const appEnvironment = readRequiredString(config, "APP_ENV");
  if (!["development", "test", "production"].includes(appEnvironment)) {
    throw new Error("APP_ENV must be development, test, or production");
  }

  const environment = appEnvironment as AppEnvironment;
  const musicProvider =
    readOptionalString(rawConfig, "MUSIC_PROVIDER") || "demo";
  if (musicProvider !== "demo" && musicProvider !== "spotify") {
    throw new Error("MUSIC_PROVIDER must be demo or spotify");
  }
  const spotifyRedirect = readUrl(
    {
      SPOTIFY_REDIRECT_URI:
        readOptionalString(rawConfig, "SPOTIFY_REDIRECT_URI") ||
        "http://127.0.0.1:3000/v1/providers/spotify/callback",
    },
    "SPOTIFY_REDIRECT_URI",
    ["http:", "https:"],
  );
  const redirect = new URL(spotifyRedirect);
  if (
    redirect.username ||
    redirect.password ||
    redirect.hash ||
    redirect.search ||
    (redirect.protocol === "http:" &&
      !["127.0.0.1", "[::1]"].includes(redirect.hostname)) ||
    (environment === "production" &&
      musicProvider === "spotify" &&
      redirect.protocol !== "https:")
  ) {
    throw new Error(
      "SPOTIFY_REDIRECT_URI must use HTTPS or an explicit development loopback IP, without query or fragment",
    );
  }
  const publicUrl = readUrl(config, "API_PUBLIC_URL", ["http:", "https:"]);
  const databaseUrl = readUrl(config, "DATABASE_URL", [
    "postgres:",
    "postgresql:",
  ]);
  const redisUrl = readUrl(config, "REDIS_URL", ["redis:", "rediss:"]);
  if (environment === "production" && !publicUrl.startsWith("https://")) {
    throw new Error("API_PUBLIC_URL must use https in production");
  }
  const secrets = {
    ACCESS_TOKEN_SIGNING_KEY: readSecret(config, "ACCESS_TOKEN_SIGNING_KEY"),
    REFRESH_TOKEN_PEPPER: readSecret(config, "REFRESH_TOKEN_PEPPER"),
    ACTION_TOKEN_PEPPER: readSecret(config, "ACTION_TOKEN_PEPPER"),
    FIELD_ENCRYPTION_KEY: readSecret(config, "FIELD_ENCRYPTION_KEY"),
  };
  if (environment === "production") {
    for (const [key, value] of Object.entries(secrets)) {
      assertProductionSecret(value, key);
    }
    if (
      new Set(Object.values(secrets)).size !== Object.values(secrets).length
    ) {
      throw new Error("Production security keys must be distinct");
    }
  }

  return {
    ...config,
    APP_ENV: environment,
    MUSIC_PROVIDER: musicProvider,
    SPOTIFY_CLIENT_ID: readOptionalString(rawConfig, "SPOTIFY_CLIENT_ID"),
    SPOTIFY_CLIENT_SECRET: readOptionalString(
      rawConfig,
      "SPOTIFY_CLIENT_SECRET",
    ),
    SPOTIFY_REDIRECT_URI: spotifyRedirect,
    APP_VERSION: readRequiredString(config, "APP_VERSION"),
    API_HOST: readRequiredString(config, "API_HOST"),
    API_PORT: readPort(config, "API_PORT"),
    API_PUBLIC_URL: publicUrl,
    CORS_ALLOWED_ORIGINS: readOrigins(config, environment),
    TRUST_PROXY_HOPS: readIntegerRange(config, "TRUST_PROXY_HOPS", 0, 16),
    REQUEST_BODY_LIMIT_BYTES: readIntegerRange(
      config,
      "REQUEST_BODY_LIMIT_BYTES",
      1_024,
      1_048_576,
    ),
    DATABASE_URL: databaseUrl,
    DATABASE_SSL: readBoolean(config, "DATABASE_SSL"),
    REDIS_URL: redisUrl,
    ...secrets,
    CONTROL_WORKER_ENABLED: readBoolean(config, "CONTROL_WORKER_ENABLED"),
    AUDIT_RETENTION_DAYS: readIntegerRange(
      config,
      "AUDIT_RETENTION_DAYS",
      1,
      3_650,
    ),
    RATE_LIMIT_MODERATE_MAX: readIntegerRange(
      config,
      "RATE_LIMIT_MODERATE_MAX",
      1,
      10_000,
    ),
    RATE_LIMIT_READ_MAX: readIntegerRange(
      config,
      "RATE_LIMIT_READ_MAX",
      1,
      10_000,
    ),
    RATE_LIMIT_SOCKET_MAX: readIntegerRange(
      config,
      "RATE_LIMIT_SOCKET_MAX",
      1,
      10_000,
    ),
    RATE_LIMIT_WINDOW_SECONDS: readIntegerRange(
      config,
      "RATE_LIMIT_WINDOW_SECONDS",
      1,
      86_400,
    ),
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
    SMTP_USER: readOptionalString(config, "SMTP_USER"),
    SMTP_PASSWORD: readOptionalString(config, "SMTP_PASSWORD"),
    GOOGLE_ANDROID_CLIENT_ID: readOptionalString(
      config,
      "GOOGLE_ANDROID_CLIENT_ID",
    ),
    GOOGLE_IOS_CLIENT_ID: readOptionalString(config, "GOOGLE_IOS_CLIENT_ID"),
    GOOGLE_WEB_CLIENT_ID: readOptionalString(config, "GOOGLE_WEB_CLIENT_ID"),
  };
}
