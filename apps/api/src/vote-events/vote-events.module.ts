import { Module } from "@nestjs/common";
import { TypeOrmModule } from "@nestjs/typeorm";
import { AuditModule } from "../audit/audit.module";
import { AuthModule } from "../auth/auth.module";
import { AuthSessionEntity } from "../auth/entities/auth-session.entity";
import { UserEntity } from "../auth/entities/user.entity";
import { ProvidersModule } from "../providers/providers.module";
import { BlockEntity } from "../social/entities/block.entity";
import { ProfileEntity } from "../social/entities/profile.entity";
import {
  VoteAdvanceEntity,
  VoteEntity,
  VoteEventEntity,
  VoteEventInvitationEntity,
  VoteOutboxEntity,
  VoteSuggestionEntity,
} from "./entities/vote-event.entity";
import { VoteEventsController } from "./vote-events.controller";
import { VoteEventsService } from "./vote-events.service";
import { VoteEventsGateway } from "./vote-events.gateway";
import { OutboxDispatcher } from "./outbox-dispatcher.service";
@Module({
  imports: [
    TypeOrmModule.forFeature([
      VoteEventEntity,
      VoteEventInvitationEntity,
      VoteSuggestionEntity,
      VoteEntity,
      VoteAdvanceEntity,
      VoteOutboxEntity,
      BlockEntity,
      AuthSessionEntity,
      UserEntity,
      ProfileEntity,
    ]),
    AuditModule,
    AuthModule,
    ProvidersModule,
  ],
  controllers: [VoteEventsController],
  providers: [VoteEventsService, VoteEventsGateway, OutboxDispatcher],
  exports: [VoteEventsService],
})
export class VoteEventsModule {}
