import { hashKey } from './otp.js';

export const RATE_LIMITS = {
  SEND_PER_EMAIL: {
    maxRequests: 5,
    windowSeconds: 15 * 60, // 5 OTP requests per 15 minutes per email
  },
  SEND_PER_IP: {
    maxRequests: 15,
    windowSeconds: 15 * 60, // 15 OTP requests per 15 minutes per IP
  },
  VERIFY_PER_IP: {
    maxRequests: 30,
    windowSeconds: 15 * 60, // 30 verify attempts per 15 minutes per IP
  },
};

export const RATE_LIMITS_COLLECTION = 'otp_rate_limits';

/**
 * Checks and increments a Firestore-backed fixed-window rate limiter atomically.
 * Zero server memory is used — safe across Vercel serverless cold starts and regions.
 *
 * Returns { allowed, retryAfterSeconds, remaining }.
 */
export async function consumeRateLimit(db, { scope, key, maxRequests, windowSeconds, nowMs = Date.now() }) {
  const docId = hashKey(`rl_${scope}`, key || 'unknown');
  const ref = db.collection(RATE_LIMITS_COLLECTION).doc(docId);
  const windowMs = windowSeconds * 1000;

  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const data = snap.exists ? snap.data() : null;

    const resetAtMs = data?.resetAtMs ?? 0;
    const isWindowActive = nowMs < resetAtMs;

    if (!isWindowActive) {
      tx.set(ref, {
        scope,
        count: 1,
        resetAtMs: nowMs + windowMs,
        updatedAtMs: nowMs,
        // Can be paired with a Firestore TTL policy on `expiresAt`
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
