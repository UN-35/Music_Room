import { Injectable } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import nodemailer, { type Transporter } from "nodemailer";

import type { EmailMessage, EmailSender } from "./email-sender";

@Injectable()
export class SmtpEmailService implements EmailSender {
  private readonly transporter: Transporter;
  private readonly from: string;

  constructor(config: ConfigService) {
    this.from = config.getOrThrow<string>("SMTP_FROM");
    const port = config.getOrThrow<number>("SMTP_PORT");
    const user = config.get<string>("SMTP_USER") ?? "";
    const pass = config.get<string>("SMTP_PASSWORD") ?? "";
    this.transporter = nodemailer.createTransport({
      host: config.getOrThrow<string>("SMTP_HOST"),
      port,
      // Port 465 is implicit TLS; other ports upgrade with STARTTLS when offered.
      secure: port === 465,
      ...(user ? { auth: { user, pass } } : {}),
    });
  }

  async send(message: EmailMessage): Promise<void> {
    await this.transporter.sendMail({ from: this.from, ...message });
  }
}
