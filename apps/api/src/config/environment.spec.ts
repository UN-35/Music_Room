import { validateEnvironment } from "./environment";

const validEnvironment = {
  DATABASE_URL: "postgresql://user:password@localhost:5432/music_room",
  REDIS_URL: "redis://localhost:6379",
  ACCESS_TOKEN_SIGNING_KEY: "a".repeat(32),
  REFRESH_TOKEN_PEPPER: "b".repeat(32),
  ACTION_TOKEN_PEPPER: "c".repeat(32),
  FIELD_ENCRYPTION_KEY: "d".repeat(32),
};

describe("validateEnvironment", () => {
  it("selects demo by default and accepts Spotify configuration", () => {
    expect(validateEnvironment(validEnvironment).MUSIC_PROVIDER).toBe("demo");
    expect(
      validateEnvironment({
        ...validEnvironment,
        MUSIC_PROVIDER: "spotify",
        SPOTIFY_CLIENT_ID: "client",
        SPOTIFY_CLIENT_SECRET: "secret",
      }),
    ).toMatchObject({
      MUSIC_PROVIDER: "spotify",
      SPOTIFY_CLIENT_ID: "client",
      SPOTIFY_REDIRECT_URI:
        "http://127.0.0.1:3000/v1/providers/spotify/callback",
    });
    expect(() =>
      validateEnvironment({ ...validEnvironment, MUSIC_PROVIDER: "unknown" }),
    ).toThrow("MUSIC_PROVIDER");
  });

  it("rejects insecure Spotify redirects and localhost aliases", () => {
    for (const redirect of [
      "http://localhost:3000/callback",
      "http://example.com/callback",
      "https://example.com/callback#fragment",
    ]) {
      expect(() =>
        validateEnvironment({
          ...validEnvironment,
          SPOTIFY_REDIRECT_URI: redirect,
        }),
      ).toThrow("SPOTIFY_REDIRECT_URI");
    }
    expect(
      validateEnvironment({ ...validEnvironment, SPOTIFY_REDIRECT_URI: "" })
        .SPOTIFY_REDIRECT_URI,
    ).toContain("127.0.0.1");
  });

  it("applies safe non-secret defaults", () => {
    expect(validateEnvironment(validEnvironment)).toMatchObject({
      APP_ENV: "development",
      APP_VERSION: "0.1.0",
      API_HOST: "0.0.0.0",
      API_PORT: 3000,
      API_PUBLIC_URL: "http://localhost:3000",
      CORS_ALLOWED_ORIGINS: [
        "http://localhost:3000",
        "http://localhost:8080",
        "http://127.0.0.1:8080",
      ],
      TRUST_PROXY_HOPS: 0,
      REQUEST_BODY_LIMIT_BYTES: 65_536,
      DATABASE_SSL: false,
      CONTROL_WORKER_ENABLED: true,
      AUDIT_RETENTION_DAYS: 365,
      RATE_LIMIT_MODERATE_MAX: 60,
      RATE_LIMIT_READ_MAX: 180,
      RATE_LIMIT_SOCKET_MAX: 120,
      RATE_LIMIT_WINDOW_SECONDS: 60,
      ACCESS_TOKEN_TTL_SECONDS: 900,
      REFRESH_TOKEN_TTL_SECONDS: 2_592_000,
      VERIFICATION_TOKEN_TTL_SECONDS: 3_600,
      PASSWORD_RESET_TOKEN_TTL_SECONDS: 1_800,
      RECENT_AUTH_WINDOW_SECONDS: 300,
    });
  });

  it("disables the autonomous control worker in test environments unless explicitly enabled", () => {
    expect(
      validateEnvironment({ ...validEnvironment, APP_ENV: "test" })
        .CONTROL_WORKER_ENABLED,
    ).toBe(false);
    expect(
      validateEnvironment({
        ...validEnvironment,
        APP_ENV: "test",
        CONTROL_WORKER_ENABLED: "true",
      }).CONTROL_WORKER_ENABLED,
    ).toBe(true);
  });

  it("rejects a missing PostgreSQL URL", () => {
    expect(() =>
      validateEnvironment({ REDIS_URL: validEnvironment.REDIS_URL }),
    ).toThrow("DATABASE_URL must be a non-empty string");
  });

  it("rejects unsupported URL schemes and invalid ports", () => {
    expect(() =>
      validateEnvironment({
        ...validEnvironment,
        REDIS_URL: "https://localhost:6379",
      }),
    ).toThrow("REDIS_URL must use redis: or rediss:");

    expect(() =>
      validateEnvironment({ ...validEnvironment, API_PORT: 70_000 }),
    ).toThrow("API_PORT must be an integer between 1 and 65535");
  });

  it("rejects short authentication secrets", () => {
    expect(() =>
      validateEnvironment({
        ...validEnvironment,
        ACCESS_TOKEN_SIGNING_KEY: "too-short",
      }),
    ).toThrow("ACCESS_TOKEN_SIGNING_KEY must contain at least 32 characters");
  });

  it("rejects wildcard, malformed, and insecure production origins", () => {
    expect(() =>
      validateEnvironment({
        ...validEnvironment,
        CORS_ALLOWED_ORIGINS: "*",
      }),
    ).toThrow("CORS_ALLOWED_ORIGINS must contain explicit origins");
    expect(() =>
      validateEnvironment({
        ...validEnvironment,
        CORS_ALLOWED_ORIGINS: "not-an-origin",
      }),
    ).toThrow("CORS_ALLOWED_ORIGINS must contain valid origins");
    expect(() =>
      validateEnvironment({
        ...validEnvironment,
        APP_ENV: "production",
        API_PUBLIC_URL: "https://api.music-room.example",
        CORS_ALLOWED_ORIGINS: "http://app.music-room.example",
      }),
    ).toThrow("exact HTTPS origins in production");
  });

  it("fails production startup for HTTP public URLs and placeholder/reused keys", () => {
    expect(() =>
      validateEnvironment({
        ...validEnvironment,
        APP_ENV: "production",
        CORS_ALLOWED_ORIGINS: "https://app.music-room.example",
      }),
    ).toThrow("API_PUBLIC_URL must use https in production");
    expect(() =>
      validateEnvironment({
        ...validEnvironment,
        APP_ENV: "production",
        API_PUBLIC_URL: "https://api.music-room.example",
        CORS_ALLOWED_ORIGINS: "https://app.music-room.example",
        ACCESS_TOKEN_SIGNING_KEY: "change-me-placeholder-secret-value-123",
      }),
    ).toThrow("must not use a placeholder value");
    expect(() =>
      validateEnvironment({
        ...validEnvironment,
        APP_ENV: "production",
        API_PUBLIC_URL: "https://api.music-room.example",
        CORS_ALLOWED_ORIGINS: "https://app.music-room.example",
        REFRESH_TOKEN_PEPPER: validEnvironment.ACCESS_TOKEN_SIGNING_KEY,
      }),
    ).toThrow("Production security keys must be distinct");
  });

  it("rejects contradictory proxy, retention, body, and rate values", () => {
    for (const [key, value] of [
      ["TRUST_PROXY_HOPS", -1],
      ["AUDIT_RETENTION_DAYS", 0],
      ["REQUEST_BODY_LIMIT_BYTES", 0],
      ["RATE_LIMIT_MODERATE_MAX", 0],
    ] as const) {
      expect(() =>
        validateEnvironment({ ...validEnvironment, [key]: value }),
      ).toThrow();
    }
  });
});
