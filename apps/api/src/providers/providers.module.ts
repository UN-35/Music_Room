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
  controllers: [ProvidersController],
  providers: [
    DemoProvider,
    ProviderRegistry,
    ProviderSecretsService,
    ProvidersService,
  ],
  exports: [ProviderRegistry, ProvidersService],
})
export class ProvidersModule {}
