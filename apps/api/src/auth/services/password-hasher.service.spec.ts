import { PasswordHasherService } from "./password-hasher.service";

describe("PasswordHasherService", () => {
  const service = new PasswordHasherService();

  beforeAll(async () => service.onModuleInit());

  it("hashes with Argon2id and verifies only the matching password", async () => {
    const hash = await service.hash("a-secure-password");

    expect(hash).toContain("$argon2id$");
    await expect(service.verify(hash, "a-secure-password")).resolves.toBe(true);
    await expect(service.verify(hash, "wrong-password")).resolves.toBe(false);
  });

  it("performs dummy verification for a missing credential", async () => {
    await expect(service.verify(null, "unknown-password")).resolves.toBe(false);
  });
});
