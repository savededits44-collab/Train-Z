import {
  checkAbuseBlock,
  isOtpSendingEnabled,
  logSecurityEvent,
  recordAbuseViolation,
} from '../lib/abuse.js';
import { verifyAppCheckRequest } from '../lib/app-check.js';
import { sendOtpEmailViaBrevo } from '../lib/brevo.js';
import { getAuth, getDb } from '../lib/firebase.js';
import {
  enforceHttps,
  getClientIp,
  handlePreflight,
  InvalidBodyError,
  parseJsonBody,
  PayloadTooLargeError,
  sendJson,
  validateAllowedKeys,
} from '../lib/http.js';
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
import { consumeGlobalEmailQuota, consumeRateLimit, getRateLimits } from '../lib/rate-limit.js';

export const OTP_COLLECTION = 'otp_codes';
const ALLOWED_SEND_KEYS = ['email', 'purpose', 'name'];
const GENERIC_SEND_MESSAGE = 'If this email is eligible, a 6-digit verification code has been sent.';

function sanitizeDisplayName(raw) {
  if (raw === undefined || raw === null) return '';
  if (typeof raw !== 'string') return null;
  // Strip control characters and trim length
  return raw.replace(/[\u0000-\u001F\u007F]/g, '').trim().slice(0, 80);
}

/**
 * Pure, testable core handler for sending a 6-digit email OTP.
 * Enforces: kill switch -> input validation -> abuse blocks -> cooldown ->
 * per-IP/per-email/global rate limits -> account-enumeration-safe response -> Brevo send.
 */
export async function processSendOtp(
  { email: rawEmail, purpose: rawPurpose, name: rawName, ip = 'unknown', nowMs = Date.now() },
  deps = {},
) {
  // 0. Emergency kill switch (zero Firestore/Brevo usage when disabled)
  const sendingEnabled = deps.sendingEnabled ?? isOtpSendingEnabled();
  if (!sendingEnabled) {
    return {
      statusCode: 503,
      body: {
        ok: false,
        code: 'otp_temporarily_disabled',
        error: 'Verification code service is temporarily paused. Please try again later.',
      },
    };
  }

  // 1. Strict input validation (zero Firestore usage on malformed requests)
  const email = normalizeEmail(rawEmail);
  if (!isValidEmail(email)) {
    return {
      statusCode: 400,
      body: { ok: false, code: 'invalid_email', error: 'Please enter a valid email address.' },
    };
  }

  if (rawPurpose !== undefined && typeof rawPurpose !== 'string') {
    return {
      statusCode: 400,
      body: { ok: false, code: 'invalid_purpose', error: 'Invalid request parameters.' },
    };
  }

  const recipientName = sanitizeDisplayName(rawName);
  if (recipientName === null) {
    return {
      statusCode: 400,
      body: { ok: false, code: 'invalid_name', error: 'Invalid name field.' },
    };
  }

  const purpose = normalizePurpose(rawPurpose);
  const db = deps.db ?? (await getDb());
  const auth = deps.auth ?? (await getAuth());
  const sendEmail = deps.sendEmail ?? sendOtpEmailViaBrevo;
  const otpGenerator = deps.generateOtp ?? generateOtp;
  const secret = process.env.OTP_HMAC_SECRET || process.env.OTP_SECRET;
  const hmacSecret = deps.hmacSecret ?? secret;
  const limits = deps.rateLimits ?? getRateLimits();

  // 2. Check temporary abuse blocks (IP and email)
  const ipBlock = await checkAbuseBlock(db, { scope: 'ip', key: ip, nowMs });
  if (ipBlock.blocked) {
    return {
      statusCode: 429,
      body: {
        ok: false,
        code: 'temporarily_blocked',
        error: `Too many suspicious requests. Please try again in ${ipBlock.retryAfterSeconds}s.`,
        retryAfterSeconds: ipBlock.retryAfterSeconds,
      },
    };
  }

  const emailBlock = await checkAbuseBlock(db, { scope: 'email', key: email, nowMs });
  if (emailBlock.blocked) {
    return {
      statusCode: 429,
      body: {
        ok: false,
        code: 'temporarily_blocked',
        error: `Too many requests for this email. Please try again in ${emailBlock.retryAfterSeconds}s.`,
        retryAfterSeconds: emailBlock.retryAfterSeconds,
      },
    };
  }

  // 3. Per-IP rate limit (15 / 15 min) — shared across all purposes
  const ipLimit = await consumeRateLimit(db, {
    scope: 'send_ip',
    key: ip,
    maxRequests: limits.SEND_PER_IP_15M.maxRequests,
    windowSeconds: limits.SEND_PER_IP_15M.windowSeconds,
    nowMs,
  });
  if (!ipLimit.allowed) {
    await recordAbuseViolation(db, { scope: 'ip', key: ip, reason: 'send_ip_limit', nowMs });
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

  // 4. Per-email rate limits (5 / 15 min AND 10 / 24h) — shared across signup/login/verify/auto
  const emailLimit15m = await consumeRateLimit(db, {
    scope: 'send_email',
    key: email,
    maxRequests: limits.SEND_PER_EMAIL_15M.maxRequests,
    windowSeconds: limits.SEND_PER_EMAIL_15M.windowSeconds,
    nowMs,
  });
  if (!emailLimit15m.allowed) {
    await recordAbuseViolation(db, {
      scope: 'email',
      key: email,
      reason: 'send_email_15m_limit',
      nowMs,
    });
    return {
      statusCode: 429,
      body: {
        ok: false,
        code: 'rate_limited',
        error: `Too many verification codes requested for this email. Please wait ${emailLimit15m.retryAfterSeconds}s and try again.`,
        retryAfterSeconds: emailLimit15m.retryAfterSeconds,
      },
    };
  }

  const emailLimitDay = await consumeRateLimit(db, {
    scope: 'send_email_day',
    key: email,
    maxRequests: limits.SEND_PER_EMAIL_DAY.maxRequests,
    windowSeconds: limits.SEND_PER_EMAIL_DAY.windowSeconds,
    nowMs,
  });
  if (!emailLimitDay.allowed) {
    await recordAbuseViolation(db, {
      scope: 'email',
      key: email,
      reason: 'send_email_day_limit',
      nowMs,
    });
    return {
      statusCode: 429,
      body: {
        ok: false,
        code: 'daily_rate_limited',
        error: `Daily limit reached for this email. Please try again in ${emailLimitDay.retryAfterSeconds}s.`,
        retryAfterSeconds: emailLimitDay.retryAfterSeconds,
      },
    };
  }

  // 5. Look up existing Auth user without revealing account existence in responses
  let existingUser = null;
  try {
    existingUser = await auth.getUserByEmail(email);
  } catch (err) {
    if (err?.code !== 'auth/user-not-found') {
      throw err;
    }
  }

  const shouldDeliverEmail = purpose !== 'login' || Boolean(existingUser);

  // 6. Enforce 60-second resend cooldown atomically in Firestore & invalidate prior OTP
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

    const expiresAtMs = nowMs + OTP_EXPIRY_SECONDS * 1000;
    if (shouldDeliverEmail) {
      otp = otpGenerator();
      const otpHash = hashOtp(email, otp, hmacSecret);
      tx.set(docRef, {
        otpHash,
        purpose,
        attempts: 0,
        used: false,
        locked: false,
        createdAtMs: nowMs,
        lastSentAtMs: nowMs,
        expiresAtMs,
        expiresAt: new Date(expiresAtMs + 60 * 60 * 1000),
      });
    } else {
      // Enumeration-safe cooldown record (does not issue a usable OTP)
      tx.set(docRef, {
        otpHash: null,
        purpose,
        attempts: 0,
        used: true,
        locked: false,
        createdAtMs: nowMs,
        lastSentAtMs: nowMs,
        expiresAtMs,
        expiresAt: new Date(expiresAtMs + 60 * 60 * 1000),
      });
    }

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

  // If login requested for non-existent user, return the exact same 200 response
  // to prevent account enumeration and save Brevo quota.
  if (!shouldDeliverEmail) {
    return {
      statusCode: 200,
      body: {
        ok: true,
        message: GENERIC_SEND_MESSAGE,
        expiresInSeconds: OTP_EXPIRY_SECONDS,
        resendCooldownSeconds: RESEND_COOLDOWN_SECONDS,
      },
    };
  }

  // 7. Global hourly & daily Brevo quota protection
  const globalQuota = await consumeGlobalEmailQuota(db, { nowMs, limits });
  if (!globalQuota.allowed) {
    await docRef.delete().catch(() => {});
    logSecurityEvent('global_email_quota_exceeded', {
      scope: globalQuota.scope,
      retryAfterSeconds: globalQuota.retryAfterSeconds,
    });
    return {
      statusCode: 503,
      body: {
        ok: false,
        code: 'service_quota_reached',
        error: 'Verification email service is temporarily busy. Please try again shortly.',
        retryAfterSeconds: globalQuota.retryAfterSeconds,
      },
    };
  }

  // 8. Dispatch email via Brevo REST API; roll back OTP doc if Brevo rejects
  try {
    await sendEmail({
      toEmail: email,
      otp,
      purpose,
      recipientName: recipientName || existingUser?.displayName || '',
    });
  } catch (err) {
    await docRef.delete().catch(() => {});
    logSecurityEvent('brevo_delivery_failed', {
      statusCode: err?.statusCode || 0,
      reason: err?.name === 'AbortError' ? 'timeout' : 'provider_error',
    });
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
      success: true,
      message: GENERIC_SEND_MESSAGE,
      expiresInSeconds: OTP_EXPIRY_SECONDS,
      expiresIn: OTP_EXPIRY_SECONDS,
      resendCooldownSeconds: RESEND_COOLDOWN_SECONDS,
      resendAfter: RESEND_COOLDOWN_SECONDS,
    },
  };
}

export default async function handler(req, res) {
  if (handlePreflight(req, res)) return;
  if (!enforceHttps(req, res)) return;

  if (req.method !== 'POST') {
    return sendJson(res, 405, { ok: false, error: 'Method not allowed. Use POST.' });
  }

  // App Check must pass before parsing/reading Firestore
  const appCheck = await verifyAppCheckRequest(req);
  if (!appCheck.ok) {
    logSecurityEvent('app_check_rejected', {
      endpoint: 'send-otp',
      code: appCheck.code,
    });
    return sendJson(res, appCheck.statusCode, {
      ok: false,
      code: appCheck.code,
      error: appCheck.error,
    });
  }

  let body;
  try {
    body = await parseJsonBody(req);
  } catch (err) {
    if (err instanceof PayloadTooLargeError || err instanceof InvalidBodyError) {
      return sendJson(res, err.statusCode, { ok: false, code: err.code, error: err.message });
    }
    return sendJson(res, 400, { ok: false, error: 'Invalid request body.' });
  }

  const keyCheck = validateAllowedKeys(body, ALLOWED_SEND_KEYS);
  if (!keyCheck.ok) {
    return sendJson(res, 400, { ok: false, code: 'invalid_fields', error: keyCheck.error });
  }

  try {
    const result = await processSendOtp({
      email: body.email,
      purpose: body.purpose,
      name: body.name,
      ip: getClientIp(req),
    });
    return sendJson(res, result.statusCode, result.body);
  } catch (err) {
    logSecurityEvent('internal_error', {
      level: 'error',
      endpoint: 'send-otp',
      errorName: err?.name || 'Error',
      errorCode: err?.code || 'unknown',
    });
    return sendJson(res, 500, {
      ok: false,
      error: 'Unable to process request right now. Please try again.',
    });
  }
}
