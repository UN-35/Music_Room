import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  Patch,
  Post,
  Query,
} from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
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
  me(@CurrentPrincipal() principal: AuthPrincipal): Promise<JsonObject> {
    return this.social.profile(principal.userId, principal.userId);
  }

  @Get("users/:id/profile")
  other(
    @Param("id") id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<JsonObject> {
    return this.social.profile(id, principal.userId);
  }

  @Patch("users/me/profile")
  update(
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() input: ProfilePatchDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<JsonObject> {
    return this.social.updateProfile(principal.userId, input, client);
  }

  @Get("users/search")
  search(
    @Query() input: UserSearchQueryDto,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<JsonObjects> {
    return this.social.search(input.q, principal.userId, client);
  }

  @Post("friends/requests/:id")
  @HttpCode(HttpStatus.NO_CONTENT)
  request(
    @Param("id") id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.social.friendAction(principal.userId, id, "request", client);
  }

  @Post("friends/requests/:id/accept")
  @HttpCode(HttpStatus.NO_CONTENT)
  accept(
    @Param("id") id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.social.friendAction(principal.userId, id, "accept", client);
  }

  @Delete("friends/requests/:id")
  @HttpCode(HttpStatus.NO_CONTENT)
  cancel(
    @Param("id") id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.social.friendAction(principal.userId, id, "cancel", client);
  }

  @Delete("friends/:id")
  @HttpCode(HttpStatus.NO_CONTENT)
  remove(
    @Param("id") id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.social.friendAction(principal.userId, id, "remove", client);
  }

  @Get("friends")
  friends(@CurrentPrincipal() principal: AuthPrincipal): Promise<JsonObjects> {
    return this.social.relationships(principal.userId, "accepted");
  }

  @Get("friends/requests/incoming")
  incoming(@CurrentPrincipal() principal: AuthPrincipal): Promise<JsonObjects> {
    return this.social.relationships(principal.userId, "incoming");
  }

  @Get("friends/requests/outgoing")
  outgoing(@CurrentPrincipal() principal: AuthPrincipal): Promise<JsonObjects> {
    return this.social.relationships(principal.userId, "outgoing");
  }

  @Post("friends/blocks/:id")
  @HttpCode(HttpStatus.NO_CONTENT)
  block(
    @Param("id") id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.social.block(principal.userId, id, true, client);
  }

  @Delete("friends/blocks/:id")
  @HttpCode(HttpStatus.NO_CONTENT)
  unblock(
    @Param("id") id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.social.block(principal.userId, id, false, client);
  }

  @Get("preferences")
  preferences(
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<Record<string, string[]>> {
    return this.social.listPreferences(principal.userId);
  }

  @Post("preferences")
  addPreference(
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() input: PreferenceDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<Record<string, string[]>> {
    return this.social.changePreference(principal.userId, input, true, client);
  }

  @Delete("preferences")
  removePreference(
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() input: PreferenceDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<Record<string, string[]>> {
    return this.social.changePreference(principal.userId, input, false, client);
  }

  @Get("users/discovery/taste")
  taste(@CurrentPrincipal() principal: AuthPrincipal): Promise<JsonObjects> {
    return this.social.discovery(principal.userId);
  }
}
