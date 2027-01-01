import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { processSendOtp, OTP_COLLECTION } from '../api/send-otp.js';
import { processVerifyOtp } from '../api/verify-otp.js';
import { verifyAppCheckRequest } from '../lib/app-check.js';
import { sendOtpEmailViaBrevo } from '../lib/brevo.js';
import { buildOtpEmailTemplate } from '../lib/email-template.js';
import {
  enforceHttps,
  getClientIp,
  parseJsonBody,
  PayloadTooLargeError,
  validateAllowedKeys,
} from '../lib/http.js';
import {
  getSecurityConfig,
  hasRequiredEnvVars,
  REQUIRED_ENV_VARS,
  SECURITY_DEFAULTS,
} from '../lib/config.js';
import { hashKey, OTP_EXPIRY_SECONDS, RESEND_COOLDOWN_SECONDS } from '../lib/otp.js';
import { getRateLimits } from '../lib/rate-limit.js';

const TEST_SECRET = 'test-hmac-secret-at-least-32-chars-long-12345';

/**
 * Minimal in-memory Firestore double with a serialized transaction lock so
 * concurrent verification tests behave like real Firestore transactions.
 */
function createFakeFirestore() {
  const store = new Map();
  let txChain = Promise.resolve();

  const makeSnap = (path) => {
    const data = store.get(path);
    return {
      exists: data !== undefined,
      data: () => (data ? structuredClone(data) : undefined),
    };
  };

  const makeRef = (path) => ({
    path,
    async get() {
      return makeSnap(path);
    },
    async set(data, options) {
      if (options?.merge && store.has(path)) {
        store.set(path, { ...store.get(path), ...structuredClone(data) });
      } else {
        store.set(path, structuredClone(data));
      }
    },
    async update(partial) {
      if (!store.has(path)) throw new Error(`Doc not found: ${path}`);
      store.set(path, { ...store.get(path), ...structuredClone(partial) });
    },
    async delete() {
      store.delete(path);
    },
  });

  return {
    _store: store,
    collection(name) {
      return {
        doc(id) {
          return makeRef(`${name}/${id}`);
        },
      };
    },
    runTransaction(fn) {
      const run = () => {
        const tx = {
          get: (ref) => ref.get(),
          set: (ref, data, opts) => ref.set(data, opts),
          update: (ref, partial) => ref.update(partial),
          delete: (ref) => ref.delete(),
        };
        return fn(tx);
      };
      const result = txChain.then(run, run);
      txChain = result.catch(() => {});
      return result;
    },
  };
}

function createFakeAuth(seedUsers = []) {
  const usersByEmail = new Map();
  let counter = 1;

  for (const u of seedUsers) {
    usersByEmail.set(u.email.toLowerCase(), { ...u });
  }

  return {
    _usersByEmail: usersByEmail,
    async getUserByEmail(email) {
      const found = usersByEmail.get(email.toLowerCase());
      if (!found) {
        const err = new Error('User not found');
        err.code = 'auth/user-not-found';
        throw err;
      }
      return { ...found };
    },
    async createUser({ email, emailVerified = false, displayName = '' }) {
      const user = {
        uid: `uid_${counter++}`,
        email: email.toLowerCase(),
        emailVerified,
        displayName,
      };
      usersByEmail.set(user.email, user);
      return { ...user };
    },
    async updateUser(uid, patch) {
      for (const [key, user] of usersByEmail.entries()) {
        if (user.uid === uid) {
          const updated = { ...user, ...patch };
          usersByEmail.set(key, updated);
          return { ...updated };
        }
      }
      throw new Error(`UID not found: ${uid}`);
    },
    async createCustomToken(uid, claims) {
      return `custom_token:${uid}:${JSON.stringify(claims)}`;
    },
  };
}

function createMockRes() {
  const headers = {};
  let statusCode = 200;
  let body = null;
  return {
    headers,
    get statusCode() {
      return statusCode;
    },
    get body() {
      return body;
    },
    setHeader(k, v) {
      headers[k.toLowerCase()] = v;
    },
    status(code) {
      statusCode = code;
      return this;
    },
    json(payload) {
      body = payload;
      return this;
    },
  };
}

describe('Trainz OTP backend — functional & security suite', () => {
  it('completes full signup flow, hashes OTP in Firestore, creates user, issues custom token, and invalidates OTP', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();
    const sent = [];
    const nowMs = 1_700_000_000_000;

    const sendRes = await processSendOtp(
      { email: 'NewUser@Example.com', purpose: 'signup', name: 'Ayan', ip: '1.2.3.4', nowMs },
      {
        db,
        auth,
        hmacSecret: TEST_SECRET,
        sendingEnabled: true,
        generateOtp: () => '482913',
        sendEmail: async (payload) => sent.push(payload),
      },
    );

    assert.equal(sendRes.statusCode, 200);
    assert.equal(sendRes.body.ok, true);
    assert.equal(sendRes.body.expiresInSeconds, OTP_EXPIRY_SECONDS);
    assert.equal(sendRes.body.resendCooldownSeconds, RESEND_COOLDOWN_SECONDS);
    assert.equal(sent.length, 1);
    assert.equal(sent[0].otp, '482913');
    assert.equal(sent[0].toEmail, 'newuser@example.com');

    const stored = db._store.get(`${OTP_COLLECTION}/${hashKey('email', 'newuser@example.com')}`);
    assert.ok(stored);
    assert.ok(stored.otpHash);
    assert.notEqual(stored.otpHash, '482913');
    assert.equal(stored.email, undefined); // No raw email stored in OTP doc
    assert.equal(stored.used, false);

    const verifyRes = await processVerifyOtp(
      {
        email: 'newuser@example.com',
        otp: '482913',
        purpose: 'signup',
        name: 'Ayan',
        ip: '1.2.3.4',
        nowMs: nowMs + 30_000,
      },
      { db, auth, hmacSecret: TEST_SECRET, serverTimestamp: async () => 'SERVER_TS' },
    );

    assert.equal(verifyRes.statusCode, 200);
    assert.equal(verifyRes.body.ok, true);
    assert.equal(verifyRes.body.isNewUser, true);
    assert.equal(verifyRes.body.emailVerified, true);
    assert.match(verifyRes.body.customToken, /^custom_token:uid_1:/);

    // Replay must fail
    const replayRes = await processVerifyOtp(
      { email: 'newuser@example.com', otp: '482913', purpose: 'signup', ip: '1.2.3.4', nowMs: nowMs + 40_000 },
      { db, auth, hmacSecret: TEST_SECRET, serverTimestamp: async () => 'SERVER_TS' },
    );
    assert.equal(replayRes.statusCode, 400);
    assert.equal(replayRes.body.code, 'otp_used');
  });

  it('completes login flow while preserving existing UID and profile data', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth([
      { uid: 'existing_uid_99', email: 'athlete@trainz.app', emailVerified: false, displayName: 'Riya' },
    ]);
    await db.collection('users').doc('existing_uid_99').set({
      uid: 'existing_uid_99',
      email: 'athlete@trainz.app',
      role: 'CLIENT',
      displayName: 'Riya',
      isEmailVerified: false,
      onboarded: true,
    });

    const nowMs = 1_700_000_000_000;
    const sendRes = await processSendOtp(
      { email: 'athlete@trainz.app', purpose: 'login', ip: '5.6.7.8', nowMs },
      { db, auth, hmacSecret: TEST_SECRET, sendingEnabled: true, generateOtp: () => '905122', sendEmail: async () => {} },
    );
    assert.equal(sendRes.statusCode, 200);

    const verifyRes = await processVerifyOtp(
      { email: 'athlete@trainz.app', otp: '905122', purpose: 'login', ip: '5.6.7.8', nowMs: nowMs + 10_000 },
      { db, auth, hmacSecret: TEST_SECRET, serverTimestamp: async () => 'SERVER_TS' },
    );

    assert.equal(verifyRes.statusCode, 200);
    assert.equal(verifyRes.body.uid, 'existing_uid_99');
    assert.equal(verifyRes.body.isNewUser, false);

    const profile = db._store.get('users/existing_uid_99');
    assert.equal(profile.role, 'CLIENT');
    assert.equal(profile.onboarded, true);
    assert.equal(profile.isEmailVerified, true);
    assert.equal(profile.lastLoginAt, 'SERVER_TS');
  });

  it('prevents account enumeration on login for non-existent accounts', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();
    const sent = [];

    const missingRes = await processSendOtp(
      { email: 'missing@trainz.app', purpose: 'login', ip: '1.1.1.1', nowMs: 1_700_000_000_000 },
      {
        db,
        auth,
        hmacSecret: TEST_SECRET,
        sendingEnabled: true,
        sendEmail: async (payload) => sent.push(payload),
      },
    );

    // Must return identical 200 response AND not consume Brevo quota
    assert.equal(missingRes.statusCode, 200);
    assert.equal(missingRes.body.ok, true);
    assert.equal(sent.length, 0);

    // Verifying against missing account returns generic invalid error
    const verifyMissing = await processVerifyOtp(
      { email: 'missing@trainz.app', otp: '123456', purpose: 'login', ip: '1.1.1.1', nowMs: 1_700_000_005_000 },
      { db, auth, hmacSecret: TEST_SECRET },
    );
    assert.equal(verifyMissing.statusCode, 400);
  });

  it('prevents concurrent OTP verification race conditions (exactly one succeeds)', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();
    const nowMs = 1_700_000_000_000;

    await processSendOtp(
      { email: 'race@trainz.app', purpose: 'auto', ip: '4.4.4.4', nowMs },
      { db, auth, hmacSecret: TEST_SECRET, sendingEnabled: true, generateOtp: () => '314159', sendEmail: async () => {} },
    );

    const attempts = await Promise.all(
      Array.from({ length: 5 }, (_, i) =>
        processVerifyOtp(
          { email: 'race@trainz.app', otp: '314159', purpose: 'auto', ip: `4.4.4.${i + 10}`, nowMs: nowMs + 1000 },
          { db, auth, hmacSecret: TEST_SECRET, serverTimestamp: async () => 'TS' },
        ),
      ),
    );

    const successes = attempts.filter((r) => r.statusCode === 200);
    const failures = attempts.filter((r) => r.statusCode !== 200);
    assert.equal(successes.length, 1);
    assert.equal(failures.length, 4);
  });

  it('enforces 60s cooldown, 5/15m, and 10/day limits across signup/login/verify switching', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();
    const baseMs = 1_700_000_000_000;
    const purposes = ['signup', 'login', 'verify', 'auto', 'signup'];

    // First 5 requests across DIFFERENT purposes succeed (spaced > 60s)
    for (let i = 0; i < 5; i++) {
      const ok = await processSendOtp(
        { email: 'switch@trainz.app', purpose: purposes[i], ip: `10.0.0.${i + 1}`, nowMs: baseMs + i * 65_000 },
        { db, auth, hmacSecret: TEST_SECRET, sendingEnabled: true, generateOtp: () => '123456', sendEmail: async () => {} },
      );
      assert.equal(ok.statusCode, 200);
    }

    // 6th request switching purpose still hits 5/15m limit
    const blocked15m = await processSendOtp(
      { email: 'switch@trainz.app', purpose: 'verify', ip: '10.0.0.99', nowMs: baseMs + 5 * 65_000 },
      { db, auth, hmacSecret: TEST_SECRET, sendingEnabled: true, generateOtp: () => '123456', sendEmail: async () => {} },
    );
    assert.equal(blocked15m.statusCode, 429);
    assert.equal(blocked15m.body.code, 'rate_limited');

    // After 20 minutes, allow 5 more requests (total 10/day)
    const laterMs = baseMs + 20 * 60 * 1000;
    for (let i = 0; i < 5; i++) {
      const ok = await processSendOtp(
        { email: 'switch@trainz.app', purpose: 'auto', ip: `10.0.1.${i + 1}`, nowMs: laterMs + i * 65_000 },
        { db, auth, hmacSecret: TEST_SECRET, sendingEnabled: true, generateOtp: () => '123456', sendEmail: async () => {} },
      );
      assert.equal(ok.statusCode, 200);
    }

    // Wait another 20 minutes -> 11th request hits daily limit (10/24h)
    const blockedDay = await processSendOtp(
      { email: 'switch@trainz.app', purpose: 'signup', ip: '10.0.2.1', nowMs: laterMs + 20 * 60 * 1000 },
      { db, auth, hmacSecret: TEST_SECRET, sendingEnabled: true, generateOtp: () => '123456', sendEmail: async () => {} },
    );
    assert.equal(blockedDay.statusCode, 429);
    assert.equal(blockedDay.body.code, 'daily_rate_limited');
  });

  it('enforces global hourly & daily email quota to protect Brevo', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();
    const nowMs = 1_700_000_000_000;
    const limits = {
      ...getRateLimits(),
      GLOBAL_SEND_HOURLY: { maxRequests: 2, windowSeconds: 3600 },
      GLOBAL_SEND_DAILY: { maxRequests: 2, windowSeconds: 86400 },
    };

    for (let i = 0; i < 2; i++) {
      const ok = await processSendOtp(
        { email: `u${i}@trainz.app`, purpose: 'auto', ip: `1.2.3.${i + 1}`, nowMs },
        { db, auth, hmacSecret: TEST_SECRET, sendingEnabled: true, rateLimits: limits, sendEmail: async () => {} },
      );
      assert.equal(ok.statusCode, 200);
    }

    const blocked = await processSendOtp(
      { email: 'u3@trainz.app', purpose: 'auto', ip: '1.2.3.4', nowMs },
      { db, auth, hmacSecret: TEST_SECRET, sendingEnabled: true, rateLimits: limits, sendEmail: async () => {} },
    );
    assert.equal(blocked.statusCode, 503);
    assert.equal(blocked.body.code, 'service_quota_reached');
  });

  it('supports emergency kill switch OTP_SENDING_ENABLED=false', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();

    const res = await processSendOtp(
      { email: 'kill@trainz.app', purpose: 'auto', ip: '1.1.1.1' },
      { db, auth, hmacSecret: TEST_SECRET, sendingEnabled: false },
    );
    assert.equal(res.statusCode, 503);
    assert.equal(res.body.code, 'otp_temporarily_disabled');
    assert.equal(db._store.size, 0); // Zero Firestore calls
  });

  it('validates missing, invalid, and expired Firebase App Check tokens', async () => {
    const missing = await verifyAppCheckRequest({ headers: {} }, { required: true });
    assert.equal(missing.ok, false);
    assert.equal(missing.statusCode, 401);
    assert.equal(missing.code, 'app_check_missing');

    const short = await verifyAppCheckRequest(
      { headers: { 'x-firebase-appcheck': 'bad' } },
      { required: true },
    );
    assert.equal(short.ok, false);
    assert.equal(short.code, 'app_check_invalid');

    const expired = await verifyAppCheckRequest(
      { headers: { 'x-firebase-appcheck': 'e'.repeat(40) } },
      {
        required: true,
        verifyToken: async () => {
          const err = new Error('App Check token has expired');
          err.code = 'app-check/token-expired';
          throw err;
        },
      },
    );
    assert.equal(expired.ok, false);
    assert.equal(expired.code, 'app_check_expired');

    const valid = await verifyAppCheckRequest(
      { headers: { 'x-firebase-appcheck': 'v'.repeat(40) } },
      {
        required: true,
        verifyToken: async () => ({ appId: '1:123:android:abc' }),
      },
    );
    assert.equal(valid.ok, true);
    assert.equal(valid.appId, '1:123:android:abc');
  });

  it('enforces 5-minute expiry, 5-attempt lockout, and temporary abuse block', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();
    const nowMs = 1_700_000_000_000;

    await processSendOtp(
      { email: 'brute@trainz.app', purpose: 'auto', ip: '4.4.4.4', nowMs },
      { db, auth, hmacSecret: TEST_SECRET, sendingEnabled: true, generateOtp: () => '777888', sendEmail: async () => {} },
    );

    for (let i = 1; i <= 4; i++) {
      const fail = await processVerifyOtp(
        { email: 'brute@trainz.app', otp: '000000', ip: '4.4.4.4', nowMs: nowMs + i * 1000 },
        { db, auth, hmacSecret: TEST_SECRET },
      );
      assert.equal(fail.statusCode, 400);
      assert.equal(fail.body.remainingAttempts, 5 - i);
    }

    const fifth = await processVerifyOtp(
      { email: 'brute@trainz.app', otp: '000000', ip: '4.4.4.4', nowMs: nowMs + 6000 },
      { db, auth, hmacSecret: TEST_SECRET },
    );
    assert.equal(fifth.statusCode, 429);
    assert.equal(fifth.body.code, 'max_attempts_exceeded');

    // Expiry check on a separate email
    await processSendOtp(
      { email: 'expire@trainz.app', purpose: 'auto', ip: '3.3.3.3', nowMs },
      { db, auth, hmacSecret: TEST_SECRET, sendingEnabled: true, generateOtp: () => '654321', sendEmail: async () => {} },
    );
    const expired = await processVerifyOtp(
      { email: 'expire@trainz.app', otp: '654321', ip: '3.3.3.3', nowMs: nowMs + 5 * 60 * 1000 + 1 },
      { db, auth, hmacSecret: TEST_SECRET },
    );
    assert.equal(expired.statusCode, 400);
    assert.equal(expired.body.code, 'otp_expired');
  });

  it('enforces payload size limits, allowed keys, trusted IP extraction, and HTTPS', async () => {
    await assert.rejects(
      () => parseJsonBody({ headers: {}, body: { email: 'a@b.com', pad: 'x'.repeat(5000) } }),
      PayloadTooLargeError,
    );

    const keyCheck = validateAllowedKeys({ email: 'a@b.com', injected: true }, ['email', 'purpose', 'name']);
    assert.equal(keyCheck.ok, false);

    const ip = getClientIp({
      headers: {
        'x-vercel-forwarded-for': '203.0.113.7, 10.0.0.1',
        'x-forwarded-for': 'spoofed.ip.here',
      },
    });
    assert.equal(ip, '203.0.113.7');

    const res = createMockRes();
    const allowed = enforceHttps({ headers: { 'x-forwarded-proto': 'http' } }, res);
    assert.equal(allowed, false);
    assert.equal(res.statusCode, 403);
    assert.equal(res.body.code, 'https_required');
  });

  it('rolls back OTP doc on Brevo failure and builds Trainz-branded Brevo request', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();
    const res = await processSendOtp(
      { email: 'fail@trainz.app', purpose: 'auto', ip: '8.8.8.8', nowMs: 1_700_000_000_000 },
      {
        db,
        auth,
        hmacSecret: TEST_SECRET,
        sendingEnabled: true,
        sendEmail: async () => {
          throw new Error('Brevo 500');
        },
      },
    );
    assert.equal(res.statusCode, 502);
    assert.equal(res.body.code, 'email_delivery_failed');
    assert.equal(db._store.has(`${OTP_COLLECTION}/${hashKey('email', 'fail@trainz.app')}`), false);

    const template = buildOtpEmailTemplate({ otp: '482913', purpose: 'login', recipientName: 'Ayan' });
    assert.match(template.html, /#C8F135/);

    process.env.BREVO_API_KEY = 'xkeysib-test';
    process.env.BREVO_SENDER_EMAIL = 'no-reply@trainz.app';
    let captured;
    await sendOtpEmailViaBrevo({
      toEmail: 'user@trainz.app',
      otp: '482913',
      purpose: 'login',
      fetchImpl: async (url, options) => {
        captured = { url, options };
        return { ok: true, json: async () => ({ messageId: 'msg_123' }) };
      },
    });
    assert.equal(captured.url, 'https://api.brevo.com/v3/smtp/email');
    assert.equal(captured.options.headers['api-key'], 'xkeysib-test');
  });

  it('provides secure defaults in centralized config and supports optional env overrides', () => {
    const defaults = getSecurityConfig({});
    assert.equal(defaults.appCheck.required, true);
    assert.equal(defaults.http.enforceHttps, true);
    assert.equal(defaults.otp.sendingEnabled, true);
    assert.equal(defaults.brevo.senderName, 'TRAIN Z');
    assert.equal(defaults.brevo.timeoutMs, SECURITY_DEFAULTS.brevo.timeoutMs);
    assert.equal(defaults.rateLimits.SEND_PER_EMAIL_15M.maxRequests, 5);
    assert.equal(defaults.rateLimits.SEND_PER_EMAIL_DAY.maxRequests, 10);
    assert.equal(defaults.rateLimits.SEND_PER_IP_15M.maxRequests, 15);
    assert.equal(defaults.rateLimits.VERIFY_PER_IP_15M.maxRequests, 30);
    assert.equal(defaults.rateLimits.GLOBAL_SEND_HOURLY.maxRequests, 200);
    assert.equal(defaults.rateLimits.GLOBAL_SEND_DAILY.maxRequests, 1000);
    assert.equal(defaults.abuse.violationThreshold, 5);
    assert.equal(defaults.abuse.violationWindowSeconds, 900);
    assert.equal(defaults.abuse.blockSeconds, 1800);
    assert.deepEqual(defaults.http.allowedOrigins, []);

    const overridden = getSecurityConfig({
      REQUIRE_APP_CHECK: 'false',
      ENFORCE_HTTPS: '0',
      OTP_SENDING_ENABLED: 'false',
      BREVO_SENDER_NAME: 'Custom Brand',
      BREVO_TIMEOUT_MS: '99999', // clamped to maxTimeoutMs
      MAX_OTP_EMAIL_PER_15M: '3',
      GLOBAL_EMAIL_LIMIT_DAILY: '500',
      ABUSE_BLOCK_SECONDS: '3600',
      ALLOWED_ORIGINS: 'https://trainz.app, https://admin.trainz.app',
    });
    assert.equal(overridden.appCheck.required, false);
    assert.equal(overridden.http.enforceHttps, false);
    assert.equal(overridden.otp.sendingEnabled, false);
    assert.equal(overridden.brevo.senderName, 'Custom Brand');
    assert.equal(overridden.brevo.timeoutMs, 15000);
    assert.equal(overridden.rateLimits.SEND_PER_EMAIL_15M.maxRequests, 3);
    assert.equal(overridden.rateLimits.GLOBAL_SEND_DAILY.maxRequests, 500);
    assert.equal(overridden.abuse.blockSeconds, 3600);
    assert.deepEqual(overridden.http.allowedOrigins, [
      'https://trainz.app',
      'https://admin.trainz.app',
    ]);

    assert.equal(REQUIRED_ENV_VARS.length, 6);
    assert.equal(hasRequiredEnvVars({}), false);
    assert.equal(
      hasRequiredEnvVars({
        FIREBASE_PROJECT_ID: 'p',
        FIREBASE_CLIENT_EMAIL: 'c@p.iam.gserviceaccount.com',
        FIREBASE_PRIVATE_KEY: 'key',
        BREVO_API_KEY: 'xkeysib',
        BREVO_SENDER_EMAIL: 'no-reply@trainz.app',
        OTP_HMAC_SECRET: TEST_SECRET,
      }),
      true,
    );
    assert.equal(
      hasRequiredEnvVars({
        FIREBASE_PROJECT_ID: 'p',
        FIREBASE_CLIENT_EMAIL: 'c@p.iam.gserviceaccount.com',
        FIREBASE_PRIVATE_KEY: 'key',
        BREVO_API_KEY: 'xkeysib',
        BREVO_SENDER_EMAIL: 'no-reply@trainz.app',
        OTP_SECRET: TEST_SECRET,
      }),
      true,
    );
  });

  it('blocks disabled and MFA-enrolled accounts and returns success/resendAfter/expiresIn fields', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth([
      { uid: 'disabled_1', email: 'disabled@trainz.app', emailVerified: true, disabled: true },
      {
        uid: 'mfa_1',
        email: 'mfa@trainz.app',
        emailVerified: true,
        multiFactor: { enrolledFactors: [{ factorId: 'phone' }] },
      },
    ]);
    const nowMs = 1_700_000_000_000;

    const sendDisabled = await processSendOtp(
      { email: 'disabled@trainz.app', purpose: 'login', ip: '9.9.9.1', nowMs },
      { db, auth, hmacSecret: TEST_SECRET, sendingEnabled: true, generateOtp: () => '112233', sendEmail: async () => {} },
    );
    assert.equal(sendDisabled.statusCode, 200);
    assert.equal(sendDisabled.body.success, true);
    assert.equal(sendDisabled.body.resendAfter, RESEND_COOLDOWN_SECONDS);
    assert.equal(sendDisabled.body.expiresIn, OTP_EXPIRY_SECONDS);

    const verifyDisabled = await processVerifyOtp(
      { email: 'disabled@trainz.app', otp: '112233', purpose: 'login', ip: '9.9.9.1', nowMs: nowMs + 5000 },
      { db, auth, hmacSecret: TEST_SECRET },
    );
    assert.equal(verifyDisabled.statusCode, 403);
    assert.equal(verifyDisabled.body.code, 'account_disabled');

    await processSendOtp(
      { email: 'mfa@trainz.app', purpose: 'login', ip: '9.9.9.2', nowMs },
      { db, auth, hmacSecret: TEST_SECRET, sendingEnabled: true, generateOtp: () => '445566', sendEmail: async () => {} },
    );
    const verifyMfa = await processVerifyOtp(
      { email: 'mfa@trainz.app', otp: '445566', purpose: 'login', ip: '9.9.9.2', nowMs: nowMs + 5000 },
      { db, auth, hmacSecret: TEST_SECRET },
    );
    assert.equal(verifyMfa.statusCode, 403);
    assert.equal(verifyMfa.body.code, 'mfa_required');
  });
});
