import {
  Controller,
  Get,
  Post,
  Query,
  Res,
  ServiceUnavailableException,
  Header,
} from "@nestjs/common";
import { ApiBearerAuth, ApiOperation, ApiTags } from "@nestjs/swagger";
import type { Response } from "express";
import { Public } from "../auth/guards/public.decorator";
import {
  CurrentPrincipal,
  type AuthPrincipal,
} from "../auth/guards/auth-principal";
import {
  ClientMetadataParameter,
  type ClientMetadata,
} from "../common/request/client-metadata";
import { SpotifyAccountsService } from "./spotify-accounts.service";
import { ProviderRegistry } from "./provider.registry";

@ApiTags("providers")
@Controller({ path: "providers", version: "1" })
export class SpotifyController {
  constructor(
    private readonly spotify: SpotifyAccountsService,
    private readonly registry: ProviderRegistry,
  ) {}

  @Get("config")
  @ApiBearerAuth()
  @ApiOperation({
    summary: "Read the selected music provider and configuration status",
  })
  configuration(): { provider: string; configured: boolean } {
    return {
      provider: this.registry.activeProvider,
      configured:
        this.registry.activeProvider === "demo" || this.spotify.configured,
    };
  }

  @Post("spotify/authorize")
  @Header("Cache-Control", "no-store")
  @ApiBearerAuth()
  @ApiOperation({
    summary: "Start a Spotify connection for the signed-in account",
  })
  authorize(
    @CurrentPrincipal() principal: AuthPrincipal,
    @ClientMetadataParameter() client: ClientMetadata,
  ): Promise<{ authorizationUrl: string }> {
    this.assertEnabled();
    return this.spotify.authorize(principal, client);
  }

  @Get("spotify/callback")
  @Public()
  @ApiOperation({
    summary: "Complete Spotify authorization using a single-use state",
  })
  async callback(
    @Query("state") state: string | undefined,
    @Query("code") code: string | undefined,
    @Query("error") error: string | undefined,
    @ClientMetadataParameter() client: ClientMetadata,
    @Res() response: Response,
  ): Promise<void> {
    this.assertEnabled();
    response.setHeader("Cache-Control", "no-store");
    response.setHeader("Referrer-Policy", "no-referrer");
    let success = false;
    try {
      if (
        typeof state !== "string" ||
        (code !== undefined && typeof code !== "string") ||
        (error !== undefined && typeof error !== "string")
      )
        throw new Error("Invalid callback");
      await this.spotify.callback(state, code, Boolean(error), client);
      success = true;
    } catch {
      // Do not reflect OAuth codes, tokens, state, or upstream error details.
    }
    response
      .status(success ? 200 : 400)
      .type("html")
      .send(
        `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Music Room · Spotify</title><body style="background:#15171b;color:#fff;font:16px system-ui;padding:48px;max-width:520px;margin:auto"><h1>${success ? "Spotify connected" : "Spotify connection incomplete"}</h1><p>${success ? "Return to Music Room and sync your devices. You can close this tab." : "The request expired, was cancelled, or Spotify could not grant access. Return to Music Room to try again. Check the app’s test-user list and Spotify configuration if this continues."}</p></body></html>`,
      );
  }

  private assertEnabled(): void {
    if (this.registry.activeProvider !== "spotify")
      throw new ServiceUnavailableException({
        code: "PROVIDER_UNSUPPORTED",
        message: "Spotify is not the selected music provider.",
      });
  }
}
