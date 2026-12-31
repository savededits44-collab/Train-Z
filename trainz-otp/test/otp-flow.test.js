import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { processSendOtp, OTP_COLLECTION } from '../api/send-otp.js';
import { processVerifyOtp } from '../api/verify-otp.js';
import { sendOtpEmailViaBrevo } from '../lib/brevo.js';
import { buildOtpEmailTemplate } from '../lib/email-template.js';
import { hashKey, OTP_EXPIRY_SECONDS, RESEND_COOLDOWN_SECONDS } from '../lib/otp.js';

const TEST_SECRET = 'test-hmac-secret-at-least-32-chars-long-12345';

/**
 * Minimal in-memory Firestore double supporting collections, docs, and runTransaction.
 * Only used in tests — production uses real Cloud Firestore via firebase-admin.
 */
function createFakeFirestore() {
  const store = new Map();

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
    async runTransaction(fn) {
      const tx = {
        get: (ref) => ref.get(),
        set: (ref, data, opts) => ref.set(data, opts),
        update: (ref, partial) => ref.update(partial),
        delete: (ref) => ref.delete(),
      };
      return fn(tx);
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

describe('Trainz OTP backend', () => {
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

    // Verify OTP is never stored in plaintext
    const stored = db._store.get(`${OTP_COLLECTION}/${hashKey('email', 'newuser@example.com')}`);
    assert.ok(stored);
    assert.ok(stored.otpHash);
    assert.notEqual(stored.otpHash, '482913');
    assert.equal(stored.used, false);

    // Verify OTP -> creates Auth user + returns custom token
    const verifyRes = await processVerifyOtp(
      { email: 'newuser@example.com', otp: '482913', purpose: 'signup', name: 'Ayan', ip: '1.2.3.4', nowMs: nowMs + 30_000 },
      { db, auth, hmacSecret: TEST_SECRET, serverTimestamp: () => 'SERVER_TS' },
    );

    assert.equal(verifyRes.statusCode, 200);
    assert.equal(verifyRes.body.ok, true);
    assert.equal(verifyRes.body.isNewUser, true);
    assert.equal(verifyRes.body.emailVerified, true);
    assert.match(verifyRes.body.customToken, /^custom_token:uid_1:/);

    // Replay must be rejected
    const replayRes = await processVerifyOtp(
      { email: 'newuser@example.com', otp: '482913', purpose: 'signup', ip: '1.2.3.4', nowMs: nowMs + 40_000 },
      { db, auth, hmacSecret: TEST_SECRET, serverTimestamp: () => 'SERVER_TS' },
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
      { db, auth, hmacSecret: TEST_SECRET, generateOtp: () => '905122', sendEmail: async () => {} },
    );
    assert.equal(sendRes.statusCode, 200);

    const verifyRes = await processVerifyOtp(
      { email: 'athlete@trainz.app', otp: '905122', purpose: 'login', ip: '5.6.7.8', nowMs: nowMs + 10_000 },
      { db, auth, hmacSecret: TEST_SECRET, serverTimestamp: () => 'SERVER_TS' },
    );

    assert.equal(verifyRes.statusCode, 200);
    assert.equal(verifyRes.body.uid, 'existing_uid_99');
    assert.equal(verifyRes.body.isNewUser, false);
    assert.match(verifyRes.body.customToken, /^custom_token:existing_uid_99:/);

    // Existing profile fields preserved
    const profile = db._store.get('users/existing_uid_99');
    assert.equal(profile.role, 'CLIENT');
    assert.equal(profile.onboarded, true);
    assert.equal(profile.isEmailVerified, true);
    assert.equal(profile.lastLoginAt, 'SERVER_TS');
  });

  it('rejects login OTP request when account does not exist', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();
    const res = await processSendOtp(
      { email: 'missing@trainz.app', purpose: 'login', ip: '1.1.1.1', nowMs: 1_700_000_000_000 },
      { db, auth, hmacSecret: TEST_SECRET, sendEmail: async () => {} },
    );
    assert.equal(res.statusCode, 404);
    assert.equal(res.body.code, 'user_not_found');
  });

  it('enforces 60-second resend cooldown and invalidates old OTP on resend', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();
    const nowMs = 1_700_000_000_000;
    const codes = ['111111', '222222'];
    let idx = 0;

    const first = await processSendOtp(
      { email: 'cooldown@trainz.app', purpose: 'auto', ip: '2.2.2.2', nowMs },
      { db, auth, hmacSecret: TEST_SECRET, generateOtp: () => codes[idx++], sendEmail: async () => {} },
    );
    assert.equal(first.statusCode, 200);

    // Too soon (20s later)
    const tooSoon = await processSendOtp(
      { email: 'cooldown@trainz.app', purpose: 'auto', ip: '2.2.2.2', nowMs: nowMs + 20_000 },
      { db, auth, hmacSecret: TEST_SECRET, generateOtp: () => codes[idx++], sendEmail: async () => {} },
    );
    assert.equal(tooSoon.statusCode, 429);
    assert.equal(tooSoon.body.code, 'cooldown_active');
    assert.equal(tooSoon.body.retryAfterSeconds, 40);

    // After 60s -> succeeds
    const resend = await processSendOtp(
      { email: 'cooldown@trainz.app', purpose: 'auto', ip: '2.2.2.2', nowMs: nowMs + 60_000 },
      { db, auth, hmacSecret: TEST_SECRET, generateOtp: () => codes[idx++], sendEmail: async () => {} },
    );
    assert.equal(resend.statusCode, 200);

    // Old OTP fails
    const oldVerify = await processVerifyOtp(
      { email: 'cooldown@trainz.app', otp: '111111', ip: '2.2.2.2', nowMs: nowMs + 65_000 },
      { db, auth, hmacSecret: TEST_SECRET, serverTimestamp: () => 'TS' },
    );
    assert.equal(oldVerify.statusCode, 400);

    // New OTP succeeds
    const newVerify = await processVerifyOtp(
      { email: 'cooldown@trainz.app', otp: '222222', ip: '2.2.2.2', nowMs: nowMs + 70_000 },
      { db, auth, hmacSecret: TEST_SECRET, serverTimestamp: () => 'TS' },
    );
    assert.equal(newVerify.statusCode, 200);
  });

  it('expires OTP after 5 minutes', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();
    const nowMs = 1_700_000_000_000;

    await processSendOtp(
      { email: 'expire@trainz.app', purpose: 'auto', ip: '3.3.3.3', nowMs },
      { db, auth, hmacSecret: TEST_SECRET, generateOtp: () => '654321', sendEmail: async () => {} },
    );

    const expired = await processVerifyOtp(
      { email: 'expire@trainz.app', otp: '654321', ip: '3.3.3.3', nowMs: nowMs + 5 * 60 * 1000 + 1 },
      { db, auth, hmacSecret: TEST_SECRET },
    );
    assert.equal(expired.statusCode, 400);
    assert.equal(expired.body.code, 'otp_expired');
  });

  it('locks and invalidates OTP after 5 failed attempts', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();
    const nowMs = 1_700_000_000_000;

    await processSendOtp(
      { email: 'brute@trainz.app', purpose: 'auto', ip: '4.4.4.4', nowMs },
      { db, auth, hmacSecret: TEST_SECRET, generateOtp: () => '777888', sendEmail: async () => {} },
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

    // Correct OTP must still be rejected after lockout
    const afterLock = await processVerifyOtp(
      { email: 'brute@trainz.app', otp: '777888', ip: '4.4.4.4', nowMs: nowMs + 7000 },
      { db, auth, hmacSecret: TEST_SECRET },
    );
    assert.equal(afterLock.statusCode, 429);
    assert.equal(afterLock.body.code, 'max_attempts_exceeded');
  });

  it('enforces per-email rate limiting in Firestore', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();
    const baseMs = 1_700_000_000_000;

    for (let i = 0; i < 5; i++) {
      const ok = await processSendOtp(
        { email: 'limit@trainz.app', purpose: 'auto', ip: '9.9.9.9', nowMs: baseMs + i * 65_000 },
        { db, auth, hmacSecret: TEST_SECRET, generateOtp: () => '123456', sendEmail: async () => {} },
      );
      assert.equal(ok.statusCode, 200);
    }

    const blocked = await processSendOtp(
      { email: 'limit@trainz.app', purpose: 'auto', ip: '9.9.9.9', nowMs: baseMs + 5 * 65_000 },
      { db, auth, hmacSecret: TEST_SECRET, generateOtp: () => '123456', sendEmail: async () => {} },
    );
    assert.equal(blocked.statusCode, 429);
    assert.equal(blocked.body.code, 'rate_limited');
  });

  it('rolls back OTP doc if Brevo delivery fails', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();
    const res = await processSendOtp(
      { email: 'fail@trainz.app', purpose: 'auto', ip: '8.8.8.8', nowMs: 1_700_000_000_000 },
      {
        db,
        auth,
        hmacSecret: TEST_SECRET,
        sendEmail: async () => {
          throw new Error('Brevo 500');
        },
      },
    );
    assert.equal(res.statusCode, 502);
    assert.equal(res.body.code, 'email_delivery_failed');
    assert.equal(db._store.has(`${OTP_COLLECTION}/${hashKey('email', 'fail@trainz.app')}`), false);
  });

  it('validates invalid email and non-6-digit OTP inputs', async () => {
    const db = createFakeFirestore();
    const auth = createFakeAuth();

    const badEmail = await processSendOtp(
      { email: 'not-an-email', ip: '1.1.1.1' },
      { db, auth, hmacSecret: TEST_SECRET },
    );
    assert.equal(badEmail.statusCode, 400);

    const badOtp = await processVerifyOtp(
      { email: 'ok@trainz.app', otp: '12ab', ip: '1.1.1.1' },
      { db, auth, hmacSecret: TEST_SECRET },
    );
    assert.equal(badOtp.statusCode, 400);
  });

  it('builds Trainz-branded email template and sends valid Brevo REST API request', async () => {
    const template = buildOtpEmailTemplate({ otp: '482913', purpose: 'login', recipientName: 'Ayan' });
    assert.match(template.subject, /482913/);
    assert.match(template.html, /TRAIN/);
    assert.match(template.html, /#C8F135/);
    assert.match(template.html, /5 minutes/);
    assert.match(template.text, /482913/);

    process.env.BREVO_API_KEY = 'xkeysib-test';
    process.env.BREVO_SENDER_EMAIL = 'no-reply@trainz.app';
    process.env.BREVO_SENDER_NAME = 'TRAIN Z';

    let capturedUrl;
    let capturedOptions;
    await sendOtpEmailViaBrevo({
      toEmail: 'user@trainz.app',
      otp: '482913',
      purpose: 'login',
      recipientName: 'Ayan',
      fetchImpl: async (url, options) => {
        capturedUrl = url;
        capturedOptions = options;
        return { ok: true, json: async () => ({ messageId: 'msg_123' }) };
      },
    });

    assert.equal(capturedUrl, 'https://api.brevo.com/v3/smtp/email');
    assert.equal(capturedOptions.method, 'POST');
    assert.equal(capturedOptions.headers['api-key'], 'xkeysib-test');
    const body = JSON.parse(capturedOptions.body);
    assert.equal(body.sender.email, 'no-reply@trainz.app');
    assert.equal(body.to[0].email, 'user@trainz.app');
    assert.match(body.htmlContent, /482913/);
  });
});
