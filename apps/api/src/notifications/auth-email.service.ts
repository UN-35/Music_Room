import { Inject, Injectable } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";

import { EMAIL_SENDER, type EmailSender } from "./email-sender";

@Injectable()
export class AuthEmailService {
  private readonly apiPublicUrl: string;

  constructor(
    config: ConfigService,
    @Inject(EMAIL_SENDER) private readonly sender: EmailSender,
  ) {
    this.apiPublicUrl = config.getOrThrow<string>("API_PUBLIC_URL");
  }

  async sendVerification(email: string, token: string): Promise<void> {
    const url = `${this.apiPublicUrl}/v1/auth/email/verify`;
    await this.sender.send({
      to: email,
      subject: "Verify your Music Room email",
      text: `Verify your Music Room account by entering this token in the app:\n${token}\n\nEndpoint: ${url}\nThis token expires soon and can be used once.`,
      html: `<p>Verify your Music Room account by entering this token in the app:</p><p><code>${token}</code></p><p>Endpoint: ${url}</p><p>This token expires soon and can be used once.</p>`,
    });
  }

  async sendPasswordReset(email: string, token: string): Promise<void> {
    const url = `musicroom://reset-password?token=${encodeURIComponent(token)}`;
    await this.sender.send({
      to: email,
      subject: "Reset your Music Room password",
      text: `Reset your Music Room password using this token in the app:\n${token}\n\nDeep link: ${url}\nThis token expires soon and can be used once.`,
      html: `<p>Reset your Music Room password using this token in the app:</p><p><code>${token}</code></p><p><a href="${url}">Open Music Room</a></p><p>This token expires soon and can be used once.</p>`,
    });
  }
}
