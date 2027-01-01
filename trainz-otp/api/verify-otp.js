import {
  checkAbuseBlock,
  logSecurityEvent,
  recordAbuseViolation,
} from '../lib/abuse.js';
import { verifyAppCheckRequest } from '../lib/app-check.js';
import { getAuth, getDb, getServerTimestamp } from '../lib/firebase.js';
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
  hashKey,
  isValidEmail,
  isValidOtp,
  MAX_VERIFY_ATTEMPTS,
  normalizeEmail,
  normalizePurpose,
  verifyOtpHash,
} from '../lib/otp.js';
import { consumeRateLimit, getRateLimits } from '../lib/rate-limit.js';
import { OTP_COLLECTION } from './send-otp.js';

const ALLOWED_VERIFY_KEYS = ['email', 'otp', 'purpose', 'name'];
const GENERIC_INVALID_OTP_ERROR = 'Invalid or expired verification code. Please request a new code.';

function sanitizeDisplayName(raw) {
  if (raw === undefined || raw === null) return '';
  if (typeof raw !== 'string') return null;
  return raw.replace(/[\u0000-\u001F\u007F]/g, '').trim().slice(0, 80);
}

/**
 * Pure, testable core handler for verifying a 6-digit email OTP
 * and issuing a Firebase Auth custom token.
 */
export async function processVerifyOtp(
  { email: rawEmail, otp: rawOtp, purpose: rawPurpose, name: rawName, ip = 'unknown', nowMs = Date.now() },
  deps = {},
) {
  // 1. Strict input validation (zero Firestore cost on malformed input)
  const email = normalizeEmail(rawEmail);
  if (!isValidEmail(email)) {
    return {
      statusCode: 400,
      body: { ok: false, code: 'invalid_email', error: 'Please enter a valid email address.' },
    };
  }

  const otp = typeof rawOtp === 'string' ? rawOtp.trim() : '';
  if (!isValidOtp(otp)) {
    return {
      statusCode: 400,
      body: { ok: false, code: 'invalid_otp', error: 'Please enter a valid 6-digit verification code.' },
    };
  }

  if (rawPurpose !== undefined && typeof rawPurpose !== 'string') {
    return {
      statusCode: 400,
      body: { ok: false, code: 'invalid_purpose', error: 'Invalid request parameters.' },
    };
  }

  const displayName = sanitizeDisplayName(rawName);
  if (displayName === null) {
    return {
      statusCode: 400,
      body: { ok: false, code: 'invalid_name', error: 'Invalid name field.' },
    };
  }

  const purpose = normalizePurpose(rawPurpose);
  const db = deps.db ?? (await getDb());
  const auth = deps.auth ?? (await getAuth());
  const makeServerTimestamp = deps.serverTimestamp ?? (async () => getServerTimestamp());
  const secret = process.env.OTP_HMAC_SECRET || process.env.OTP_SECRET;
  const hmacSecret = deps.hmacSecret ?? secret;
  const limits = deps.rateLimits ?? getRateLimits();

  // 2. Temporary abuse block check
  const ipBlock = await checkAbuseBlock(db, { scope: 'ip', key: ip, nowMs });
  if (ipBlock.blocked) {
    return {
      statusCode: 429,
      body: {
        ok: false,
        code: 'temporarily_blocked',
        error: `Too many failed attempts. Please try again in ${ipBlock.retryAfterSeconds}s.`,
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
        error: `Too many failed attempts for this email. Please try again in ${emailBlock.retryAfterSeconds}s.`,
        retryAfterSeconds: emailBlock.retryAfterSeconds,
      },
    };
  }

  // 3. Per-IP verification rate limit (Firestore-backed)
  const ipLimit = await consumeRateLimit(db, {
    scope: 'verify_ip',
    key: ip,
    maxRequests: limits.VERIFY_PER_IP_15M.maxRequests,
    windowSeconds: limits.VERIFY_PER_IP_15M.windowSeconds,
    nowMs,
  });
  if (!ipLimit.allowed) {
    await recordAbuseViolation(db, { scope: 'ip', key: ip, reason: 'verify_ip_limit', nowMs });
    return {
      statusCode: 429,
      body: {
        ok: false,
        code: 'rate_limited',
        error: `Too many verification attempts. Please wait ${ipLimit.retryAfterSeconds}s and try again.`,
        retryAfterSeconds: ipLimit.retryAfterSeconds,
      },
    };
  }

  // 4. Atomic transaction: prevents OTP replay AND concurrent verification race conditions
  const docRef = db.collection(OTP_COLLECTION).doc(hashKey('email', email));

  const verificationResult = await db.runTransaction(async (tx) => {
    const snap = await tx.get(docRef);
    if (!snap.exists) {
      return {
        ok: false,
        statusCode: 400,
        code: 'otp_not_found',
        error: GENERIC_INVALID_OTP_ERROR,
      };
    }

    const record = snap.data() || {};

    if (record.used === true) {
      return {
        ok: false,
        statusCode: 400,
        code: 'otp_used',
        error: 'This verification code has already been used. Please request a new code.',
      };
    }

    if (record.locked === true || Number(record.attempts || 0) >= MAX_VERIFY_ATTEMPTS) {
      return {
        ok: false,
        statusCode: 429,
        code: 'max_attempts_exceeded',
        error: 'Maximum verification attempts reached. Please request a new code.',
      };
    }

    const expiresAtMs = Number(record.expiresAtMs || 0);
    if (nowMs > expiresAtMs) {
      tx.update(docRef, {
        used: true,
        otpHash: null,
        expiredAtMs: nowMs,
      });
      return {
        ok: false,
        statusCode: 400,
        code: 'otp_expired',
        error: 'This verification code has expired. Please request a new code.',
      };
    }

    const matches = verifyOtpHash(email, otp, record.otpHash, hmacSecret);
    if (!matches) {
      const nextAttempts = Number(record.attempts || 0) + 1;
      const locked = nextAttempts >= MAX_VERIFY_ATTEMPTS;
      tx.update(docRef, {
        attempts: nextAttempts,
        locked,
        ...(locked ? { otpHash: null } : {}),
        lastAttemptAtMs: nowMs,
      });

      const remainingAttempts = Math.max(0, MAX_VERIFY_ATTEMPTS - nextAttempts);
      return {
        ok: false,
        statusCode: locked ? 429 : 400,
        code: locked ? 'max_attempts_exceeded' : 'invalid_otp',
        remainingAttempts,
        lockedNow: locked,
        error: locked
          ? 'Too many incorrect attempts. This code has been invalidated — please request a new one.'
          : `Incorrect verification code. ${remainingAttempts} attempt${remainingAttempts === 1 ? '' : 's'} remaining.`,
      };
    }

    // Success: atomically mark used and wipe hash so replay/concurrent verify always fails
    tx.update(docRef, {
      used: true,
      locked: false,
      otpHash: null,
      verifiedAtMs: nowMs,
    });

    return {
      ok: true,
      recordPurpose: record.purpose || purpose,
    };
  });

  if (!verificationResult.ok) {
    if (verificationResult.lockedNow) {
      await recordAbuseViolation(db, {
        scope: 'email',
        key: email,
        reason: 'max_otp_attempts',
        nowMs,
      });
      await recordAbuseViolation(db, {
        scope: 'ip',
        key: ip,
        reason: 'max_otp_attempts',
        nowMs,
      });
    } else if (verificationResult.code === 'invalid_otp') {
      logSecurityEvent('otp_verify_failed', {
        reason: 'invalid_otp',
        remainingAttempts: verificationResult.remainingAttempts,
      });
    }
    return {
      statusCode: verificationResult.statusCode,
      body: {
        ok: false,
        code: verificationResult.code,
        error: verificationResult.error,
        ...(verificationResult.remainingAttempts !== undefined
          ? { remainingAttempts: verificationResult.remainingAttempts }
          : {}),
      },
    };
  }

  // 5. Look up or create Firebase Auth user while preserving existing UID & data
  let userRecord = null;
  let isNewUser = false;

  try {
    userRecord = await auth.getUserByEmail(email);
  } catch (err) {
    if (err?.code === 'auth/user-not-found') {
      if (purpose === 'login') {
        // Enumeration-safe generic error
        return {
          statusCode: 400,
          body: {
            ok: false,
            code: 'invalid_otp',
            error: GENERIC_INVALID_OTP_ERROR,
          },
        };
      }
      userRecord = await auth.createUser({
        email,
        emailVerified: true,
        ...(displayName ? { displayName } : {}),
      });
      isNewUser = true;
    } else {
      throw err;
    }
  }

  // Ensure existing user accounts are marked emailVerified in Firebase Auth
  if (!isNewUser && !userRecord.emailVerified) {
    try {
      userRecord = await auth.updateUser(userRecord.uid, { emailVerified: true });
    } catch {
      logSecurityEvent('auth_email_verified_sync_failed', { level: 'warn' });
    }
  }

  // Sync verification state to existing Firestore `users/{uid}` doc without overwriting profile data
  try {
    const userDocRef = db.collection('users').doc(userRecord.uid);
    const userSnap = await userDocRef.get();
    if (userSnap.exists) {
      const ts = await makeServerTimestamp();
      await userDocRef.set(
        {
          isEmailVerified: true,
          lastLoginAt: ts,
          updatedAt: ts,
        },
        { merge: true },
      );
    }
  } catch {
    logSecurityEvent('firestore_user_sync_failed', { level: 'warn' });
  }

  // 6. Issue Firebase custom token ONLY after disabled & MFA checks pass
  if (userRecord.disabled === true) {
    logSecurityEvent('disabled_account_blocked', { level: 'warn' });
    return {
      statusCode: 403,
      body: {
        ok: false,
        success: false,
        code: 'account_disabled',
        error: 'This account has been disabled. Please contact support.',
      },
    };
  }

  if (Array.isArray(userRecord.multiFactor?.enrolledFactors) &&
      userRecord.multiFactor.enrolledFactors.length > 0) {
    logSecurityEvent('mfa_account_blocked', { level: 'warn' });
    return {
      statusCode: 403,
      body: {
        ok: false,
        success: false,
        code: 'mfa_required',
        error: 'This account has multi-factor authentication enabled. Please sign in with your primary method.',
      },
    };
  }

  const customToken = await auth.createCustomToken(userRecord.uid, {
    authMethod: 'email_otp',
    emailVerified: true,
  });

  return {
    statusCode: 200,
    body: {
      ok: true,
      success: true,
      customToken,
      uid: userRecord.uid,
      email: userRecord.email || email,
      emailVerified: true,
      isNewUser,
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
      endpoint: 'verify-otp',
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

  const keyCheck = validateAllowedKeys(body, ALLOWED_VERIFY_KEYS);
  if (!keyCheck.ok) {
    return sendJson(res, 400, { ok: false, code: 'invalid_fields', error: keyCheck.error });
  }

  try {
    const result = await processVerifyOtp({
      email: body.email,
      otp: body.otp,
      purpose: body.purpose,
      name: body.name,
      ip: getClientIp(req),
    });
    return sendJson(res, result.statusCode, result.body);
  } catch (err) {
    logSecurityEvent('internal_error', {
      level: 'error',
      endpoint: 'verify-otp',
      errorName: err?.name || 'Error',
      errorCode: err?.code || 'unknown',
    });
    return sendJson(res, 500, {
      ok: false,
      error: 'Unable to verify code right now. Please try again.',
    });
  }
}
