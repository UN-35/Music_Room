import { ConfigService } from "@nestjs/config";
import type { DataSource } from "typeorm";
import { DemoProvider } from "./demo.provider";
import { SpotifyProvider } from "./spotify.provider";
import { ProviderRegistry } from "./provider.registry";
import type { ProviderSecretsService } from "./provider-secrets.service";

describe("ProviderRegistry selection", () => {
  for (const selected of ["demo", "spotify"] as const) {
    it(`selects ${selected} from MUSIC_PROVIDER and disables the other adapter`, () => {
      const demo = new DemoProvider();
      const spotify = { type: "spotify" } as SpotifyProvider;
      const registry = new ProviderRegistry(
        demo,
        {} as DataSource,
        {} as ProviderSecretsService,
        spotify,
        new ConfigService({ MUSIC_PROVIDER: selected }),
      );
      expect(registry.activeProvider).toBe(selected);
      expect(registry.get(selected)).toBe(selected === "demo" ? demo : spotify);
      expect(() =>
        registry.get(selected === "demo" ? "spotify" : "demo"),
      ).toThrow("not enabled");
    });
  }
});
