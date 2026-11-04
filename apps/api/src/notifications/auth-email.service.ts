import { Inject, Injectable } from "@nestjs/common";

import { buildTokenEmailHtml, buildTokenEmailText } from "./branded-email";
import { EMAIL_SENDER, type EmailSender } from "./email-sender";

@Injectable()
export class AuthEmailService {
  constructor(@Inject(EMAIL_SENDER) private readonly sender: EmailSender) {}

  async sendVerification(email: string, token: string): Promise<void> {
    const heading = "Verify your email";
    const body =
      "Welcome to Music Room! Enter this token in the app to confirm your email address and activate your account.";
    const note =
      "This token expires soon and can only be used once. Never share it with anyone.";
    await this.sender.send({
      to: email,
      subject: "Verify your Music Room email",
      text: buildTokenEmailText({ heading, body, token, note }),
      html: buildTokenEmailHtml({ heading, body, token, note }),
    });
  }

  async sendPasswordReset(email: string, token: string): Promise<void> {
    const url = `musicroom://reset-password?token=${encodeURIComponent(token)}`;
    const heading = "Reset your password";
    const body =
      "We received a request to reset the password for your Music Room account. Enter this token in the app to choose a new password.";
    const note =
      "This token expires soon and can only be used once. If you didn't request a password reset, you can safely ignore this email.";
    await this.sender.send({
      to: email,
      subject: "Reset your Music Room password",
      text: buildTokenEmailText({ heading, body, token, note }),
      html: buildTokenEmailHtml({
        heading,
        body,
        token,
        note,
        button: { label: "Open Music Room", url },
      }),
    });
  }
}
