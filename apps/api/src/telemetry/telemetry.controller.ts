import {
  Body,
  Controller,
  HttpCode,
  HttpStatus,
  Post,
  Req,
} from "@nestjs/common";
import {
  ApiAcceptedResponse,
  ApiBearerAuth,
  ApiOperation,
  ApiTags,
} from "@nestjs/swagger";

import type { AuthenticatedRequest } from "../auth/guards/auth-principal";
import { OptionalAuth } from "../auth/guards/public.decorator";
import {
  ClientMetadataParameter,
  type ClientMetadata,
} from "../common/request/client-metadata";
import { TelemetryAcceptedDto, TelemetryBatchDto } from "./telemetry.dto";
import { TelemetryService } from "./telemetry.service";

@ApiTags("telemetry")
@ApiBearerAuth()
@Controller({ path: "telemetry", version: "1" })
export class TelemetryController {
  constructor(private readonly telemetry: TelemetryService) {}

  @Post("events")
  @OptionalAuth()
  @HttpCode(HttpStatus.ACCEPTED)
  @ApiOperation({
    summary:
      "Record client-side actions (screen views, lifecycle, interactions)",
    description:
      "Logs app actions that do not otherwise reach the API. Anonymous calls are " +
      "accepted for pre-login screens; a supplied bearer token must be valid.",
  })
  @ApiAcceptedResponse({ type: TelemetryAcceptedDto })
  async record(
    @Body() input: TelemetryBatchDto,
    @Req() request: AuthenticatedRequest,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<TelemetryAcceptedDto> {
    const accepted = await this.telemetry.record(
      request.authPrincipal?.userId ?? null,
      input.events,
      client,
    );
    return { accepted };
  }
}
