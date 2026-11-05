interface BrandedTokenEmail {
  readonly heading: string;
  readonly body: string;
  readonly token: string;
  readonly note: string;
  readonly button?: { readonly label: string; readonly url: string };
}

const BRAND_BACKGROUND = "#202728";
const PAGE_BACKGROUND = "#F2F5F5";
const CARD_BACKGROUND = "#FFFFFF";
const TOKEN_BACKGROUND = "#F0F4F5";
const TEXT_PRIMARY = "#1A2B32";
const TEXT_MUTED = "#5B6B72";
const BUTTON_BACKGROUND = "#315C6D";
const BUTTON_TEXT = "#FFFFFF";

export function buildTokenEmailHtml({
  heading,
  body,
  token,
  note,
  button,
}: BrandedTokenEmail): string {
  const buttonHtml = button
    ? `<tr><td style="padding: 28px 40px 0 40px;">
        <a href="${button.url}" style="display: inline-block; background-color: ${BUTTON_BACKGROUND}; color: ${BUTTON_TEXT}; font-family: 'Helvetica Neue', Helvetica, Arial, sans-serif; font-size: 15px; font-weight: 600; text-decoration: none; padding: 13px 32px; border-radius: 10px;">${button.label}</a>
      </td></tr>`
    : "";

  return `<!DOCTYPE html>
<html lang="en">
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>Music Room</title>
  </head>
  <body style="margin: 0; padding: 0; background-color: ${PAGE_BACKGROUND};">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background-color: ${PAGE_BACKGROUND};">
      <tr>
        <td align="center" style="padding: 32px 16px;">
          <table role="presentation" width="560" cellpadding="0" cellspacing="0" style="max-width: 560px; width: 100%; background-color: ${CARD_BACKGROUND}; border-radius: 16px; overflow: hidden; font-family: 'Helvetica Neue', Helvetica, Arial, sans-serif;">
            <tr>
              <td style="background-color: ${BRAND_BACKGROUND}; padding: 28px 40px;">
                <span style="color: #FFFFFF; font-size: 20px; font-weight: 700; letter-spacing: 0.3px;">&#9835; Music Room</span>
              </td>
            </tr>
            <tr>
              <td style="padding: 32px 40px 0 40px;">
                <h1 style="margin: 0; color: ${TEXT_PRIMARY}; font-size: 22px; font-weight: 700; line-height: 1.3;">${heading}</h1>
              </td>
            </tr>
            <tr>
              <td style="padding: 12px 40px 0 40px;">
                <p style="margin: 0; color: ${TEXT_MUTED}; font-size: 15px; line-height: 1.6;">${body}</p>
              </td>
            </tr>
            <tr>
              <td style="padding: 24px 40px 0 40px;">
                <div style="background-color: ${TOKEN_BACKGROUND}; border: 1px solid #D8E2E5; border-radius: 12px; padding: 16px 20px;">
                  <code style="display: block; color: ${TEXT_PRIMARY}; font-family: 'SFMono-Regular', Consolas, 'Liberation Mono', Menlo, monospace; font-size: 14px; line-height: 1.6; word-break: break-all;">${token}</code>
                </div>
              </td>
            </tr>
            ${buttonHtml}
            <tr>
              <td style="padding: 24px 40px 0 40px;">
                <p style="margin: 0; color: ${TEXT_MUTED}; font-size: 13px; line-height: 1.6;">${note}</p>
              </td>
            </tr>
            <tr>
              <td style="padding: 32px 40px;">
                <table role="presentation" width="100%" cellpadding="0" cellspacing="0">
                  <tr><td style="border-top: 1px solid #E4EBED;"></td></tr>
                  <tr>
                    <td style="padding-top: 16px;">
                      <p style="margin: 0; color: ${TEXT_MUTED}; font-size: 12px; line-height: 1.6;">You received this email because a Music Room account was created with this address. If this wasn't you, you can safely ignore it.</p>
                    </td>
                  </tr>
                </table>
              </td>
            </tr>
          </table>
        </td>
      </tr>
    </table>
  </body>
</html>`;
}

export function buildTokenEmailText({
  heading,
  body,
  token,
  note,
}: Omit<BrandedTokenEmail, "button">): string {
  return `${heading}\n\n${body}\n\n${token}\n\n${note}\n\nMusic Room`;
}
