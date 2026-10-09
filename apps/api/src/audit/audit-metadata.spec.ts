import { sanitizeAuditMetadata } from "./audit-metadata";

describe("sanitizeAuditMetadata", () => {
  it("rejects nested and adversarial sensitive keys outside production", () => {
    expect(() =>
      sanitizeAuditMetadata(
        {
          safe: "value",
          nested: {
            ACCESS_TOKEN: "must-not-persist",
          },
        },
        true,
      ),
    ).toThrow("Sensitive audit metadata key rejected");
    expect(() =>
      sanitizeAuditMetadata({ api_key: "must-not-persist" }, true),
    ).toThrow("Sensitive audit metadata key rejected");
  });

  it("recursively redacts sensitive keys in production mode", () => {
    expect(
      sanitizeAuditMetadata(
        {
          userId: "safe-id",
          nested: {
            password: "p",
            entries: [{ refreshToken: "r", result: "safe" }],
          },
          Authorization: "Bearer secret",
          cookieJar: "session=secret",
          providerCredential: "provider-secret",
        },
        false,
      ),
    ).toEqual({
      userId: "safe-id",
      nested: {
        password: "[REDACTED]",
        entries: [{ refreshToken: "[REDACTED]", result: "safe" }],
      },
      Authorization: "[REDACTED]",
      cookieJar: "[REDACTED]",
      providerCredential: "[REDACTED]",
    });
  });
});
