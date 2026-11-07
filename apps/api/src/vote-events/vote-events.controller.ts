import {
  Body,
  Controller,
  Delete,
  Get,
  Patch,
  HttpCode,
  HttpStatus,
  Param,
  ParseUUIDPipe,
  Post,
} from "@nestjs/common";
import {
  ApiBearerAuth,
  ApiCreatedResponse,
  ApiNoContentResponse,
  ApiOkResponse,
  ApiOperation,
  ApiTags,
} from "@nestjs/swagger";
import {
  CurrentPrincipal,
  type AuthPrincipal,
} from "../auth/guards/auth-principal";
import {
  ClientMetadataParameter,
  type ClientMetadata,
} from "../common/request/client-metadata";
import {
  CreateVoteEventDto,
  UpdateVoteEventDto,
  AdvanceResponseDto,
  AdvanceVoteEventDto,
  QueueResponseDto,
  SuggestTrackDto,
  SuggestionResponseDto,
  VoteDto,
  VoteEventResponseDto,
  InvitationResponseDto,
} from "./vote-events.dto";
import { VoteEventsService } from "./vote-events.service";
@ApiTags("vote-events")
@ApiBearerAuth()
@Controller({ path: "vote-events", version: "1" })
export class VoteEventsController {
  constructor(private readonly service: VoteEventsService) {}
  @Post()
  @ApiOperation({ summary: "Create a Track Vote event" })
  @ApiCreatedResponse({ type: VoteEventResponseDto })
  create(
    @CurrentPrincipal() p: AuthPrincipal,
    @Body() b: CreateVoteEventDto,
    @ClientMetadataParameter() c: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    return this.service.create(p.userId, b, c);
  }
  @Patch(":id")
  update(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() p: AuthPrincipal,
    @Body() b: UpdateVoteEventDto,
    @ClientMetadataParameter() c: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    return this.service.update(p.userId, id, b, c);
  }
  @Delete(":id")
  @HttpCode(HttpStatus.NO_CONTENT)
  @ApiNoContentResponse()
  remove(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() p: AuthPrincipal,
    @ClientMetadataParameter() c: ClientMetadata,
  ): Promise<void> {
    return this.service.remove(p.userId, id, c);
  }
  @Get() @ApiOkResponse({ type: [VoteEventResponseDto] }) discover(
    @CurrentPrincipal() p: AuthPrincipal,
  ): Promise<Record<string, unknown>[]> {
    return this.service.discover(p.userId);
  }
  @Get(":id") @ApiOkResponse({ type: VoteEventResponseDto }) get(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() p: AuthPrincipal,
  ): Promise<Record<string, unknown>> {
    return this.service.get(p.userId, id);
  }
  @Post(":id/invitations/:userId")
  @HttpCode(HttpStatus.NO_CONTENT)
  @ApiNoContentResponse()
  invite(
    @Param("id", ParseUUIDPipe) id: string,
    @Param("userId", ParseUUIDPipe) uid: string,
    @CurrentPrincipal() p: AuthPrincipal,
    @ClientMetadataParameter() c: ClientMetadata,
  ): Promise<void> {
    return this.service.invite(p.userId, id, uid, c);
  }
  @Delete(":id/invitations/:userId")
  @HttpCode(HttpStatus.NO_CONTENT)
  @ApiNoContentResponse()
  removeInvite(
    @Param("id", ParseUUIDPipe) id: string,
    @Param("userId", ParseUUIDPipe) uid: string,
    @CurrentPrincipal() p: AuthPrincipal,
    @ClientMetadataParameter() c: ClientMetadata,
  ): Promise<void> {
    return this.service.removeInvite(p.userId, id, uid, c);
  }
  @Get(":id/invitations")
  @ApiOkResponse({ type: [InvitationResponseDto] })
  invitations(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() p: AuthPrincipal,
  ): Promise<Record<string, unknown>[]> {
    return this.service.listInvitations(p.userId, id);
  }
  @Get(":id/queue") @ApiOkResponse({ type: QueueResponseDto }) queue(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() p: AuthPrincipal,
  ): Promise<Record<string, unknown>> {
    return this.service.queue(p.userId, id);
  }
  @Post(":id/suggestions")
  @ApiCreatedResponse({ type: SuggestionResponseDto })
  suggest(
    @Param("id", ParseUUIDPipe) id: string,
    @Body() b: SuggestTrackDto,
    @CurrentPrincipal() p: AuthPrincipal,
    @ClientMetadataParameter() c: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    return this.service.suggest(p.userId, id, b, c);
  }
  @Post(":id/suggestions/:suggestionId/votes")
  @HttpCode(HttpStatus.OK)
  @ApiOkResponse({ type: SuggestionResponseDto })
  vote(
    @Param("id", ParseUUIDPipe) id: string,
    @Param("suggestionId", ParseUUIDPipe) sid: string,
    @Body() b: VoteDto,
    @CurrentPrincipal() p: AuthPrincipal,
    @ClientMetadataParameter() c: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    return this.service.vote(p.userId, id, sid, b, c);
  }
  @Post(":id/advance")
  @HttpCode(HttpStatus.OK)
  @ApiOkResponse({ type: AdvanceResponseDto })
  advance(
    @Param("id", ParseUUIDPipe) id: string,
    @Body() b: AdvanceVoteEventDto,
    @CurrentPrincipal() p: AuthPrincipal,
    @ClientMetadataParameter() c: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    return this.service.advance(p.userId, id, b.clientMutationId, c);
  }
  @Post(":id/autoplay")
  @HttpCode(HttpStatus.OK)
  @ApiOperation({
    summary:
      "Play the queue: start the #1 track and keep playing the live #1 as each song ends (host only)",
  })
  @ApiOkResponse({ type: AdvanceResponseDto })
  startAutoplay(
    @Param("id", ParseUUIDPipe) id: string,
    @Body() b: AdvanceVoteEventDto,
    @CurrentPrincipal() p: AuthPrincipal,
    @ClientMetadataParameter() c: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    return this.service.startAutoplay(p.userId, id, b.clientMutationId, c);
  }
  @Delete(":id/autoplay")
  @HttpCode(HttpStatus.OK)
  @ApiOperation({
    summary: "Stop queue playback and pause the device (host only)",
  })
  @ApiOkResponse({ type: QueueResponseDto })
  stopAutoplay(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() p: AuthPrincipal,
    @ClientMetadataParameter() c: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    return this.service.stopAutoplay(p.userId, id, c);
  }
  @Post(":id/advances/:advanceId/retry-playback")
  @HttpCode(HttpStatus.OK)
  @ApiOkResponse({ type: AdvanceResponseDto })
  retryPlayback(
    @Param("id", ParseUUIDPipe) id: string,
    @Param("advanceId", ParseUUIDPipe) advanceId: string,
    @CurrentPrincipal() p: AuthPrincipal,
    @ClientMetadataParameter() c: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    return this.service.retryPlayback(p.userId, id, advanceId, c);
  }
}
