import { Module } from "@nestjs/common";
import { TypeOrmModule } from "@nestjs/typeorm";
import { UserEntity } from "../auth/entities/user.entity";
import { AuditModule } from "../audit/audit.module";
import { AuthModule } from "../auth/auth.module";
import { BlockEntity } from "./entities/block.entity";
import { FriendshipEntity } from "./entities/friendship.entity";
import { PreferenceEntity } from "./entities/preference.entity";
import { ProfileEntity } from "./entities/profile.entity";
import { SocialController } from "./social.controller";
import { SocialService } from "./social.service";

@Module({
  imports: [
    TypeOrmModule.forFeature([
      BlockEntity,
      FriendshipEntity,
      PreferenceEntity,
      ProfileEntity,
      UserEntity,
    ]),
    AuditModule,
    AuthModule,
  ],
  controllers: [SocialController],
  providers: [SocialService],
})
export class SocialModule {}
