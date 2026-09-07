import { ApiProperty } from "@nestjs/swagger";

export class HealthResponseDto {
  @ApiProperty({ example: "ok" })
  declare status: "ok";

  @ApiProperty({ example: "music-room-api" })
  declare service: string;

  @ApiProperty({ example: "0.1.0" })
  declare version: string;

  @ApiProperty({ example: "2026-09-07T12:00:00.000Z" })
  declare timestamp: string;
}

export class DependencyChecksDto {
  @ApiProperty({ enum: ["up", "down"], example: "up" })
  declare postgres: "up" | "down";

  @ApiProperty({ enum: ["up", "down"], example: "up" })
  declare redis: "up" | "down";
}

export class ReadinessResponseDto {
  @ApiProperty({ enum: ["ok", "degraded"], example: "ok" })
  declare status: "ok" | "degraded";

  @ApiProperty({ type: DependencyChecksDto })
  declare checks: DependencyChecksDto;
}
