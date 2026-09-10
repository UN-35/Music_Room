import { ConfigService } from "@nestjs/config";
import { ProviderSecretsService } from "./provider-secrets.service";

describe("ProviderSecretsService", () => {
  it("encrypts provider material and decrypts it without plaintext storage", () => {
    const service = new ProviderSecretsService(
      new ConfigService({ FIELD_ENCRYPTION_KEY: "k".repeat(32) }),
    );
    const plaintext = "provider-refresh-token";
    const encrypted = service.encrypt(plaintext);
    expect(encrypted).not.toContain(plaintext);
    expect(service.decrypt(encrypted)).toBe(plaintext);
    expect(() => service.decrypt("invalid")).toThrow();
  });
});
