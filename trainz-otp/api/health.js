import { handlePreflight, sendJson } from '../lib/http.js';

export default function handler(req, res) {
  if (handlePreflight(req, res)) return;
  if (req.method !== 'GET') {
    return sendJson(res, 405, { ok: false, error: 'Method not allowed. Use GET.' });
  }

  const configured = Boolean(
    process.env.FIREBASE_PROJECT_ID &&
      process.env.FIREBASE_CLIENT_EMAIL &&
      process.env.FIREBASE_PRIVATE_KEY &&
      process.env.BREVO_API_KEY &&
      process.env.BREVO_SENDER_EMAIL &&
      process.env.OTP_HMAC_SECRET,
  );

  return sendJson(res, 200, {
    ok: true,
    service: 'trainz-otp',
    configured,
    timestamp: new Date().toISOString(),
  });
}
