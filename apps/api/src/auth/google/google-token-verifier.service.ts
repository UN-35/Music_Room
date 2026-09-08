import {
  Injectable,
  ServiceUnavailableException,
  UnauthorizedException,
} from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { OAuth2Client } from "google-auth-library";

import type {
  GoogleIdentityVerifier,
  VerifiedGoogleIdentity,
} from "./google-identity-verifier";

@Injectable()
export class GoogleTokenVerifierService implements GoogleIdentityVerifier {
  private readonly client = new OAuth2Client();
  private readonly audiences: string[];

  constructor(config: ConfigService) {
    this.audiences = [
      config.get<string>("GOOGLE_ANDROID_CLIENT_ID"),
      config.get<string>("GOOGLE_IOS_CLIENT_ID"),
      config.get<string>("GOOGLE_WEB_CLIENT_ID"),
    ].filter((value): value is string => Boolean(value));
  }

  async verify(idToken: string): Promise<VerifiedGoogleIdentity> {
    if (this.audiences.length === 0) {
      throw new ServiceUnavailableException({
        code: "GOOGLE_AUTH_NOT_CONFIGURED",
        message: "Google authentication is not configured.",
      });
    }

    try {
      const ticket = await this.client.verifyIdToken({
        idToken,
        audience: this.audiences,
      });
      const payload = ticket.getPayload();
      if (!payload?.sub || !payload.email || payload.email_verified !== true) {
        throw new Error("Google token is missing a verified identity");
      }
      return {
        subject: payload.sub,
        email: payload.email,
        emailVerified: true,
      };
    } catch (error: unknown) {
      if (error instanceof ServiceUnavailableException) throw error;
      throw new UnauthorizedException({
        code: "INVALID_GOOGLE_CREDENTIAL",
        message: "Google authentication failed.",
      });
    }
  }
}
