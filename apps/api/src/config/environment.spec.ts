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
  it("applies safe non-secret defaults", () => {
    expect(validateEnvironment(validEnvironment)).toMatchObject({
      APP_ENV: "development",
      APP_VERSION: "0.1.0",
      API_HOST: "0.0.0.0",
      API_PORT: 3000,
      API_PUBLIC_URL: "http://localhost:3000",
      DATABASE_SSL: false,
      CONTROL_WORKER_ENABLED: true,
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
});
