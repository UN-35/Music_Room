import { Module } from "@nestjs/common";

import { AuthEmailService } from "./auth-email.service";
import { EMAIL_SENDER } from "./email-sender";
import { SmtpEmailService } from "./smtp-email.service";

@Module({
  providers: [
    AuthEmailService,
    SmtpEmailService,
    { provide: EMAIL_SENDER, useExisting: SmtpEmailService },
  ],
  exports: [AuthEmailService, EMAIL_SENDER],
})
export class NotificationsModule {}
