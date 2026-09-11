import { Injectable } from "@nestjs/common";
import { DemoProvider } from "./demo.provider";
import {
  ProviderError,
  type MusicProvider,
  type ProviderType,
} from "./provider.types";

@Injectable()
export class ProviderRegistry {
  private readonly providers: ReadonlyMap<ProviderType, MusicProvider>;

  constructor(demo: DemoProvider) {
    this.providers = new Map<ProviderType, MusicProvider>([["demo", demo]]);
  }

  get(provider: string): MusicProvider {
    const adapter = this.providers.get(provider as ProviderType);
    if (!adapter) {
      throw new ProviderError(
        "unsupported",
        "This music provider is not enabled.",
      );
    }
    return adapter;
  }
}
