import { PlaylistsModule } from "../playlists/playlists.module";
import { Module } from "@nestjs/common";
import { TypeOrmModule } from "@nestjs/typeorm";

import { AuditModule } from "../audit/audit.module";
import { AuthModule } from "../auth/auth.module";
import {
  PlaybackDeviceEntity,
  ProviderConnectionEntity,
} from "../providers/entities/provider.entity";
import { ProviderTrackMappingEntity } from "../providers/entities/catalog.entity";
import { ProvidersModule } from "../providers/providers.module";
import { BlockEntity } from "../social/entities/block.entity";
import { FriendshipEntity } from "../social/entities/friendship.entity";
import { ControlClock } from "./control.clock";
import { ControlController } from "./control.controller";
import {
  ControlCommandEntity,
  ControlDeviceQueueEntity,
  DeviceControlGrantEntity,
} from "./entities/control.entity";
import { ControlService } from "./control.service";
import { ControlCommandWorker } from "./control.worker";

@Module({
  imports: [
    TypeOrmModule.forFeature([
      DeviceControlGrantEntity,
      ControlCommandEntity,
      ControlDeviceQueueEntity,
      PlaybackDeviceEntity,
      ProviderConnectionEntity,
      ProviderTrackMappingEntity,
      FriendshipEntity,
      BlockEntity,
    ]),
    AuditModule,
    AuthModule,
    ProvidersModule,
    PlaylistsModule,
  ],
  controllers: [ControlController],
  providers: [ControlClock, ControlCommandWorker, ControlService],
  exports: [ControlCommandWorker, ControlService],
})
export class ControlModule {}
