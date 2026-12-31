import { getSecurityConfig, SECURITY_DEFAULTS } from './config.js';
import { hashKey } from './otp.js';

export function getRateLimits() {
  return getSecurityConfig().rateLimits;
}

// Backward-compatible constant export
export const RATE_LIMITS = {
  SEND_PER_EMAIL: SECURITY_DEFAULTS.rateLimits.sendPerEmail15m,
  SEND_PER_EMAIL_DAY: SECURITY_DEFAULTS.rateLimits.sendPerEmailDay,
  SEND_PER_IP: SECURITY_DEFAULTS.rateLimits.sendPerIp15m,
  VERIFY_PER_IP: SECURITY_DEFAULTS.rateLimits.verifyPerIp15m,
};

export const RATE_LIMITS_COLLECTION = 'otp_rate_limits';

/**
 * Checks and increments a Firestore-backed fixed-window rate limiter atomically.
 * Zero server memory is used — safe across Vercel serverless instances and regions.
 */
export async function consumeRateLimit(
  db,
  { scope, key, maxRequests, windowSeconds, nowMs = Date.now() },
) {
  const docId = hashKey(`rl_${scope}`, key || 'unknown');
  const ref = db.collection(RATE_LIMITS_COLLECTION).doc(docId);
  const windowMs = windowSeconds * 1000;

  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const data = snap.exists ? snap.data() : null;

    const resetAtMs = Number(data?.resetAtMs || 0);
    const isWindowActive = nowMs < resetAtMs;

    if (!isWindowActive) {
      tx.set(ref, {
        scope,
        count: 1,
        resetAtMs: nowMs + windowMs,
        updatedAtMs: nowMs,
        expiresAt: new Date(nowMs + windowMs + 60 * 60 * 1000),
      });
      return {
        allowed: true,
        retryAfterSeconds: 0,
        remaining: Math.max(0, maxRequests - 1),
      };
    }

    const currentCount = Number(data.count || 0);
    if (currentCount >= maxRequests) {
      const retryAfterSeconds = Math.max(1, Math.ceil((resetAtMs - nowMs) / 1000));
      return {
        allowed: false,
        retryAfterSeconds,
        remaining: 0,
      };
    }

    tx.update(ref, {
      count: currentCount + 1,
      updatedAtMs: nowMs,
    });

    return {
      allowed: true,
      retryAfterSeconds: 0,
      remaining: Math.max(0, maxRequests - (currentCount + 1)),
    };
  });
}

function getUtcHourBucket(nowMs) {
  const d = new Date(nowMs);
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}-${String(
    d.getUTCDate(),
  ).padStart(2, '0')}T${String(d.getUTCHours()).padStart(2, '0')}`;
}

function getUtcDayBucket(nowMs) {
  const d = new Date(nowMs);
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}-${String(
    d.getUTCDate(),
  ).padStart(2, '0')}`;
}

/**
 * Enforces global hourly and daily email sending caps to protect the Brevo quota.
 */
export async function consumeGlobalEmailQuota(db, { nowMs = Date.now(), limits = getRateLimits() } = {}) {
  const hourBucket = getUtcHourBucket(nowMs);
  const hourly = await consumeRateLimit(db, {
    scope: 'global_hour',
    key: hourBucket,
    maxRequests: limits.GLOBAL_SEND_HOURLY.maxRequests,
    windowSeconds: limits.GLOBAL_SEND_HOURLY.windowSeconds,
    nowMs,
  });
  if (!hourly.allowed) {
    return {
      allowed: false,
      scope: 'global_hour',
      retryAfterSeconds: hourly.retryAfterSeconds,
    };
  }

  const dayBucket = getUtcDayBucket(nowMs);
  const daily = await consumeRateLimit(db, {
    scope: 'global_day',
    key: dayBucket,
    maxRequests: limits.GLOBAL_SEND_DAILY.maxRequests,
    windowSeconds: limits.GLOBAL_SEND_DAILY.windowSeconds,
    nowMs,
  });
  if (!daily.allowed) {
    return {
      allowed: false,
      scope: 'global_day',
      retryAfterSeconds: daily.retryAfterSeconds,
    };
  }

  return { allowed: true, retryAfterSeconds: 0 };
}
