import { OTP_EXPIRY_SECONDS } from './otp.js';

function escapeHtml(str) {
  return String(str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

/**
 * Builds the Trainz-branded HTML and plain-text OTP email content.
 */
export function buildOtpEmailTemplate({ otp, purpose = 'auto', recipientName = '', expiryMinutes = Math.round(OTP_EXPIRY_SECONDS / 60) }) {
  const safeOtp = escapeHtml(otp);
  const safeName = recipientName ? escapeHtml(recipientName.trim()) : '';

  const isSignup = purpose === 'signup';
  const isLogin = purpose === 'login';

  const heading = isSignup
    ? 'Verify your TRAIN Z account'
    : isLogin
      ? 'Your TRAIN Z sign-in code'
      : 'Your TRAIN Z verification code';

  const subject = isSignup
    ? `${otp} is your TRAIN Z signup code`
    : isLogin
      ? `${otp} is your TRAIN Z login code`
      : `${otp} is your TRAIN Z verification code`;

  const intro = safeName
    ? `Hi ${safeName}, use the 6-digit verification code below to continue to TRAIN Z.`
    : 'Use the 6-digit verification code below to securely continue to TRAIN Z.';

  const html = `<!DOCTYPE html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>${escapeHtml(subject)}</title>
  </head>
  <body style="margin:0;padding:0;background-color:#F4F5F7;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#111111;">
    <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="background-color:#F4F5F7;padding:32px 16px;">
      <tr>
        <td align="center">
          <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="max-width:520px;background-color:#FFFFFF;border-radius:20px;overflow:hidden;border:1px solid #E8EAEE;">
            <!-- Header -->
            <tr>
              <td style="background-color:#111111;padding:28px 32px;text-align:left;">
                <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0">
                  <tr>
                    <td>
                      <span style="font-size:20px;font-weight:800;letter-spacing:1.4px;color:#FFFFFF;">TRAIN</span>
                      <span style="font-size:20px;font-weight:800;letter-spacing:1.4px;color:#C8F135;">Z</span>
                    </td>
                    <td align="right">
                      <span style="display:inline-block;background-color:rgba(200,241,53,0.14);color:#C8F135;font-size:10px;font-weight:700;letter-spacing:1px;padding:5px 10px;border-radius:999px;text-transform:uppercase;">
                        Security Code
                      </span>
                    </td>
                  </tr>
                </table>
              </td>
            </tr>

            <!-- Body -->
            <tr>
              <td style="padding:36px 32px 28px 32px;">
                <h1 style="margin:0 0 12px 0;font-size:22px;line-height:1.3;font-weight:700;color:#111111;">
                  ${escapeHtml(heading)}
                </h1>
                <p style="margin:0 0 28px 0;font-size:14px;line-height:1.6;color:#525866;">
                  ${intro}
                </p>

                <!-- OTP Box -->
                <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="margin:0 0 24px 0;">
                  <tr>
                    <td align="center" style="background-color:#F7F8FA;border:1.5px solid #E4E7EC;border-radius:14px;padding:22px 16px;">
                      <div style="font-size:34px;line-height:1;font-weight:800;letter-spacing:10px;color:#111111;font-family:'SFMono-Regular',Consolas,'Liberation Mono',Menlo,monospace;padding-left:10px;">
                        ${safeOtp}
                      </div>
                    </td>
                  </tr>
                </table>

                <p style="margin:0 0 8px 0;font-size:13px;line-height:1.55;color:#525866;">
                  This code expires in <strong style="color:#111111;">${expiryMinutes} minutes</strong> and can only be used once.
                </p>
                <p style="margin:0;font-size:12.5px;line-height:1.55;color:#7A818F;">
                  If you didn't request this code, you can safely ignore this email. Never share this code with anyone — TRAIN Z will never ask for it over phone or chat.
                </p>
              </td>
            </tr>

            <!-- Divider -->
            <tr>
              <td style="padding:0 32px;">
                <div style="height:1px;background-color:#EEF0F3;"></div>
              </td>
            </tr>

            <!-- Footer -->
            <tr>
              <td style="padding:20px 32px 26px 32px;text-align:center;">
                <p style="margin:0 0 4px 0;font-size:12px;font-weight:600;color:#111111;">
                  TRAIN Z · 1-on-1 Personal Training
                </p>
                <p style="margin:0;font-size:11px;color:#8D94A1;">
                  This is an automated security email. Please do not reply.
                </p>
              </td>
            </tr>
          </table>
        </td>
      </tr>
    </table>
  </body>
</html>`;

  const text = [
    heading,
    '',
    safeName
      ? `Hi ${recipientName.trim()}, use the 6-digit verification code below to continue to TRAIN Z.`
      : 'Use the 6-digit verification code below to securely continue to TRAIN Z.',
    '',
    `Your verification code: ${otp}`,
    '',
    `This code expires in ${expiryMinutes} minutes and can only be used once.`,
    'If you did not request this code, you can safely ignore this email.',
    '',
    'TRAIN Z · 1-on-1 Personal Training',
  ].join('\n');

  return { subject, html, text };
}
