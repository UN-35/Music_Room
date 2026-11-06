import { Module } from "@nestjs/common";
import { TypeOrmModule } from "@nestjs/typeorm";
import { AuditModule } from "../audit/audit.module";
import { AuthModule } from "../auth/auth.module";
import {
  CanonicalArtistEntity,
  CanonicalTrackEntity,
  ProviderTrackMappingEntity,
  TrackArtistEntity,
} from "./entities/catalog.entity";
import {
  MobileInstallationEntity,
  PlaybackDeviceEntity,
  ProviderConnectionEntity,
} from "./entities/provider.entity";
import { DemoProvider } from "./demo.provider";
import { ProviderSecretsService } from "./provider-secrets.service";
import { ProviderRegistry } from "./provider.registry";
import { ProvidersController } from "./providers.controller";
import { ProvidersService } from "./providers.service";
import { SpotifyProvider } from "./spotify.provider";
import { SpotifyAccountsService } from "./spotify-accounts.service";
import { SpotifyController } from "./spotify.controller";

@Module({
  imports: [
    TypeOrmModule.forFeature([
      CanonicalArtistEntity,
      CanonicalTrackEntity,
      ProviderTrackMappingEntity,
      TrackArtistEntity,
      MobileInstallationEntity,
      PlaybackDeviceEntity,
      ProviderConnectionEntity,
    ]),
    AuditModule,
    AuthModule,
  ],
  controllers: [ProvidersController, SpotifyController],
  providers: [
    DemoProvider,
    SpotifyProvider,
    SpotifyAccountsService,
    ProviderRegistry,
    ProviderSecretsService,
    ProvidersService,
  ],
  exports: [ProviderRegistry, ProvidersService],
})
export class ProvidersModule {}
