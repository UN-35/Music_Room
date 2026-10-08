import { ApiProperty, ApiPropertyOptional } from "@nestjs/swagger";
import {
  ArrayNotEmpty,
  ArrayUnique,
  IsArray,
  IsIn,
  IsISO8601,
  IsOptional,
  IsUUID,
  ValidateIf,
} from "class-validator";

import { CONTROL_PERMISSIONS, type ControlPermission } from "./control.types";

export class CreateControlGrantDto {
  @ApiProperty({ format: "uuid" }) @IsUUID() granteeUserId!: string;
  @ApiProperty({ format: "uuid" }) @IsUUID() deviceId!: string;
  @ApiProperty({ enum: CONTROL_PERMISSIONS, isArray: true })
  @IsArray()
  @ArrayNotEmpty()
  @ArrayUnique()
  @IsIn(CONTROL_PERMISSIONS, { each: true })
  permissions!: ControlPermission[];
  @ApiPropertyOptional({ type: String, format: "date-time", nullable: true })
  @IsOptional()
  @ValidateIf((_object, value: unknown) => value !== null)
  @IsISO8601()
  expiresAt?: string | null;
}

export class UpdateControlGrantDto {
  @ApiPropertyOptional({ enum: CONTROL_PERMISSIONS, isArray: true })
  @IsOptional()
  @IsArray()
  @ArrayNotEmpty()
  @ArrayUnique()
  @IsIn(CONTROL_PERMISSIONS, { each: true })
  permissions?: ControlPermission[];
  @ApiPropertyOptional({ type: String, format: "date-time", nullable: true })
  @IsOptional()
  @ValidateIf((_object, value: unknown) => value !== null)
  @IsISO8601()
  expiresAt?: string | null;
}

export class SubmitControlCommandDto {
  @ApiProperty({ format: "uuid" }) @IsUUID() clientMutationId!: string;
  @ApiPropertyOptional({ format: "uuid" })
  @IsOptional()
  @IsUUID()
  grantId?: string;
  @ApiProperty({ enum: CONTROL_PERMISSIONS })
  @IsIn(CONTROL_PERMISSIONS)
  type!: ControlPermission;
  @ApiPropertyOptional({ format: "uuid" })
  @IsOptional()
  @IsUUID()
  trackId?: string;
}

export class ControlHistoryQueryDto {
  @ApiPropertyOptional({ format: "uuid" })
  @IsOptional()
  @IsUUID()
  deviceId?: string;
}

export class ControlGrantResponseDto {
  @ApiProperty() id!: string;
  @ApiProperty() ownerUserId!: string;
  @ApiProperty() granteeUserId!: string;
  @ApiProperty() providerConnectionId!: string;
  @ApiProperty() deviceId!: string;
  @ApiProperty() providerDeviceId!: string;
  @ApiProperty({ enum: CONTROL_PERMISSIONS, isArray: true })
  permissions!: string[];
  @ApiProperty({ type: String, nullable: true }) expiresAt!: string | null;
  @ApiProperty({ type: String, nullable: true }) revokedAt!: string | null;
  @ApiProperty() active!: boolean;
  @ApiProperty() createdAt!: string;
  @ApiProperty() updatedAt!: string;
}

export class ControllableDeviceResponseDto {
  @ApiProperty() id!: string;
  @ApiProperty() ownerUserId!: string;
  @ApiProperty() providerConnectionId!: string;
  @ApiProperty() provider!: string;
  @ApiProperty() displayName!: string;
  @ApiProperty() providerDeviceId!: string;
  @ApiProperty() deviceType!: string;
  @ApiProperty() isAvailable!: boolean;
  @ApiProperty({ enum: ["stopped", "playing", "paused"] })
  playbackStatus!: string;
  @ApiProperty({ type: String, nullable: true })
  canonicalTrackId!: string | null;
  @ApiProperty() positionMs!: number;
  @ApiProperty({ enum: ["owner", "grantee"] }) role!: string;
  @ApiProperty({ enum: CONTROL_PERMISSIONS, isArray: true })
  permissions!: string[];
  @ApiPropertyOptional() grantId?: string;
}

export class ControlCommandResponseDto {
  @ApiProperty() id!: string;
  @ApiProperty() ownerUserId!: string;
  @ApiProperty() actorUserId!: string;
  @ApiProperty({ type: String, nullable: true }) grantId!: string | null;
  @ApiProperty() providerConnectionId!: string;
  @ApiProperty() deviceId!: string;
  @ApiProperty({ enum: CONTROL_PERMISSIONS }) commandType!: string;
  @ApiProperty() payload!: Record<string, unknown>;
  @ApiProperty() sequence!: number;
  @ApiProperty() clientMutationId!: string;
  @ApiProperty({ enum: ["pending", "processing", "succeeded", "failed"] })
  status!: string;
  @ApiProperty({ type: String, nullable: true }) providerErrorCode!:
    string | null;
  @ApiProperty({ type: Object, nullable: true }) providerResult!: Record<
    string,
    unknown
  > | null;
  @ApiProperty() createdAt!: string;
  @ApiProperty({ type: String, nullable: true }) startedAt!: string | null;
  @ApiProperty({ type: String, nullable: true }) completedAt!: string | null;
}
