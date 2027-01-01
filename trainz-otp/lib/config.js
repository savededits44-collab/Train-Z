/**
 * Centralized security, rate-limit, timeout, and abuse-protection configuration.
 *
 * All settings below ship with secure production defaults so Vercel deployments
 * only require the mandatory credentials listed in `.env.example`.
 *
 * Every setting can still be overridden at runtime via its corresponding
 * optional environment variable when needed.
 */

export const REQUIRED_ENV_VARS = Object.freeze([
  'FIREBASE_PROJECT_ID',
  'FIREBASE_CLIENT_EMAIL',
  'FIREBASE_PRIVATE_KEY',
  'BREVO_API_KEY',
  'BREVO_SENDER_EMAIL',
  'OTP_HMAC_SECRET',
]);

export const SECURITY_DEFAULTS = Object.freeze({
  otp: Object.freeze({
    length: 6,
    expirySeconds: 5 * 60, // 5 minutes
    resendCooldownSeconds: 60, // 60 seconds
    maxVerifyAttempts: 5,
    sendingEnabled: true,
  }),
  appCheck: Object.freeze({
    required: true,
  }),
  http: Object.freeze({
    enforceHttps: true,
    maxBodyBytes: 4096, // 4 KB strict payload limit
    allowedOrigins: Object.freeze([]),
  }),
  brevo: Object.freeze({
    senderName: 'TRAIN Z',
    timeoutMs: 10000,
    minTimeoutMs: 2000,
    maxTimeoutMs: 15000,
  }),
  rateLimits: Object.freeze({
    sendPerEmail15m: Object.freeze({ maxRequests: 5, windowSeconds: 15 * 60 }),
    sendPerEmailDay: Object.freeze({ maxRequests: 10, windowSeconds: 24 * 60 * 60 }),
    sendPerIp15m: Object.freeze({ maxRequests: 15, windowSeconds: 15 * 60 }),
    verifyPerIp15m: Object.freeze({ maxRequests: 30, windowSeconds: 15 * 60 }),
    globalSendHourly: Object.freeze({ maxRequests: 200, windowSeconds: 60 * 60 }),
    globalSendDaily: Object.freeze({ maxRequests: 1000, windowSeconds: 24 * 60 * 60 }),
  }),
  abuse: Object.freeze({
    violationWindowSeconds: 15 * 60, // 15 minutes
    violationThreshold: 5,
    blockSeconds: 30 * 60, // 30 minutes
  }),
});

function parsePositiveInt(raw, fallback) {
  const n = Number.parseInt(String(raw ?? ''), 10);
  return Number.isFinite(n) && n > 0 ? n : fallback;
}

function parseBoolean(raw, fallback) {
  if (raw === undefined || raw === null || String(raw).trim() === '') {
    return fallback;
  }
  const normalized = String(raw).trim().toLowerCase();
  if (normalized === 'false' || normalized === '0') return false;
  if (normalized === 'true' || normalized === '1') return true;
  return fallback;
}

function parseAllowedOrigins(raw) {
  const value = String(raw ?? '').trim();
  if (!value) return SECURITY_DEFAULTS.http.allowedOrigins;
  return value
    .split(',')
    .map((item) => item.trim())
    .filter(Boolean);
}

/**
 * Returns the resolved security configuration using secure defaults and
 * applying any optional environment variable overrides present on `env`.
 */
export function getSecurityConfig(env = process.env) {
  const rawTimeout = parsePositiveInt(env.BREVO_TIMEOUT_MS, SECURITY_DEFAULTS.brevo.timeoutMs);
  const timeoutMs = Math.min(
    SECURITY_DEFAULTS.brevo.maxTimeoutMs,
    Math.max(SECURITY_DEFAULTS.brevo.minTimeoutMs, rawTimeout),
  );

  return {
    otp: {
      length: SECURITY_DEFAULTS.otp.length,
      expirySeconds: SECURITY_DEFAULTS.otp.expirySeconds,
      resendCooldownSeconds: SECURITY_DEFAULTS.otp.resendCooldownSeconds,
      maxVerifyAttempts: SECURITY_DEFAULTS.otp.maxVerifyAttempts,
      sendingEnabled: parseBoolean(
        env.OTP_SENDING_ENABLED,
        SECURITY_DEFAULTS.otp.sendingEnabled,
      ),
    },
    appCheck: {
      required: parseBoolean(env.REQUIRE_APP_CHECK, SECURITY_DEFAULTS.appCheck.required),
    },
    http: {
      enforceHttps: parseBoolean(env.ENFORCE_HTTPS, SECURITY_DEFAULTS.http.enforceHttps),
      maxBodyBytes: SECURITY_DEFAULTS.http.maxBodyBytes,
      allowedOrigins: parseAllowedOrigins(env.ALLOWED_ORIGINS),
    },
    brevo: {
      senderName: env.BREVO_SENDER_NAME?.trim() || SECURITY_DEFAULTS.brevo.senderName,
      timeoutMs,
    },
    rateLimits: {
      SEND_PER_EMAIL_15M: {
        maxRequests: parsePositiveInt(
          env.MAX_OTP_EMAIL_PER_15M,
          SECURITY_DEFAULTS.rateLimits.sendPerEmail15m.maxRequests,
        ),
        windowSeconds: SECURITY_DEFAULTS.rateLimits.sendPerEmail15m.windowSeconds,
      },
      SEND_PER_EMAIL_DAY: {
        maxRequests: parsePositiveInt(
          env.MAX_OTP_EMAIL_PER_DAY,
          SECURITY_DEFAULTS.rateLimits.sendPerEmailDay.maxRequests,
        ),
        windowSeconds: SECURITY_DEFAULTS.rateLimits.sendPerEmailDay.windowSeconds,
      },
      SEND_PER_IP_15M: {
        maxRequests: parsePositiveInt(
          env.MAX_OTP_IP_PER_15M,
          SECURITY_DEFAULTS.rateLimits.sendPerIp15m.maxRequests,
        ),
        windowSeconds: SECURITY_DEFAULTS.rateLimits.sendPerIp15m.windowSeconds,
      },
      VERIFY_PER_IP_15M: {
        maxRequests: parsePositiveInt(
          env.MAX_VERIFY_IP_PER_15M,
          SECURITY_DEFAULTS.rateLimits.verifyPerIp15m.maxRequests,
        ),
        windowSeconds: SECURITY_DEFAULTS.rateLimits.verifyPerIp15m.windowSeconds,
      },
      GLOBAL_SEND_HOURLY: {
        maxRequests: parsePositiveInt(
          env.GLOBAL_EMAIL_LIMIT_HOURLY,
          SECURITY_DEFAULTS.rateLimits.globalSendHourly.maxRequests,
        ),
        windowSeconds: SECURITY_DEFAULTS.rateLimits.globalSendHourly.windowSeconds,
      },
      GLOBAL_SEND_DAILY: {
        maxRequests: parsePositiveInt(
          env.GLOBAL_EMAIL_LIMIT_DAILY,
          SECURITY_DEFAULTS.rateLimits.globalSendDaily.maxRequests,
        ),
        windowSeconds: SECURITY_DEFAULTS.rateLimits.globalSendDaily.windowSeconds,
      },
    },
    abuse: {
      violationWindowSeconds: parsePositiveInt(
        env.ABUSE_VIOLATION_WINDOW_SECONDS,
        SECURITY_DEFAULTS.abuse.violationWindowSeconds,
      ),
      violationThreshold: parsePositiveInt(
        env.ABUSE_VIOLATION_THRESHOLD,
        SECURITY_DEFAULTS.abuse.violationThreshold,
      ),
      blockSeconds: parsePositiveInt(
        env.ABUSE_BLOCK_SECONDS,
        SECURITY_DEFAULTS.abuse.blockSeconds,
      ),
    },
  };
}

/**
 * Returns true when all mandatory deployment environment variables are set.
 */
export function hasRequiredEnvVars(env = process.env) {
  const hasSecret = Boolean(env.OTP_HMAC_SECRET?.trim() || env.OTP_SECRET?.trim());
  const others = REQUIRED_ENV_VARS.filter((name) => name !== 'OTP_HMAC_SECRET');
  return hasSecret && others.every((name) => Boolean(env[name]?.trim()));
}
