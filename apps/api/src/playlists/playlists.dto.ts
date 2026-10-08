import { ApiProperty, ApiPropertyOptional } from "@nestjs/swagger";
import {
  IsIn,
  IsInt,
  IsOptional,
  IsString,
  IsUUID,
  Length,
  Matches,
  Min,
} from "class-validator";

export class PlaylistItemResponseDto {
  @ApiProperty() id!: string;
  @ApiProperty() canonicalTrackId!: string;
  @ApiProperty() title!: string;
  @ApiProperty({ type: [String] }) artists!: string[];
  @ApiProperty() position!: number;
  @ApiProperty() addedByUserId!: string;
  @ApiProperty() createdAt!: string;
}
export class PlaylistResponseDto {
  @ApiProperty() id!: string;
  @ApiProperty() ownerUserId!: string;
  @ApiProperty() title!: string;
  @ApiProperty({ type: String, nullable: true }) description!: string | null;
  @ApiProperty({ enum: ["public", "private"] }) visibility!: string;
  @ApiProperty({ enum: ["everyone", "invited_only"] }) editPolicy!: string;
  @ApiProperty() canEdit!: boolean;
  @ApiProperty() currentRevision!: number;
  @ApiProperty({ type: [PlaylistItemResponseDto] })
  items!: PlaylistItemResponseDto[];
  @ApiProperty() createdAt!: string;
  @ApiProperty() updatedAt!: string;
}
export class PlaylistTasteOverlapDto {
  @ApiProperty() score!: number;
  @ApiProperty() sharedCount!: number;
}
export class PlaylistDiscoveryResponseDto extends PlaylistResponseDto {
  @ApiProperty({ type: () => PlaylistTasteOverlapDto })
  tasteOverlap!: PlaylistTasteOverlapDto;
}
export class CreatePlaylistDto {
  @ApiProperty({ minLength: 1, maxLength: 160 })
  @IsString()
  @Length(1, 160)
  @Matches(/\S/)
  title!: string;
  @ApiPropertyOptional({ maxLength: 1000 })
  @IsOptional()
  @IsString()
  @Length(0, 1000)
  description?: string;
  @ApiPropertyOptional({ enum: ["public", "private"], default: "public" })
  @IsOptional()
  @IsIn(["public", "private"])
  visibility: "public" | "private" = "public";
  @ApiPropertyOptional({
    enum: ["everyone", "invited_only"],
    default: "everyone",
  })
  @IsOptional()
  @IsIn(["everyone", "invited_only"])
  editPolicy: "everyone" | "invited_only" = "everyone";
}
export class PlaylistMutationDto {
  @ApiProperty() @IsUUID() clientMutationId!: string;
  @ApiProperty() @IsInt() @Min(0) baseRevision!: number;
}
export class UpdatePlaylistDto extends PlaylistMutationDto {
  @ApiPropertyOptional({ minLength: 1, maxLength: 160 })
  @IsOptional()
  @IsString()
  @Length(1, 160)
  @Matches(/\S/)
  title?: string;

  @ApiPropertyOptional({ type: String, maxLength: 1000, nullable: true })
  @IsOptional()
  @IsString()
  @Length(0, 1000)
  description?: string | null;

  @ApiPropertyOptional({ enum: ["public", "private"] })
  @IsOptional()
  @IsIn(["public", "private"])
  visibility?: "public" | "private";

  @ApiPropertyOptional({ enum: ["everyone", "invited_only"] })
  @IsOptional()
  @IsIn(["everyone", "invited_only"])
  editPolicy?: "everyone" | "invited_only";
}
export class AddPlaylistItemDto extends PlaylistMutationDto {
  @ApiProperty() @IsUUID() canonicalTrackId!: string;
  @ApiPropertyOptional() @IsOptional() @IsInt() @Min(0) position?: number;
}
export class RemovePlaylistItemDto extends PlaylistMutationDto {
  @ApiProperty() @IsUUID() itemId!: string;
}
export class MovePlaylistItemDto extends PlaylistMutationDto {
  @ApiProperty() @IsUUID() itemId!: string;
  @ApiProperty() @IsInt() @Min(0) position!: number;
}
export class PlaylistInvitationMutationDto extends PlaylistMutationDto {}

export class PlaylistItemMutationBodyDto extends PlaylistMutationDto {}

export class MovePlaylistItemBodyDto extends PlaylistMutationDto {
  @ApiProperty() @IsInt() @Min(0) position!: number;
}

export class PlaylistMutationResponseDto {
  @ApiProperty() mutationId!: string;
  @ApiProperty() clientMutationId!: string;
  @ApiProperty() revision!: number;
  @ApiPropertyOptional({ type: PlaylistResponseDto })
  playlist?: PlaylistResponseDto;
  @ApiPropertyOptional({ type: PlaylistItemResponseDto })
  item?: PlaylistItemResponseDto;
  @ApiPropertyOptional() itemId?: string;
  @ApiPropertyOptional() position?: number;
  @ApiPropertyOptional() removed?: boolean;
  @ApiPropertyOptional() playlistId?: string;
  @ApiPropertyOptional() invitedUserId?: string;
}

export class PlaylistPublicProfileDto {
  @ApiProperty() displayName!: string;
  @ApiProperty() bio!: string;
}
export class PlaylistInviteeSummaryDto {
  @ApiProperty() id!: string;
  @ApiProperty({ type: () => PlaylistPublicProfileDto })
  public!: PlaylistPublicProfileDto;
}
export class PlaylistInvitationResponseDto {
  @ApiProperty() playlistId!: string;
  @ApiProperty() invitedUserId!: string;
  @ApiProperty() invitedByUserId!: string;
  @ApiProperty() createdAt!: string;
  @ApiProperty({ type: () => PlaylistInviteeSummaryDto })
  user!: PlaylistInviteeSummaryDto;
}
