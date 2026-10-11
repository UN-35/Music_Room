import { ApiProperty, ApiPropertyOptional } from "@nestjs/swagger";
import {
  IsEmail,
  IsEnum,
  IsString,
  MaxLength,
  MinLength,
} from "class-validator";

const TOKEN_MAX_LENGTH = 512;

export class EmailPasswordDto {
  @ApiProperty({ example: "listener@example.com", maxLength: 320 })
  @IsEmail()
  @MaxLength(320)
  email!: string;

  @ApiProperty({ minLength: 12, maxLength: 128, writeOnly: true })
  @IsString()
  @MinLength(12)
  @MaxLength(128)
  password!: string;
}

export class RegistrationResponseDto {
  @ApiProperty()
  message!: string;

  @ApiProperty({
    readOnly: true,
    description: "Temporary proof for this registration attempt",
  })
  registrationProof!: string;
}

export class RegistrationVerificationDto {
  @ApiProperty({ writeOnly: true, maxLength: TOKEN_MAX_LENGTH })
  @IsString()
  @MinLength(40)
  @MaxLength(TOKEN_MAX_LENGTH)
  token!: string;

  @ApiProperty({ writeOnly: true, maxLength: TOKEN_MAX_LENGTH })
  @IsString()
  @MinLength(40)
  @MaxLength(TOKEN_MAX_LENGTH)
  registrationProof!: string;
}

export class EmailOnlyDto {
  @ApiProperty({ example: "listener@example.com", maxLength: 320 })
  @IsEmail()
  @MaxLength(320)
  email!: string;
}

export class ResendVerificationDto extends EmailOnlyDto {
  @ApiProperty({ writeOnly: true, maxLength: TOKEN_MAX_LENGTH })
  @IsString()
  @MinLength(40)
  @MaxLength(TOKEN_MAX_LENGTH)
  registrationProof!: string;
}

export class TokenDto {
  @ApiProperty({ writeOnly: true, maxLength: TOKEN_MAX_LENGTH })
  @IsString()
  @MinLength(40)
  @MaxLength(TOKEN_MAX_LENGTH)
  token!: string;
}

export class ResetPasswordDto extends TokenDto {
  @ApiProperty({ minLength: 12, maxLength: 128, writeOnly: true })
  @IsString()
  @MinLength(12)
  @MaxLength(128)
  newPassword!: string;
}

export class RefreshDto {
  @ApiProperty({ writeOnly: true, maxLength: TOKEN_MAX_LENGTH })
  @IsString()
  @MinLength(40)
  @MaxLength(TOKEN_MAX_LENGTH)
  refreshToken!: string;
}

export class LogoutRefreshDto extends RefreshDto {}

export enum GoogleAuthIntent {
  SignIn = "sign_in",
  Register = "register",
}

export class GoogleAuthDto {
  @ApiProperty({ writeOnly: true, description: "Google-issued ID token" })
  @IsString()
  @MinLength(20)
  @MaxLength(8_192)
  idToken!: string;

  @ApiProperty({ enum: GoogleAuthIntent })
  @IsEnum(GoogleAuthIntent)
  intent!: GoogleAuthIntent;
}

export class LinkGoogleDto {
  @ApiProperty({ writeOnly: true, description: "Fresh Google-issued ID token" })
  @IsString()
  @MinLength(20)
  @MaxLength(8_192)
  idToken!: string;

  @ApiProperty({ minLength: 12, maxLength: 128, writeOnly: true })
  @IsString()
  @MinLength(12)
  @MaxLength(128)
  currentPassword!: string;
}

export class UnlinkGoogleDto {
  @ApiProperty({ minLength: 12, maxLength: 128, writeOnly: true })
  @IsString()
  @MinLength(12)
  @MaxLength(128)
  currentPassword!: string;
}

export class MessageResponseDto {
  @ApiProperty({
    example: "If the account can be processed, an email will be sent.",
  })
  message!: string;
}

export class UserIdentityDto {
  @ApiProperty({ format: "uuid" })
  id!: string;

  @ApiProperty({ example: "listener@example.com" })
  email!: string;

  @ApiProperty()
  emailVerified!: boolean;

  @ApiProperty({ enum: ["active", "disabled"] })
  status!: string;

  @ApiProperty()
  hasPassword!: boolean;

  @ApiProperty()
  googleLinked!: boolean;
}

export class AuthTokensDto {
  @ApiProperty({ writeOnly: true })
  accessToken!: string;

  @ApiProperty({ writeOnly: true })
  refreshToken!: string;

  @ApiProperty({ example: 900 })
  expiresIn!: number;

  @ApiProperty({ type: UserIdentityDto })
  user!: UserIdentityDto;
}

export class SessionDto {
  @ApiProperty({ format: "uuid" })
  id!: string;

  @ApiProperty()
  installationId!: string;

  @ApiProperty()
  platform!: string;

  @ApiProperty()
  device!: string;

  @ApiProperty()
  appVersion!: string;

  @ApiProperty({ format: "date-time" })
  createdAt!: Date;

  @ApiProperty({ format: "date-time" })
  lastUsedAt!: Date;

  @ApiProperty({ format: "date-time" })
  expiresAt!: Date;

  @ApiPropertyOptional({ format: "date-time", nullable: true })
  revokedAt!: Date | null;

  @ApiProperty({
    description: "True only for the access-token session making this request",
  })
  current!: boolean;

  @ApiProperty({ enum: ["active", "revoked", "expired"] })
  status!: "active" | "revoked" | "expired";
}

export class SessionListDto {
  @ApiProperty({ type: [SessionDto] })
  sessions!: SessionDto[];
}

export class RevokeOtherSessionsResultDto {
  @ApiProperty({ example: 2 })
  revokedCount!: number;
}

export class ApiErrorDto {
  @ApiProperty({ example: 401 })
  statusCode!: number;

  @ApiProperty({ example: "INVALID_CREDENTIALS" })
  code!: string;

  @ApiProperty({ example: "Email or password is incorrect." })
  message!: string;

  @ApiProperty({ example: "01921f16-d5cf-7c9c-a2cc-c5dd9f6f5842" })
  requestId!: string;

  @ApiPropertyOptional({
    type: "array",
    items: {
      type: "object",
      properties: {
        field: { type: "string" },
        code: { type: "string" },
        message: { type: "string" },
      },
      required: ["field", "code", "message"],
    },
  })
  fieldErrors?: Array<{ field: string; code: string; message: string }>;
}
