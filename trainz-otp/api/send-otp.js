import { sendOtpEmailViaBrevo } from '../lib/brevo.js';
import { getAuth, getDb } from '../lib/firebase.js';
import { getClientIp, handlePreflight, parseJsonBody, sendJson } from '../lib/http.js';
import {
  generateOtp,
  hashKey,
  hashOtp,
  isValidEmail,
  normalizeEmail,
  normalizePurpose,
  OTP_EXPIRY_SECONDS,
  RESEND_COOLDOWN_SECONDS,
} from '../lib/otp.js';
import { consumeRateLimit, RATE_LIMITS } from '../lib/rate-limit.js';

export const OTP_COLLECTION = 'otp_codes';

/**
 * Pure, testable core handler for sending a 6-digit email OTP.
 */
export async function processSendOtp(
  { email: rawEmail, purpose: rawPurpose, name: rawName, ip = 'unknown', nowMs = Date.now() },
  deps = {},
) {
  const db = deps.db ?? (await getDb());
  const auth = deps.auth ?? (await getAuth());
  const sendEmail = deps.sendEmail ?? sendOtpEmailViaBrevo;
  const otpGenerator = deps.generateOtp ?? generateOtp;
  const hmacSecret = deps.hmacSecret ?? process.env.OTP_HMAC_SECRET;

  const email = normalizeEmail(rawEmail);
  if (!isValidEmail(email)) {
    return {
      statusCode: 400,
      body: { ok: false, error: 'Please enter a valid email address.' },
    };
  }

  const purpose = normalizePurpose(rawPurpose);
  const recipientName = typeof rawName === 'string' ? rawName.trim().slice(0, 80) : '';

  // 1. Per-IP rate limit (stored in Firestore — zero server memory)
  const ipLimit = await consumeRateLimit(db, {
    scope: 'send_ip',
    key: ip,
    maxRequests: RATE_LIMITS.SEND_PER_IP.maxRequests,
    windowSeconds: RATE_LIMITS.SEND_PER_IP.windowSeconds,
    nowMs,
  });
  if (!ipLimit.allowed) {
    return {
      statusCode: 429,
      body: {
        ok: false,
        code: 'rate_limited',
        error: `Too many requests from your network. Please wait ${ipLimit.retryAfterSeconds}s and try again.`,
        retryAfterSeconds: ipLimit.retryAfterSeconds,
      },
    };
  }

  // 2. Per-email rate limit (stored in Firestore)
  const emailLimit = await consumeRateLimit(db, {
    scope: 'send_email',
    key: email,
    maxRequests: RATE_LIMITS.SEND_PER_EMAIL.maxRequests,
    windowSeconds: RATE_LIMITS.SEND_PER_EMAIL.windowSeconds,
    nowMs,
  });
  if (!emailLimit.allowed) {
    return {
      statusCode: 429,
      body: {
        ok: false,
        code: 'rate_limited',
        error: `Too many verification codes requested for this email. Please wait ${emailLimit.retryAfterSeconds}s and try again.`,
        retryAfterSeconds: emailLimit.retryAfterSeconds,
      },
    };
  }

  // 3. Optional account existence lookup (preserves existing accounts)
  let existingUser = null;
  try {
    existingUser = await auth.getUserByEmail(email);
  } catch (err) {
    if (err?.code !== 'auth/user-not-found') {
      throw err;
    }
  }

  if (purpose === 'login' && !existingUser) {
    return {
      statusCode: 404,
      body: {
        ok: false,
        code: 'user_not_found',
        error: 'No account found with this email address. Please sign up first.',
      },
    };
  }

  // 4. Enforce 60-second resend cooldown atomically in Firestore, then store hashed OTP
  const docRef = db.collection(OTP_COLLECTION).doc(hashKey('email', email));
  let otp = '';

  const cooldownResult = await db.runTransaction(async (tx) => {
    const snap = await tx.get(docRef);
    const existing = snap.exists ? snap.data() : null;

    const lastSentAtMs = Number(existing?.lastSentAtMs || 0);
    const elapsedSeconds = Math.floor((nowMs - lastSentAtMs) / 1000);
    if (lastSentAtMs > 0 && elapsedSeconds < RESEND_COOLDOWN_SECONDS) {
      const retryAfterSeconds = Math.max(1, RESEND_COOLDOWN_SECONDS - elapsedSeconds);
      return {
        allowed: false,
        retryAfterSeconds,
      };
    }

    otp = otpGenerator();
    const otpHash = hashOtp(email, otp, hmacSecret);
    const expiresAtMs = nowMs + OTP_EXPIRY_SECONDS * 1000;
    tx.set(docRef, {
      otpHash,
      purpose,
      email,
      attempts: 0,
      used: false,
      locked: false,
      createdAtMs: nowMs,
      lastSentAtMs: nowMs,
      expiresAtMs,
      // Optional Firestore TTL policy field (auto-cleanup after 1 hour)
      expiresAt: new Date(expiresAtMs + 60 * 60 * 1000),
      ...(existingUser?.uid ? { uid: existingUser.uid } : {}),
    });

    return { allowed: true, expiresAtMs };
  });

  if (!cooldownResult.allowed) {
    return {
      statusCode: 429,
      body: {
        ok: false,
        code: 'cooldown_active',
        error: `Please wait ${cooldownResult.retryAfterSeconds}s before requesting another verification code.`,
        retryAfterSeconds: cooldownResult.retryAfterSeconds,
      },
    };
  }

  // 5. Dispatch email via Brevo REST API; roll back OTP doc if Brevo rejects
  try {
    await sendEmail({
      toEmail: email,
      otp,
      purpose,
      recipientName: recipientName || existingUser?.displayName || '',
    });
  } catch (err) {
    // Delete the un-delivered OTP doc so the user isn't stuck in a 60s cooldown
    await docRef.delete().catch(() => {});
    console.error('[trainz-otp] Brevo send failed:', err?.message || err);
    return {
      statusCode: 502,
      body: {
        ok: false,
        code: 'email_delivery_failed',
        error: 'Could not send verification email right now. Please try again in a moment.',
      },
    };
  }

  return {
    statusCode: 200,
    body: {
      ok: true,
      message: 'Verification code sent successfully.',
      purpose,
      expiresInSeconds: OTP_EXPIRY_SECONDS,
      resendCooldownSeconds: RESEND_COOLDOWN_SECONDS,
    },
  };
}

export default async function handler(req, res) {
  if (handlePreflight(req, res)) return;

  if (req.method !== 'POST') {
    return sendJson(res, 405, { ok: false, error: 'Method not allowed. Use POST.' });
  }

  let body;
  try {
    body = await parseJsonBody(req);
  } catch {
    return sendJson(res, 400, { ok: false, error: 'Invalid JSON request body.' });
  }

  try {
    const result = await processSendOtp({
      email: body?.email,
      purpose: body?.purpose,
      name: body?.name,
      ip: getClientIp(req),
    });
    return sendJson(res, result.statusCode, result.body);
  } catch (err) {
    console.error('[trainz-otp] /api/send-otp error:', err?.message || err);
    return sendJson(res, 500, {
      ok: false,
      error: 'Internal server error while sending verification code.',
    });
  }
}
