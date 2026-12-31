import { isOtpSendingEnabled } from '../lib/abuse.js';
import { isAppCheckRequired } from '../lib/app-check.js';
import { hasRequiredEnvVars } from '../lib/config.js';
import { enforceHttps, handlePreflight, sendJson } from '../lib/http.js';

export default function handler(req, res) {
  if (handlePreflight(req, res)) return;
  if (!enforceHttps(req, res)) return;

  if (req.method !== 'GET') {
    return sendJson(res, 405, { ok: false, error: 'Method not allowed. Use GET.' });
  }

  const configured = hasRequiredEnvVars();

  return sendJson(res, 200, {
    ok: true,
    service: 'trainz-otp',
    configured,
    appCheckRequired: isAppCheckRequired(),
    otpSendingEnabled: isOtpSendingEnabled(),
    timestamp: new Date().toISOString(),
  });
}
