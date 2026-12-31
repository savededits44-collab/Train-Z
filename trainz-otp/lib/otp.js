import crypto from 'node:crypto';
import { SECURITY_DEFAULTS } from './config.js';

export const OTP_LENGTH = SECURITY_DEFAULTS.otp.length;
export const OTP_EXPIRY_SECONDS = SECURITY_DEFAULTS.otp.expirySeconds; // 5 minutes
export const RESEND_COOLDOWN_SECONDS = SECURITY_DEFAULTS.otp.resendCooldownSeconds; // 60 seconds
export const MAX_VERIFY_ATTEMPTS = SECURITY_DEFAULTS.otp.maxVerifyAttempts;

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
const OTP_REGEX = /^\d{6}$/;

/**
 * Normalizes and lowercases an email address.
 */
export function normalizeEmail(raw) {
  if (typeof raw !== 'string') return '';
  return raw.trim().toLowerCase();
}

/**
 * Validates a normalized email address.
 */
export function isValidEmail(email) {
  return typeof email === 'string' && email.length <= 254 && EMAIL_REGEX.test(email);
}

/**
 * Validates a 6-digit numeric OTP string.
 */
export function isValidOtp(otp) {
  return typeof otp === 'string' && OTP_REGEX.test(otp.trim());
}

/**
 * Generates a cryptographically secure 6-digit OTP code.
 */
export function generateOtp() {
  return crypto.randomInt(100000, 1000000).toString();
}

/**
 * Derives a stable, opaque Firestore document ID from a key (e.g. email or IP)
 * so raw PII is never exposed in document paths.
 */
export function hashKey(prefix, value) {
  const digest = crypto.createHash('sha256').update(`${prefix}:${value}`).digest('hex');
  return `${prefix}_${digest}`;
}

/**
 * Computes an HMAC-SHA256 hash bound to both the email and the OTP code.
 */
export function hashOtp(email, otp, secret = process.env.OTP_HMAC_SECRET) {
  if (!secret || secret.length < 16) {
    throw new Error('OTP_HMAC_SECRET environment variable must be at least 16 characters.');
  }
  return crypto
    .createHmac('sha256', secret)
    .update(`${normalizeEmail(email)}:${otp.trim()}`)
    .digest('hex');
}

/**
 * Constant-time comparison for hex HMAC digests.
 */
export function verifyOtpHash(email, candidateOtp, storedHash, secret = process.env.OTP_HMAC_SECRET) {
  if (typeof storedHash !== 'string' || !storedHash) return false;
  const candidateHash = hashOtp(email, candidateOtp, secret);
  const a = Buffer.from(candidateHash, 'hex');
  const b = Buffer.from(storedHash, 'hex');
  if (a.length !== b.length) return false;
  return crypto.timingSafeEqual(a, b);
}

/**
 * Sanitizes an optional auth purpose string.
 * - 'signup': requires email not to already have a completed account (when checked)
 * - 'login': authenticates an existing user
 * - 'verify': verifies email for an existing authenticated session
 * - 'auto': default; finds existing user or creates a new one on verify
 */
export function normalizePurpose(raw) {
  const value = typeof raw === 'string' ? raw.trim().toLowerCase() : 'auto';
  if (value === 'signup' || value === 'login' || value === 'verify') {
    return value;
  }
  return 'auto';
}
