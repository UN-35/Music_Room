import { Controller, Get, ServiceUnavailableException } from "@nestjs/common";
import {
  ApiOkResponse,
  ApiOperation,
  ApiServiceUnavailableResponse,
  ApiTags,
} from "@nestjs/swagger";

import { Public } from "../auth/guards/public.decorator";
import { HealthResponseDto, ReadinessResponseDto } from "./health.dto";
import { HealthService } from "./health.service";

@ApiTags("health")
@Public()
@Controller("health")
export class HealthController {
  constructor(private readonly healthService: HealthService) {}

  @Get()
  @ApiOperation({ summary: "Check whether the API process is alive" })
  @ApiOkResponse({ type: HealthResponseDto })
  getLiveness(): HealthResponseDto {
    return this.healthService.getLiveness();
  }

  @Get("ready")
  @ApiOperation({ summary: "Check required infrastructure dependencies" })
  @ApiOkResponse({ type: ReadinessResponseDto })
  @ApiServiceUnavailableResponse({ type: ReadinessResponseDto })
  async getReadiness(): Promise<ReadinessResponseDto> {
    const result = await this.healthService.getReadiness();
    if (result.checks.postgres !== "up") {
      throw new ServiceUnavailableException(result);
    }
    return result;
  }
}
