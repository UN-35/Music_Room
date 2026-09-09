import { ApiProperty, ApiPropertyOptional } from "@nestjs/swagger";
import {
  IsIn,
  IsOptional,
  IsString,
  MaxLength,
  MinLength,
} from "class-validator";

export class ProfilePatchDto {
  @ApiPropertyOptional({ maxLength: 80 })
  @IsOptional()
  @IsString()
  @MaxLength(80)
  publicDisplayName?: string;
  @ApiPropertyOptional({ maxLength: 500 })
  @IsOptional()
  @IsString()
  @MaxLength(500)
  publicBio?: string;
  @ApiPropertyOptional({ maxLength: 500 })
  @IsOptional()
  @IsString()
  @MaxLength(500)
  friendsNote?: string;
  @ApiPropertyOptional({ maxLength: 500 })
  @IsOptional()
  @IsString()
  @MaxLength(500)
  privateNote?: string;
}

export class PreferenceDto {
  @ApiProperty({ enum: ["genre", "artist", "track"] })
  @IsIn(["genre", "artist", "track"])
  kind!: "genre" | "artist" | "track";
  @ApiProperty({ maxLength: 160 })
  @IsString()
  @MinLength(1)
  @MaxLength(160)
  value!: string;
}

export class UserSearchQueryDto {
  @ApiProperty({ minLength: 2, maxLength: 80 })
  @IsString()
  @MinLength(2)
  @MaxLength(80)
  q!: string;
}

export class PublicProfileDto {
  @ApiProperty() displayName!: string;
  @ApiProperty() bio!: string;
}

export class FriendsProfileDto {
  @ApiProperty() note!: string;
}

export class PrivateProfileDto {
  @ApiProperty() note!: string;
  @ApiProperty() email!: string;
}

export class ProfileResponseDto {
  @ApiProperty() id!: string;
  @ApiProperty({ type: PublicProfileDto }) public!: PublicProfileDto;
  @ApiPropertyOptional({ type: FriendsProfileDto })
  friends?: FriendsProfileDto;
  @ApiPropertyOptional({ type: PrivateProfileDto })
  private?: PrivateProfileDto;
}

export class PublicUserSummaryDto {
  @ApiProperty() id!: string;
  @ApiProperty({ type: PublicProfileDto }) public!: PublicProfileDto;
}

export class RelationshipResponseDto {
  @ApiProperty() relationshipId!: string;
  @ApiProperty() otherUserId!: string;
  @ApiProperty({ type: ProfileResponseDto }) user!: ProfileResponseDto;
  @ApiProperty({ enum: ["pending", "accepted"] })
  status!: "pending" | "accepted";
}

export class PreferencesResponseDto {
  @ApiProperty({ type: [String] }) genres!: string[];
  @ApiProperty({ type: [String] }) artists!: string[];
  @ApiProperty({ type: [String] }) tracks!: string[];
}

export class TasteDiscoveryResponseDto extends PublicUserSummaryDto {
  @ApiProperty() overlapScore!: number;
  @ApiProperty() sharedCount!: number;
}

export class BlockedUserResponseDto extends PublicUserSummaryDto {}
