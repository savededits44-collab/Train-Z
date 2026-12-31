import { getSecurityConfig } from './config.js';
import { hashKey } from './otp.js';

export const ABUSE_COLLECTION = 'otp_abuse_blocks';

export function getAbuseConfig() {
  return getSecurityConfig().abuse;
}

/**
 * Emergency kill switch for OTP sending.
 * Enabled by default; set OTP_SENDING_ENABLED=false to immediately halt all OTP emails.
 */
export function isOtpSendingEnabled() {
  return getSecurityConfig().otp.sendingEnabled;
}

/**
 * Emits a structured security log without any PII, OTPs, tokens, or secrets.
 */
export function logSecurityEvent(event, details = {}) {
  const safeEntry = {
    level: details.level || 'warn',
    service: 'trainz-otp',
    event,
    ts: new Date().toISOString(),
    ...details,
  };
  delete safeEntry.email;
  delete safeEntry.otp;
  delete safeEntry.token;
  delete safeEntry.customToken;
  delete safeEntry.ip;
  console.warn(JSON.stringify(safeEntry));
}

function getAbuseKeyPrefix(key) {
  return hashKey('log', key).slice(4, 16);
}

/**
 * Checks whether an IP or email is currently under a temporary abuse block.
 */
export async function checkAbuseBlock(db, { scope, key, nowMs = Date.now() }) {
  const docId = hashKey(`ab_${scope}`, key || 'unknown');
  const snap = await db.collection(ABUSE_COLLECTION).doc(docId).get();
  if (!snap.exists) {
    return { blocked: false, retryAfterSeconds: 0 };
  }

  const data = snap.data() || {};
  const blockedUntilMs = Number(data.blockedUntilMs || 0);
  if (blockedUntilMs > nowMs) {
    return {
      blocked: true,
      retryAfterSeconds: Math.max(1, Math.ceil((blockedUntilMs - nowMs) / 1000)),
    };
  }

  return { blocked: false, retryAfterSeconds: 0 };
}

/**
 * Records an abuse violation (rate-limit hit, failed verification lockout, etc.)
 * and automatically applies a temporary block when repeated abuse crosses threshold.
 */
export async function recordAbuseViolation(
  db,
  { scope, key, reason, nowMs = Date.now() },
) {
  const cfg = getAbuseConfig();
  const docId = hashKey(`ab_${scope}`, key || 'unknown');
  const ref = db.collection(ABUSE_COLLECTION).doc(docId);
  const windowMs = cfg.violationWindowSeconds * 1000;
  const blockMs = cfg.blockSeconds * 1000;

  const result = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const data = snap.exists ? snap.data() : null;

    const resetAtMs = Number(data?.resetAtMs || 0);
    const activeWindow = nowMs < resetAtMs;
    const nextCount = activeWindow ? Number(data?.violations || 0) + 1 : 1;
    const nextResetAtMs = activeWindow ? resetAtMs : nowMs + windowMs;
    const shouldBlock = nextCount >= cfg.violationThreshold;
    const blockedUntilMs = shouldBlock
      ? Math.max(Number(data?.blockedUntilMs || 0), nowMs + blockMs)
      : Number(data?.blockedUntilMs || 0);

    tx.set(ref, {
      scope,
      violations: nextCount,
      lastReason: reason || 'unknown',
      resetAtMs: nextResetAtMs,
      blockedUntilMs,
      updatedAtMs: nowMs,
      expiresAt: new Date(Math.max(nextResetAtMs, blockedUntilMs) + 60 * 60 * 1000),
    });

    return {
      violations: nextCount,
      blocked: shouldBlock && blockedUntilMs > nowMs,
      retryAfterSeconds: shouldBlock
        ? Math.max(1, Math.ceil((blockedUntilMs - nowMs) / 1000))
        : 0,
    };
  });

  logSecurityEvent(result.blocked ? 'abuse_block_applied' : 'abuse_violation', {
    scope,
    keyHashPrefix: getAbuseKeyPrefix(key || 'unknown'),
    reason: reason || 'unknown',
    violations: result.violations,
    blocked: result.blocked,
  });

  return result;
}
