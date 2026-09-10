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
  Query,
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
  ClientMetadataParameter,
  type ClientMetadata,
} from "../common/request/client-metadata";
import {
  CurrentPrincipal,
  type AuthPrincipal,
} from "../auth/guards/auth-principal";
import {
  ProfilePatchDto,
  PreferenceDto,
  PreferencesResponseDto,
  ProfileResponseDto,
  RelationshipResponseDto,
  BlockedUserResponseDto,
  PublicUserSummaryDto,
  TasteDiscoveryResponseDto,
  UserSearchQueryDto,
} from "./social.dto";
import { SocialService } from "./social.service";

type JsonObject = Record<string, unknown>;
type JsonObjects = JsonObject[];

@ApiTags("profiles", "friends", "preferences")
@ApiBearerAuth()
@Controller({ path: "", version: "1" })
export class SocialController {
  constructor(private readonly social: SocialService) {}

  @Get("users/me/profile")
  @ApiOperation({ summary: "Read my profile" })
  @ApiOkResponse({ type: ProfileResponseDto })
  me(@CurrentPrincipal() principal: AuthPrincipal): Promise<JsonObject> {
    return this.social.profile(principal.userId, principal.userId);
  }

  @Get("users/:id/profile")
  @ApiOperation({ summary: "Read a privacy-filtered profile" })
  @ApiOkResponse({ type: ProfileResponseDto })
  other(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<JsonObject> {
    return this.social.profile(id, principal.userId);
  }

  @Patch("users/me/profile")
  @ApiOperation({ summary: "Update my profile sections" })
  @ApiOkResponse({ type: ProfileResponseDto })
  update(
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() input: ProfilePatchDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<JsonObject> {
    return this.social.updateProfile(principal.userId, input, client);
  }

  @Get("users/search")
  @ApiOperation({ summary: "Search public user summaries" })
  @ApiOkResponse({ type: [PublicUserSummaryDto] })
  search(
    @Query() input: UserSearchQueryDto,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<JsonObjects> {
    return this.social.search(input.q, principal.userId, client);
  }

  @Post("friends/requests/:id")
  @ApiOperation({ summary: "Send a friend request by other user ID" })
  @ApiNoContentResponse()
  @HttpCode(HttpStatus.NO_CONTENT)
  request(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.social.friendAction(principal.userId, id, "request", client);
  }

  @Post("friends/requests/:id/accept")
  @ApiOperation({ summary: "Accept an incoming request by other user ID" })
  @ApiNoContentResponse()
  @HttpCode(HttpStatus.NO_CONTENT)
  accept(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.social.friendAction(principal.userId, id, "accept", client);
  }

  @Post("friends/requests/:id/reject")
  @ApiOperation({ summary: "Reject an incoming request by other user ID" })
  @ApiNoContentResponse()
  @HttpCode(HttpStatus.NO_CONTENT)
  reject(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.social.friendAction(principal.userId, id, "reject", client);
  }

  @Delete("friends/requests/:id/cancel")
  @ApiOperation({ summary: "Cancel an outgoing request by other user ID" })
  @ApiNoContentResponse()
  @HttpCode(HttpStatus.NO_CONTENT)
  cancel(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.social.friendAction(principal.userId, id, "cancel", client);
  }

  @Delete("friends/:id")
  @ApiOperation({ summary: "Remove an accepted friend by other user ID" })
  @ApiNoContentResponse()
  @HttpCode(HttpStatus.NO_CONTENT)
  remove(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.social.friendAction(principal.userId, id, "remove", client);
  }

  @Get("friends")
  @ApiOkResponse({ type: [RelationshipResponseDto] })
  friends(@CurrentPrincipal() principal: AuthPrincipal): Promise<JsonObjects> {
    return this.social.relationships(principal.userId, "accepted");
  }

  @Get("friends/requests/incoming")
  @ApiOkResponse({ type: [RelationshipResponseDto] })
  incoming(@CurrentPrincipal() principal: AuthPrincipal): Promise<JsonObjects> {
    return this.social.relationships(principal.userId, "incoming");
  }

  @Get("friends/requests/outgoing")
  @ApiOkResponse({ type: [RelationshipResponseDto] })
  outgoing(@CurrentPrincipal() principal: AuthPrincipal): Promise<JsonObjects> {
    return this.social.relationships(principal.userId, "outgoing");
  }

  @Post("friends/blocks/:id")
  @ApiOperation({ summary: "Block a user by user ID" })
  @ApiNoContentResponse()
  @HttpCode(HttpStatus.NO_CONTENT)
  block(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.social.block(principal.userId, id, true, client);
  }

  @Delete("friends/blocks/:id")
  @ApiOperation({ summary: "Unblock a user by user ID" })
  @ApiNoContentResponse()
  @HttpCode(HttpStatus.NO_CONTENT)
  unblock(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.social.block(principal.userId, id, false, client);
  }

  @Get("preferences")
  @ApiOkResponse({ type: PreferencesResponseDto })
  preferences(
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<Record<string, string[]>> {
    return this.social.listPreferences(principal.userId);
  }

  @Post("preferences")
  @ApiOperation({ summary: "Add a normalized music preference" })
  @ApiCreatedResponse({ type: PreferencesResponseDto })
  addPreference(
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() input: PreferenceDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<Record<string, string[]>> {
    return this.social.changePreference(principal.userId, input, true, client);
  }

  @Delete("preferences")
  @ApiOperation({ summary: "Remove a music preference" })
  @ApiOkResponse({ type: PreferencesResponseDto })
  removePreference(
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() input: PreferenceDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<Record<string, string[]>> {
    return this.social.changePreference(principal.userId, input, false, client);
  }

  @Get("users/discovery/taste")
  @ApiOkResponse({ type: [TasteDiscoveryResponseDto] })
  taste(@CurrentPrincipal() principal: AuthPrincipal): Promise<JsonObjects> {
    return this.social.discovery(principal.userId);
  }

  @Get("friends/blocks")
  @ApiOperation({ summary: "List users I blocked" })
  @ApiOkResponse({ type: [BlockedUserResponseDto] })
  blocked(@CurrentPrincipal() principal: AuthPrincipal): Promise<JsonObjects> {
    return this.social.blockedUsers(principal.userId);
  }
}
