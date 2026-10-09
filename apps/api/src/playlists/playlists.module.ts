import { Module } from "@nestjs/common";
import { TypeOrmModule } from "@nestjs/typeorm";
import { AuthModule } from "../auth/auth.module";
import { AuditModule } from "../audit/audit.module";
import { UserEntity } from "../auth/entities/user.entity";
import { CanonicalTrackEntity } from "../providers/entities/catalog.entity";
import { BlockEntity } from "../social/entities/block.entity";
import { PreferenceEntity } from "../social/entities/preference.entity";
import {
  PlaylistEntity,
  PlaylistInvitationEntity,
  PlaylistItemEntity,
  PlaylistMutationEntity,
} from "./entities/playlist.entity";
import { PlaylistsController } from "./playlists.controller";
import { PlaylistsService } from "./playlists.service";
@Module({
  imports: [
    TypeOrmModule.forFeature([
      PlaylistEntity,
      PlaylistInvitationEntity,
      PlaylistItemEntity,
      PlaylistMutationEntity,
      BlockEntity,
      PreferenceEntity,
      UserEntity,
      CanonicalTrackEntity,
    ]),
    AuthModule,
    AuditModule,
  ],
  controllers: [PlaylistsController],
  providers: [PlaylistsService],
  exports: [PlaylistsService],
})
export class PlaylistsModule {}
