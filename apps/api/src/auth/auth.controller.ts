import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  ParseUUIDPipe,
  Post,
} from "@nestjs/common";
import {
  ApiAcceptedResponse,
  ApiBadRequestResponse,
  ApiBearerAuth,
  ApiConflictResponse,
  ApiCreatedResponse,
  ApiForbiddenResponse,
  ApiNoContentResponse,
  ApiOkResponse,
  ApiOperation,
  ApiTags,
  ApiTooManyRequestsResponse,
  ApiUnauthorizedResponse,
} from "@nestjs/swagger";

import {
  ClientMetadataParameter,
  type ClientMetadata,
} from "../common/request/client-metadata";
import {
  ApiErrorDto,
  AuthTokensDto,
  EmailOnlyDto,
  EmailPasswordDto,
  GoogleAuthDto,
  LinkGoogleDto,
  LogoutRefreshDto,
  MessageResponseDto,
  RefreshDto,
  RegistrationResponseDto,
  RegistrationVerificationDto,
  ResendVerificationDto,
  ResetPasswordDto,
  RevokeOtherSessionsResultDto,
  SessionListDto,
  UnlinkGoogleDto,
  UserIdentityDto,
} from "./dto/auth.dto";
import { CurrentPrincipal, type AuthPrincipal } from "./guards/auth-principal";
import { Public } from "./guards/public.decorator";
import { AuthService } from "./services/auth.service";
import { SessionService } from "./services/session.service";

@ApiTags("identity")
@Controller({ path: "auth", version: "1" })
export class AuthController {
  constructor(
    private readonly auth: AuthService,
    private readonly sessions: SessionService,
  ) {}

  @Public()
  @Post("register")
  @HttpCode(HttpStatus.ACCEPTED)
  @ApiOperation({ summary: "Create an email/password account" })
  @ApiAcceptedResponse({ type: RegistrationResponseDto })
  @ApiTooManyRequestsResponse({ type: ApiErrorDto })
  async register(
    @Body() input: EmailPasswordDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<RegistrationResponseDto> {
    return this.auth.register(input.email, input.password, client);
  }

  @Public()
  @Post("email/verify")
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: "Verify an email with a single-use token" })
  @ApiOkResponse({ type: MessageResponseDto })
  @ApiBadRequestResponse({ type: ApiErrorDto })
  async verifyEmail(
    @Body() input: RegistrationVerificationDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<MessageResponseDto> {
    return {
      message: await this.auth.verifyEmail(
        input.token,
        input.registrationProof,
        client,
      ),
    };
  }

  @Public()
  @Post("email/resend-verification")
  @HttpCode(HttpStatus.ACCEPTED)
  @ApiOperation({ summary: "Request another verification email" })
  @ApiAcceptedResponse({ type: MessageResponseDto })
  @ApiTooManyRequestsResponse({ type: ApiErrorDto })
  async resendVerification(
    @Body() input: ResendVerificationDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<MessageResponseDto> {
    return {
      message: await this.auth.resendVerification(
        input.email,
        input.registrationProof,
        client,
      ),
    };
  }

  @Public()
  @Post("login")
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: "Sign in with verified email and password" })
  @ApiOkResponse({ type: AuthTokensDto })
  @ApiUnauthorizedResponse({ type: ApiErrorDto })
  @ApiForbiddenResponse({ type: ApiErrorDto })
  @ApiTooManyRequestsResponse({ type: ApiErrorDto })
  login(
    @Body() input: EmailPasswordDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<AuthTokensDto> {
    return this.auth.login(input.email, input.password, client);
  }

  @Public()
  @Post("refresh")
  @HttpCode(HttpStatus.OK)
  @ApiOperation({
    summary: "Rotate a refresh token and issue a new access token",
  })
  @ApiOkResponse({ type: AuthTokensDto })
  @ApiUnauthorizedResponse({ type: ApiErrorDto })
  @ApiTooManyRequestsResponse({ type: ApiErrorDto })
  refresh(
    @Body() input: RefreshDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<AuthTokensDto> {
    return this.sessions.refresh(input.refreshToken, client);
  }

  @Public()
  @Post("password/request-reset")
  @HttpCode(HttpStatus.ACCEPTED)
  @ApiOperation({ summary: "Request a non-enumerating password reset email" })
  @ApiAcceptedResponse({ type: MessageResponseDto })
  @ApiTooManyRequestsResponse({ type: ApiErrorDto })
  async requestPasswordReset(
    @Body() input: EmailOnlyDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<MessageResponseDto> {
    return {
      message: await this.auth.requestPasswordReset(input.email, client),
    };
  }

  @Public()
  @Post("password/reset")
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: "Complete a single-use password reset" })
  @ApiOkResponse({ type: MessageResponseDto })
  @ApiBadRequestResponse({ type: ApiErrorDto })
  @ApiTooManyRequestsResponse({ type: ApiErrorDto })
  async resetPassword(
    @Body() input: ResetPasswordDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<MessageResponseDto> {
    return {
      message: await this.auth.resetPassword(
        input.token,
        input.newPassword,
        client,
      ),
    };
  }

  @Public()
  @Post("google")
  @HttpCode(HttpStatus.OK)
  @ApiOperation({
    summary: "Register or sign in with a verified Google identity",
  })
  @ApiOkResponse({ type: AuthTokensDto })
  @ApiUnauthorizedResponse({ type: ApiErrorDto })
  @ApiConflictResponse({ type: ApiErrorDto })
  googleAuthenticate(
    @Body() input: GoogleAuthDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<AuthTokensDto> {
    return this.auth.authenticateGoogle(input.idToken, input.intent, client);
  }

  @Get("me")
  @ApiBearerAuth()
  @ApiOperation({ summary: "Return the authenticated identity" })
  @ApiOkResponse({ type: UserIdentityDto })
  @ApiUnauthorizedResponse({ type: ApiErrorDto })
  me(@CurrentPrincipal() principal: AuthPrincipal): Promise<UserIdentityDto> {
    return this.auth.me(principal);
  }

  @Post("logout")
  @HttpCode(HttpStatus.NO_CONTENT)
  @ApiBearerAuth()
  @ApiOperation({ summary: "Revoke the current session" })
  @ApiNoContentResponse()
  async logout(
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    await this.sessions.logout(principal, client);
  }

  @Public()
  @Post("logout/refresh")
  @HttpCode(HttpStatus.NO_CONTENT)
  @ApiOperation({ summary: "Revoke a session using its current refresh token" })
  @ApiNoContentResponse()
  @ApiBadRequestResponse({ type: ApiErrorDto })
  async logoutWithRefresh(
    @Body() input: LogoutRefreshDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    await this.sessions.logoutByRefresh(input.refreshToken, client);
  }

  @Get("sessions")
  @ApiBearerAuth()
  @ApiOperation({ summary: "List the current user's session families" })
  @ApiOkResponse({ type: SessionListDto })
  async listSessions(
    @CurrentPrincipal() principal: AuthPrincipal,
  ): Promise<SessionListDto> {
    return { sessions: await this.sessions.list(principal) };
  }

  @Post("sessions/revoke-others")
  @HttpCode(HttpStatus.OK)
  @ApiBearerAuth()
  @ApiOperation({
    summary: "Revoke every session family except the current session",
  })
  @ApiOkResponse({ type: RevokeOtherSessionsResultDto })
  async revokeOtherSessions(
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<RevokeOtherSessionsResultDto> {
    return this.sessions.revokeOthers(principal, client);
  }

  @Delete("sessions/:sessionId")
  @HttpCode(HttpStatus.NO_CONTENT)
  @ApiBearerAuth()
  @ApiOperation({ summary: "Revoke one owned session family" })
  @ApiNoContentResponse()
  @ApiConflictResponse({ type: ApiErrorDto })
  async revokeSession(
    @CurrentPrincipal() principal: AuthPrincipal,
    @Param("sessionId", ParseUUIDPipe) sessionId: string,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<void> {
    await this.sessions.revoke(principal, sessionId, client);
  }

  @Post("google/link")
  @ApiBearerAuth()
  @ApiOperation({
    summary: "Explicitly link Google after password confirmation",
  })
  @ApiCreatedResponse({ type: UserIdentityDto })
  @ApiConflictResponse({ type: ApiErrorDto })
  linkGoogle(
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() input: LinkGoogleDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<UserIdentityDto> {
    return this.auth.linkGoogle(
      principal,
      input.idToken,
      input.currentPassword,
      client,
    );
  }

  @Delete("google/link")
  @ApiBearerAuth()
  @ApiOperation({ summary: "Unlink Google while retaining password login" })
  @ApiOkResponse({ type: UserIdentityDto })
  @ApiConflictResponse({ type: ApiErrorDto })
  unlinkGoogle(
    @CurrentPrincipal() principal: AuthPrincipal,
    @Body() input: UnlinkGoogleDto,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<UserIdentityDto> {
    return this.auth.unlinkGoogle(principal, input.currentPassword, client);
  }
}
