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
  ApiAcceptedResponse,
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
  ControllableDeviceResponseDto,
  CurrentPlaybackResponseDto,
  ControlCommandResponseDto,
  ControlGrantResponseDto,
  ControlHistoryQueryDto,
  CreateControlGrantDto,
  SubmitControlCommandDto,
  UpdateControlGrantDto,
} from "./control.dto";
import { ControlService } from "./control.service";

@ApiTags("control")
@ApiBearerAuth()
@Controller({ path: "control", version: "1" })
export class ControlController {
  constructor(private readonly control: ControlService) {}

  @Get("devices")
  @ApiOperation({ summary: "List owned and delegated controllable devices" })
  @ApiOkResponse({ type: [ControllableDeviceResponseDto] })
  devices(
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<Record<string, unknown>[]> {
    return this.control.listControllableDevices(principal.userId);
  }

  @Get("devices/:id/playback")
  @ApiOperation({
    summary: "Read live playback for an owned or delegated device",
  })
  @ApiOkResponse({ type: CurrentPlaybackResponseDto })
  playback(
    @CurrentPrincipal() principal: AuthPrincipal,
    @Param("id", ParseUUIDPipe) id: string,
  ): Promise<Record<string, unknown>> {
    return this.control.currentPlayback(principal.userId, id);
  }

  @Post("grants")
  @ApiCreatedResponse({ type: ControlGrantResponseDto })
  createGrant(
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() input: CreateControlGrantDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    return this.control.createGrant(principal.userId, input, client);
  }

  @Get("grants/issued")
  @ApiOkResponse({ type: [ControlGrantResponseDto] })
  issued(
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<Record<string, unknown>[]> {
    return this.control.listIssued(principal.userId);
  }

  @Get("grants/shared")
  @ApiOkResponse({ type: [ControlGrantResponseDto] })
  shared(
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<Record<string, unknown>[]> {
    return this.control.listShared(principal.userId);
  }

  @Patch("grants/:id")
  @ApiOkResponse({ type: ControlGrantResponseDto })
  updateGrant(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() input: UpdateControlGrantDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    return this.control.updateGrant(principal.userId, id, input, client);
  }

  @Delete("grants/:id")
  @HttpCode(HttpStatus.NO_CONTENT)
  @ApiNoContentResponse()
  revokeGrant(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    return this.control.revokeGrant(principal.userId, id, client);
  }

  @Post("devices/:deviceId/commands")
  @HttpCode(HttpStatus.ACCEPTED)
  @ApiAcceptedResponse({ type: ControlCommandResponseDto })
  submit(
    @Param("deviceId", ParseUUIDPipe) deviceId: string,
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() input: SubmitControlCommandDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    return this.control.submitCommand(
      principal.userId,
      deviceId,
      input,
      client,
    );
  }

  @Get("commands")
  @ApiOkResponse({ type: [ControlCommandResponseDto] })
  history(
    @CurrentPrincipal() principal: AuthPrincipal,
    @Query() query: ControlHistoryQueryDto,
  ): Promise<Record<string, unknown>[]> {
    return this.control.history(principal.userId, query.deviceId);
  }

  @Get("commands/:id")
  @ApiOkResponse({ type: ControlCommandResponseDto })
  command(
    @Param("id", ParseUUIDPipe) id: string,
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<Record<string, unknown>> {
    return this.control.command(principal.userId, id);
  }
}
