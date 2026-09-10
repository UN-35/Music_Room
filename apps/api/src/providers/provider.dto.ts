import { ApiProperty, ApiPropertyOptional } from "@nestjs/swagger";
import {
  IsIn,
  IsOptional,
  IsString,
  IsUUID,
  MaxLength,
  MinLength,
} from "class-validator";

export class TrackSearchQueryDto {
  @ApiProperty({ minLength: 2, maxLength: 120 })
  @IsString()
  @MinLength(2)
  @MaxLength(120)
  q!: string;
}

export class ProviderConnectionDto {
  @ApiProperty({ enum: ["demo", "spotify"] })
  @IsIn(["demo", "spotify"])
  provider!: "demo" | "spotify";
}

export class ProviderConnectionResponseDto {
  @ApiProperty() id!: string;
  @ApiProperty() provider!: string;
  @ApiProperty() status!: string;
  @ApiProperty({ type: [String] }) scopes!: string[];
  @ApiPropertyOptional() providerSubject?: string;
}

export class InstallationResponseDto {
  @ApiProperty() id!: string;
  @ApiProperty() installationId!: string;
  @ApiProperty() platform!: string;
  @ApiProperty() appVersion!: string;
  @ApiProperty() deviceDescription!: string;
  @ApiProperty() active!: boolean;
  @ApiProperty() lastSeenAt!: string;
}

export class TrackResponseDto {
  @ApiProperty() id!: string;
  @ApiProperty() title!: string;
  @ApiProperty({ type: [String] }) artists!: string[];
  @ApiPropertyOptional() durationMs?: number;
  @ApiPropertyOptional() explicit?: boolean;
  @ApiProperty() provider!: string;
  @ApiPropertyOptional() providerTrackId?: string | null;
}

export class PlaybackDeviceResponseDto {
  @ApiProperty() id!: string;
  @ApiProperty() provider!: string;
  @ApiProperty() displayName!: string;
  @ApiProperty() providerDeviceId!: string;
  @ApiProperty() deviceType!: string;
  @ApiProperty() isAvailable!: boolean;
  @ApiProperty() canPlay!: boolean;
  @ApiPropertyOptional() lastSyncError?: string;
  @ApiPropertyOptional() playbackStatus?: string;
  @ApiPropertyOptional() canonicalTrackId?: string;
  @ApiProperty() positionMs!: number;
}

export class PlaybackCommandDto {
  @ApiProperty({ enum: ["play", "pause", "resume", "stop", "next"] })
  @IsIn(["play", "pause", "resume", "stop", "next"])
  action!: "play" | "pause" | "resume" | "stop" | "next";
  @ApiPropertyOptional()
  @IsOptional()
  @IsUUID()
  trackId?: string;
}
