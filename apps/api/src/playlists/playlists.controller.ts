import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  ParseUUIDPipe,
  Patch,
  Post,
} from "@nestjs/common";
import {
  ApiBearerAuth,
  ApiConflictResponse,
  ApiCreatedResponse,
  ApiNoContentResponse,
  ApiNotFoundResponse,
  ApiOkResponse,
  ApiParam,
  ApiTags,
} from "@nestjs/swagger";

import {
  CurrentPrincipal,
  type AuthPrincipal,
} from "../auth/guards/auth-principal";
import {
  AddPlaylistItemDto,
  CreatePlaylistDto,
  MovePlaylistItemDto,
  MovePlaylistItemBodyDto,
  PlaylistInvitationMutationDto,
  PlaylistInvitationResponseDto,
  PlaylistItemMutationBodyDto,
  PlaylistDiscoveryResponseDto,
  PlaylistMutationResponseDto,
  PlaylistResponseDto,
  RemovePlaylistItemDto,
  UpdatePlaylistDto,
} from "./playlists.dto";
import { PlaylistsService } from "./playlists.service";

@ApiTags("playlists")
@ApiBearerAuth()
@Controller({ path: "playlists", version: "1" })
export class PlaylistsController {
  constructor(private readonly service: PlaylistsService) {}

  @Post()
  @ApiCreatedResponse({ type: PlaylistResponseDto })
  create(
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() body: CreatePlaylistDto,
  ): Promise<unknown> {
    return this.service.create(principal.userId, body);
  }

  @Get("mine")
  @ApiOkResponse({ type: [PlaylistResponseDto] })
  mine(@CurrentPrincipal() principal: AuthPrincipal): Promise<unknown> {
    return this.service.list(principal.userId);
  }

  @Get("discover")
  @ApiOkResponse({ type: [PlaylistDiscoveryResponseDto] })
  discover(@CurrentPrincipal() principal: AuthPrincipal): Promise<unknown> {
    return this.service.discover(principal.userId);
  }

  @Get(":id")
  @ApiParam({ name: "id", type: String, format: "uuid" })
  @ApiOkResponse({ type: PlaylistResponseDto })
  @ApiNotFoundResponse({ description: "Private or unavailable playlist." })
  get(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<unknown> {
    return this.service.get(principal.userId, id);
  }

  @Patch(":id")
  @ApiParam({ name: "id", type: String, format: "uuid" })
  @ApiOkResponse({ type: PlaylistMutationResponseDto })
  @ApiConflictResponse({
    description: "Mutation ID reused or revision is stale.",
  })
  update(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() body: UpdatePlaylistDto,
  ): Promise<unknown> {
    return this.service.update(principal.userId, id, body);
  }

  @Delete(":id")
  @ApiParam({ name: "id", type: String, format: "uuid" })
  @HttpCode(HttpStatus.NO_CONTENT)
  @ApiNoContentResponse()
  remove(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<void> {
    return this.service.remove(principal.userId, id);
  }

  @Post(":id/invitations/:userId")
  @ApiParam({ name: "id", type: String, format: "uuid" })
  @ApiParam({ name: "userId", type: String, format: "uuid" })
  @HttpCode(HttpStatus.OK)
  @ApiOkResponse({ type: PlaylistMutationResponseDto })
  @ApiConflictResponse({
    description: "Mutation ID reused or revision is stale.",
  })
  invite(
    @Param("id", ParseUUIDPipe) id: string,
    @Param("userId", ParseUUIDPipe) userId: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() body: PlaylistInvitationMutationDto,
  ): Promise<unknown> {
    return this.service.invite(principal.userId, id, userId, body);
  }

  @Delete(":id/invitations/:userId")
  @ApiParam({ name: "id", type: String, format: "uuid" })
  @ApiParam({ name: "userId", type: String, format: "uuid" })
  @HttpCode(HttpStatus.OK)
  @ApiOkResponse({ type: PlaylistMutationResponseDto })
  @ApiConflictResponse({
    description: "Mutation ID reused or revision is stale.",
  })
  removeInvite(
    @Param("id", ParseUUIDPipe) id: string,
    @Param("userId", ParseUUIDPipe) userId: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() body: PlaylistInvitationMutationDto,
  ): Promise<unknown> {
    return this.service.removeInvite(principal.userId, id, userId, body);
  }

  @Get(":id/invitations")
  @ApiParam({ name: "id", type: String, format: "uuid" })
  @ApiOkResponse({ type: [PlaylistInvitationResponseDto] })
  listInvitations(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<unknown> {
    return this.service.listInvitations(principal.userId, id);
  }

  @Post(":id/items")
  @ApiParam({ name: "id", type: String, format: "uuid" })
  @HttpCode(HttpStatus.OK)
  @ApiOkResponse({ type: PlaylistMutationResponseDto })
  @ApiConflictResponse({
    description: "Mutation ID reused or revision is stale.",
  })
  add(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() body: AddPlaylistItemDto,
  ): Promise<unknown> {
    return this.service.add(principal.userId, id, body);
  }

  @Delete(":id/items/:itemId")
  @ApiParam({ name: "id", type: String, format: "uuid" })
  @ApiParam({ name: "itemId", type: String, format: "uuid" })
  @HttpCode(HttpStatus.OK)
  @ApiOkResponse({ type: PlaylistMutationResponseDto })
  @ApiConflictResponse({
    description: "Mutation ID reused or revision is stale.",
  })
  removeItem(
    @Param("id", ParseUUIDPipe) id: string,
    @Param("itemId", ParseUUIDPipe) itemId: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() body: PlaylistItemMutationBodyDto,
  ): Promise<unknown> {
    const dto = Object.assign(new RemovePlaylistItemDto(), body, { itemId });
    return this.service.removeItem(principal.userId, id, dto);
  }

  @Post(":id/items/:itemId/move")
  @ApiParam({ name: "id", type: String, format: "uuid" })
  @ApiParam({ name: "itemId", type: String, format: "uuid" })
  @HttpCode(HttpStatus.OK)
  @ApiOkResponse({ type: PlaylistMutationResponseDto })
  @ApiConflictResponse({
    description: "Mutation ID reused or revision is stale.",
  })
  move(
    @Param("id", ParseUUIDPipe) id: string,
    @Param("itemId", ParseUUIDPipe) itemId: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() body: MovePlaylistItemBodyDto,
  ): Promise<unknown> {
    const dto = Object.assign(new MovePlaylistItemDto(), body, { itemId });
    return this.service.move(principal.userId, id, dto);
  }
}
