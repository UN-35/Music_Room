import { validateEnvironment } from "./environment";

const validEnvironment = {
  DATABASE_URL: "postgresql://user:password@localhost:5432/music_room",
  REDIS_URL: "redis://localhost:6379",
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
    });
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
});
