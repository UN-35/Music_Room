import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  ParseUUIDPipe,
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
  CurrentPrincipal,
  type AuthPrincipal,
} from "../auth/guards/auth-principal";
import {
  ClientMetadataParameter,
  type ClientMetadata,
} from "../common/request/client-metadata";
import {
  PlaybackCommandDto,
  PlaybackDeviceResponseDto,
  ProviderConnectionDto,
  ProviderConnectionResponseDto,
  TrackSearchQueryDto,
  TrackResponseDto,
  InstallationResponseDto,
} from "./provider.dto";
import { ProvidersService } from "./providers.service";

@ApiTags("catalog", "providers", "devices")
@ApiBearerAuth()
@Controller({ path: "", version: "1" })
export class ProvidersController {
  constructor(private readonly providers: ProvidersService) {}

  @Get("catalog/tracks/search")
  @ApiOperation({ summary: "Search the credential-free DemoProvider catalog" })
  @ApiOkResponse({ type: [TrackResponseDto] })
  search(
    @Query() input: TrackSearchQueryDto,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<Record<string, unknown>[]> {
    return this.providers.searchTracks(principal.userId, input.q, client);
  }

  @Get("catalog/tracks/:id")
  @ApiOperation({ summary: "Read a canonical track" })
  @ApiOkResponse({ type: TrackResponseDto })
  track(
    @Param("id", ParseUUIDPipe) id: string,
  ): Promise<Record<string, unknown>> {
    return this.providers.track(id);
  }

  @Get("providers/connections")
  @ApiOkResponse({ type: [ProviderConnectionResponseDto] })
  connections(
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<Record<string, unknown>[]> {
    return this.providers.listConnections(principal.userId);
  }

  @Post("providers/connections")
  @ApiOperation({ summary: "Connect an available music provider" })
  @ApiCreatedResponse({ type: ProviderConnectionResponseDto })
  connect(
    @Body() input: ProviderConnectionDto,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    return this.providers.connect(principal.userId, input.provider, client);
  }

  @Delete("providers/connections/:id")
  @ApiNoContentResponse()
  @HttpCode(HttpStatus.NO_CONTENT)
  disconnect(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.providers.disconnect(principal.userId, id, client);
  }

  @Post("installations/me")
  @ApiOperation({ summary: "Register or refresh this mobile installation" })
  @ApiCreatedResponse({ type: InstallationResponseDto })
  installation(
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    return this.providers.registerInstallation(principal.userId, client);
  }

  @Get("installations/me")
  @ApiOkResponse({ type: [InstallationResponseDto] })
  installations(
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<Record<string, unknown>[]> {
    return this.providers.listInstallations(principal.userId);
  }

  @Post("providers/connections/:id/devices/sync")
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: "Synchronize provider playback devices" })
  @ApiOkResponse({ type: [PlaybackDeviceResponseDto] })
  sync(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<Record<string, unknown>[]> {
    return this.providers.syncDevices(principal.userId, id, client);
  }

  @Get("playback-devices")
  @ApiOkResponse({ type: [PlaybackDeviceResponseDto] })
  devices(
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<Record<string, unknown>[]> {
    return this.providers.listDevices(principal.userId);
  }

  @Get("playback-devices/:id")
  @ApiOkResponse({ type: PlaybackDeviceResponseDto })
  device(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<Record<string, unknown>> {
    return this.providers.device(principal.userId, id);
  }

  @Post("playback-devices/:id/commands")
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: "Control a provider-neutral playback device" })
  @ApiOkResponse({ type: PlaybackDeviceResponseDto })
  command(
    @Param("id", ParseUUIDPipe) id: string,
    @Body() input: PlaybackCommandDto,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    return this.providers.command(principal.userId, id, input, client);
  }
}
