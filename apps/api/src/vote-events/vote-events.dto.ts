import { ApiProperty, ApiPropertyOptional } from "@nestjs/swagger";
import { Type } from "class-transformer";
import {
  IsEnum,
  IsISO8601,
  IsLatitude,
  IsLongitude,
  IsNumber,
  IsOptional,
  IsPositive,
  IsString,
  IsUUID,
  ValidateNested,
  Length,
  Max,
  Min,
} from "class-validator";
import type {
  VoteVisibility,
  VotingPolicy,
} from "./entities/vote-event.entity";
export class LocationDto {
  @ApiProperty() @IsLatitude() latitude!: number;
  @ApiProperty() @IsLongitude() longitude!: number;
  @ApiProperty() @IsNumber() @Min(0) accuracy!: number;
  @ApiProperty() @IsISO8601() capturedAt!: string;
}
export class CreateVoteEventDto {
  @ApiProperty({ minLength: 1, maxLength: 160 })
  @IsString()
  @Length(1, 160)
  title!: string;
  @ApiPropertyOptional({ enum: ["public", "private"], default: "public" })
  @IsOptional()
  @IsEnum(["public", "private"])
  visibility: VoteVisibility = "public";
  @ApiPropertyOptional({
    enum: ["everyone", "invited_only", "location_and_time"],
    default: "everyone",
  })
  @IsOptional()
  @IsEnum(["everyone", "invited_only", "location_and_time"])
  votingPolicy: VotingPolicy = "everyone";
  @ApiPropertyOptional() @IsOptional() @IsUUID() playbackDeviceId?: string;
  @ApiPropertyOptional()
  @IsOptional()
  @IsNumber()
  @Min(-90)
  @Max(90)
  centerLatitude?: number;
  @ApiPropertyOptional()
  @IsOptional()
  @IsNumber()
  @Min(-180)
  @Max(180)
  centerLongitude?: number;
  @ApiPropertyOptional()
  @IsOptional()
  @IsNumber()
  @IsPositive()
  radiusMeters?: number;
  @ApiPropertyOptional() @IsOptional() @IsISO8601() startsAt?: string;
  @ApiPropertyOptional() @IsOptional() @IsISO8601() endsAt?: string;
  @ApiPropertyOptional({ default: 120 })
  @IsOptional()
  @IsNumber()
  @IsPositive()
  locationFreshnessSeconds?: number;
  @ApiPropertyOptional({ default: 100 })
  @IsOptional()
  @IsNumber()
  @IsPositive()
  maxAccuracyMeters?: number;
}
export class UpdateVoteEventDto {
  @ApiPropertyOptional({ minLength: 1, maxLength: 160 })
  @IsOptional()
  @IsString()
  @Length(1, 160)
  title?: string;
  @ApiPropertyOptional({ enum: ["public", "private"] })
  @IsOptional()
  @IsEnum(["public", "private"])
  visibility?: VoteVisibility;
  @ApiPropertyOptional({
    enum: ["everyone", "invited_only", "location_and_time"],
  })
  @IsOptional()
  @IsEnum(["everyone", "invited_only", "location_and_time"])
  votingPolicy?: VotingPolicy;
  /** One of the host's playback devices, or null to remove the device. */
  @ApiPropertyOptional({ format: "uuid", nullable: true, type: String })
  @IsOptional()
  @IsUUID()
  playbackDeviceId?: string | null;
}
export class SuggestTrackDto {
  @ApiProperty() @IsUUID() canonicalTrackId!: string;
  @ApiPropertyOptional({ type: LocationDto })
  @IsOptional()
  @Type(() => LocationDto)
  @ValidateNested()
  location?: LocationDto;
}
export class VoteDto {
  @ApiPropertyOptional({ type: LocationDto })
  @IsOptional()
  @Type(() => LocationDto)
  @ValidateNested()
  location?: LocationDto;
}
export class VoteEventResponseDto {
  @ApiProperty() id!: string;
  @ApiProperty() hostUserId!: string;
  @ApiProperty() title!: string;
  @ApiProperty() visibility!: string;
  @ApiProperty() votingPolicy!: string;
  @ApiPropertyOptional() playbackDeviceId!: string | null;
  @ApiProperty() status!: string;
  @ApiProperty() autoplayEnabled!: boolean;
}
export class SuggestionResponseDto {
  @ApiProperty() id!: string;
  @ApiProperty() canonicalTrackId!: string;
  @ApiProperty() suggesterUserId!: string;
  @ApiProperty() voteCount!: number;
  @ApiPropertyOptional() hasVoted?: boolean;
  @ApiProperty() status!: string;
  @ApiProperty() createdAt!: string;
}
export class QueueResponseDto {
  @ApiProperty({ type: [SuggestionResponseDto] })
  suggestions!: SuggestionResponseDto[];
  @ApiPropertyOptional() playbackStatus?: string;
  @ApiPropertyOptional() playbackError?: string | null;
  @ApiPropertyOptional() advanceId?: string;
  @ApiProperty() autoplayEnabled!: boolean;
  @ApiPropertyOptional({ type: SuggestionResponseDto, nullable: true })
  nowPlaying!: SuggestionResponseDto | null;
  @ApiPropertyOptional({ enum: ["playing", "paused"], nullable: true })
  nowPlayingStatus!: "playing" | "paused" | null;
}
export class AdvanceVoteEventDto {
  @ApiProperty() @IsUUID() clientMutationId!: string;
}
export class AdvanceResponseDto {
  @ApiProperty() advanceId!: string;
  @ApiProperty({ type: SuggestionResponseDto })
  selected!: SuggestionResponseDto;
  @ApiProperty() playbackStatus!: string;
  @ApiPropertyOptional() playbackError!: string | null;
  @ApiProperty({ type: QueueResponseDto }) queue!: QueueResponseDto;
}
export class PublicUserSummaryDto {
  @ApiProperty() id!: string;
  @ApiProperty() displayName!: string;
}
export class InvitationResponseDto {
  @ApiProperty() eventId!: string;
  @ApiProperty() createdAt!: string;
  @ApiProperty({ type: PublicUserSummaryDto }) user!: PublicUserSummaryDto;
}
