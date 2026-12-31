import { getAuth, getDb, getServerTimestamp } from '../lib/firebase.js';
import { getClientIp, handlePreflight, parseJsonBody, sendJson } from '../lib/http.js';
import {
  hashKey,
  isValidEmail,
  isValidOtp,
  MAX_VERIFY_ATTEMPTS,
  normalizeEmail,
  normalizePurpose,
  verifyOtpHash,
} from '../lib/otp.js';
import { consumeRateLimit, RATE_LIMITS } from '../lib/rate-limit.js';
import { OTP_COLLECTION } from './send-otp.js';

/**
 * Pure, testable core handler for verifying a 6-digit email OTP
 * and issuing a Firebase Auth custom token.
 */
export async function processVerifyOtp(
  { email: rawEmail, otp: rawOtp, purpose: rawPurpose, name: rawName, ip = 'unknown', nowMs = Date.now() },
  deps = {},
) {
  const db = deps.db ?? (await getDb());
  const auth = deps.auth ?? (await getAuth());
  const makeServerTimestamp =
    deps.serverTimestamp ?? (async () => getServerTimestamp());
  const hmacSecret = deps.hmacSecret ?? process.env.OTP_HMAC_SECRET;

  const email = normalizeEmail(rawEmail);
  if (!isValidEmail(email)) {
    return {
      statusCode: 400,
      body: { ok: false, error: 'Please enter a valid email address.' },
    };
  }

  const otp = typeof rawOtp === 'string' ? rawOtp.trim() : '';
  if (!isValidOtp(otp)) {
    return {
      statusCode: 400,
      body: { ok: false, error: 'Please enter a valid 6-digit verification code.' },
    };
  }

  const purpose = normalizePurpose(rawPurpose);
  const displayName = typeof rawName === 'string' ? rawName.trim().slice(0, 80) : '';

  // 1. Per-IP verification rate limit (Firestore-backed)
  const ipLimit = await consumeRateLimit(db, {
    scope: 'verify_ip',
    key: ip,
    maxRequests: RATE_LIMITS.VERIFY_PER_IP.maxRequests,
    windowSeconds: RATE_LIMITS.VERIFY_PER_IP.windowSeconds,
    nowMs,
  });
  if (!ipLimit.allowed) {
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

  // 2. Atomically validate OTP, enforce expiry & max 5 attempts, and invalidate on success
  const docRef = db.collection(OTP_COLLECTION).doc(hashKey('email', email));

  const verificationResult = await db.runTransaction(async (tx) => {
    const snap = await tx.get(docRef);
    if (!snap.exists) {
      return {
        ok: false,
        statusCode: 400,
        code: 'otp_not_found',
        error: 'No active verification code found. Please request a new code.',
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
        error: locked
          ? 'Too many incorrect attempts. This code has been invalidated — please request a new one.'
          : `Incorrect verification code. ${remainingAttempts} attempt${remainingAttempts === 1 ? '' : 's'} remaining.`,
      };
    }

    // Success: invalidate OTP immediately so it can never be replayed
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

  // 3. Look up or create Firebase Auth user while preserving existing UID & data
  let userRecord = null;
  let isNewUser = false;

  try {
    userRecord = await auth.getUserByEmail(email);
  } catch (err) {
    if (err?.code === 'auth/user-not-found') {
      if (purpose === 'login') {
        return {
          statusCode: 404,
          body: {
            ok: false,
            code: 'user_not_found',
            error: 'No account found with this email address. Please sign up first.',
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
    } catch (err) {
      console.warn('[trainz-otp] Could not update emailVerified flag on Auth user:', err?.message || err);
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
  } catch (err) {
    console.warn('[trainz-otp] Could not sync users/{uid} verification state:', err?.message || err);
  }

  // 4. Issue Firebase custom token for persistent client session
  const customToken = await auth.createCustomToken(userRecord.uid, {
    authMethod: 'email_otp',
    emailVerified: true,
  });

  return {
    statusCode: 200,
    body: {
      ok: true,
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
    const result = await processVerifyOtp({
      email: body?.email,
      otp: body?.otp,
      purpose: body?.purpose,
      name: body?.name,
      ip: getClientIp(req),
    });
    return sendJson(res, result.statusCode, result.body);
  } catch (err) {
    console.error('[trainz-otp] /api/verify-otp error:', err?.message || err);
    return sendJson(res, 500, {
      ok: false,
      error: 'Internal server error while verifying code.',
    });
  }
}
