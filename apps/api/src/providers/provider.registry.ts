import { Injectable } from "@nestjs/common";
import { DataSource } from "typeorm";
import { DemoProvider } from "./demo.provider";
import { ProviderSecretsService } from "./provider-secrets.service";
import { ProviderConnectionEntity } from "./entities/provider.entity";
import {
  ProviderError,
  type MusicProvider,
  type ProviderContext,
  type ProviderCredentials,
  type ProviderType,
} from "./provider.types";

@Injectable()
export class ProviderRegistry {
  private readonly providers: ReadonlyMap<ProviderType, MusicProvider>;

  constructor(
    demo: DemoProvider,
    private readonly dataSource: DataSource,
    private readonly secrets: ProviderSecretsService,
  ) {
    this.providers = new Map<ProviderType, MusicProvider>([["demo", demo]]);
  }

  context(connection: ProviderConnectionEntity): ProviderContext {
    return {
      connectionId: connection.id,
      userId: connection.userId,
      provider: connection.provider as ProviderType,
      providerSubject: connection.providerSubject,
      scopes: connection.scopes,
      loadCredentials: async (): Promise<ProviderCredentials | null> => {
        const stored = await this.dataSource
          .getRepository(ProviderConnectionEntity)
          .createQueryBuilder("connection")
          .addSelect([
            "connection.encryptedAccessToken",
            "connection.encryptedRefreshToken",
          ])
          .where("connection.id = :id", { id: connection.id })
          .getOne();
        if (!stored) return null;
        return {
          accessToken: stored.encryptedAccessToken
            ? this.secrets.decrypt(stored.encryptedAccessToken)
            : null,
          refreshToken: stored.encryptedRefreshToken
            ? this.secrets.decrypt(stored.encryptedRefreshToken)
            : null,
        };
      },
    };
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
