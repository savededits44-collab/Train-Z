import { getSecurityConfig } from './config.js';
import { getFirebaseAdmin } from './firebase.js';

const APP_CHECK_HEADER = 'x-firebase-appcheck';

/**
 * Returns whether Firebase App Check enforcement is enabled.
 * Enabled by default in production; set REQUIRE_APP_CHECK=false ONLY for local dev.
 */
export function isAppCheckRequired() {
  return getSecurityConfig().appCheck.required;
}

/**
 * Extracts the Firebase App Check token from the request header.
 */
export function extractAppCheckToken(req) {
  const headers = req?.headers || {};
  const value = headers[APP_CHECK_HEADER] ?? headers['X-Firebase-AppCheck'];
  if (typeof value !== 'string') return '';
  return value.trim();
}

async function defaultVerifyToken(token) {
  const app = await getFirebaseAdmin();
  return app.appCheck().verifyToken(token);
}

/**
 * Verifies the Firebase App Check token before any Firestore reads or email sends.
 * Never logs the raw token value.
 *
 * Returns { ok: true, appId } or { ok: false, statusCode: 401, code, error }.
 */
export async function verifyAppCheckRequest(req, deps = {}) {
  const required = deps.required ?? isAppCheckRequired();
  if (!required) {
    return { ok: true, skipped: true };
  }

  const token = extractAppCheckToken(req);
  if (!token) {
    return {
      ok: false,
      statusCode: 401,
      code: 'app_check_missing',
      error: 'Unauthorized request. Missing app verification token.',
    };
  }

  // Basic sanity check before hitting Firebase Admin verifyToken
  if (token.length < 20 || token.length > 4096) {
    return {
      ok: false,
      statusCode: 401,
      code: 'app_check_invalid',
      error: 'Unauthorized request. Invalid app verification token.',
    };
  }

  const verifyToken = deps.verifyToken ?? defaultVerifyToken;

  try {
    const result = await verifyToken(token);
    return {
      ok: true,
      appId: result?.appId || result?.token?.app_id || 'verified',
    };
  } catch (err) {
    const errCode = String(err?.code || '').toLowerCase();
    const isExpired =
      errCode.includes('expired') || String(err?.message || '').toLowerCase().includes('expired');

    return {
      ok: false,
      statusCode: 401,
      code: isExpired ? 'app_check_expired' : 'app_check_invalid',
      error: isExpired
        ? 'App verification token has expired. Please retry.'
        : 'Unauthorized request. Invalid app verification token.',
    };
  }
}
