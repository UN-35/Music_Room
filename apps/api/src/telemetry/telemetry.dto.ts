import { ApiProperty } from "@nestjs/swagger";
import { Type } from "class-transformer";
import {
  ArrayMaxSize,
  ArrayMinSize,
  IsArray,
  IsIn,
  IsISO8601,
  Matches,
  ValidateNested,
} from "class-validator";

export const TELEMETRY_EVENT_TYPES = [
  "screen_view",
  "lifecycle",
  "interaction",
] as const;
export type TelemetryEventType = (typeof TELEMETRY_EVENT_TYPES)[number];

/** Stable lowercase codes only: free text could carry personal data into the log. */
export const TELEMETRY_NAME_PATTERN = /^[a-z][a-z0-9_.]{0,63}$/;
export const TELEMETRY_MAX_BATCH = 25;

export class TelemetryEventDto {
  @ApiProperty({ enum: TELEMETRY_EVENT_TYPES, example: "screen_view" })
  @IsIn(TELEMETRY_EVENT_TYPES)
  type!: TelemetryEventType;

  @ApiProperty({
    example: "playlists",
    pattern: TELEMETRY_NAME_PATTERN.source,
    description: "Stable action code such as a screen name or `app.resumed`.",
  })
  @Matches(TELEMETRY_NAME_PATTERN)
  name!: string;

  @ApiProperty({
    example: "2026-11-03T18:00:00.000Z",
    description: "Client clock; the server receive time is stored separately.",
  })
  @IsISO8601({ strict: true })
  occurredAt!: string;
}

export class TelemetryBatchDto {
  @ApiProperty({ type: [TelemetryEventDto], maxItems: TELEMETRY_MAX_BATCH })
  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(TELEMETRY_MAX_BATCH)
  @ValidateNested({ each: true })
  @Type(() => TelemetryEventDto)
  events!: TelemetryEventDto[];
}

export class TelemetryAcceptedDto {
  @ApiProperty({ example: 3 })
  accepted!: number;
}
