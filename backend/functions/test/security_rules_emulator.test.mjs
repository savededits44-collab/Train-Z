/**
 * Step 1 Security Emulator Test Suite (zero external npm dependencies).
 *
 * Runs directly against real Firebase Firestore & Storage emulators via:
 *   npx firebase-tools emulators:exec --only firestore,storage \
 *     "node backend/functions/test/security_rules_emulator.test.mjs"
 *
 * Verifies every Step 1 attack FAILS and normal flows SUCCEED.
 */
import assert from 'node:assert/strict';

const PROJECT_ID = process.env.GCLOUD_PROJECT || 'train-x-b2173';
const FIRESTORE_HOST = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
const STORAGE_HOST = process.env.FIREBASE_STORAGE_EMULATOR_HOST || '127.0.0.1:9199';
const BUCKET = `${PROJECT_ID}.appspot.com`;

const FS_BASE = `http://${FIRESTORE_HOST}/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
const STORAGE_BASE = `http://${STORAGE_HOST}/v0/b/${BUCKET}/o`;

function b64url(obj) {
  return Buffer.from(JSON.stringify(obj)).toString('base64url');
}

function makeFakeJwt(uid, extraClaims = {}) {
  const header = { alg: 'none', typ: 'JWT' };
  const payload = {
    iss: `https://securetoken.google.com/${PROJECT_ID}`,
    aud: PROJECT_ID,
    auth_time: 1700000000,
    user_id: uid,
    sub: uid,
    iat: 1700000000,
    exp: 2200000000,
    email: `${uid}@example.com`,
    email_verified: true,
    firebase: { sign_in_provider: 'password', identities: {} },
    ...extraClaims,
  };
  return `${b64url(header)}.${b64url(payload)}.`;
}

function toFsValue(v) {
  if (v === null || v === undefined) return { nullValue: null };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') {
    return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  }
  if (typeof v === 'string') return { stringValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(toFsValue) } };
  if (typeof v === 'object') return { mapValue: { fields: toFsFields(v) } };
  return { stringValue: String(v) };
}

function toFsFields(obj) {
  const out = {};
  for (const [k, v] of Object.entries(obj)) {
    out[k] = toFsValue(v);
  }
  return out;
}

async function fsRequest(method, path, { token = null, data = null, query = '' } = {}) {
  const headers = { 'Content-Type': 'application/json' };
  if (token === 'ADMIN_BYPASS') {
    headers.Authorization = 'Bearer owner';
  } else if (token) {
    headers.Authorization = `Bearer ${token}`;
  }
  const url = `${FS_BASE}/${path}${query}`;
  const res = await fetch(url, {
    method,
    headers,
    body: data ? JSON.stringify({ fields: toFsFields(data) }) : undefined,
  });
  return res;
}

async function seedDoc(path, data) {
  const res = await fsRequest('PATCH', path, { token: 'ADMIN_BYPASS', data });
  assert.equal(res.ok, true, `Seed failed for ${path}: ${res.status} ${await res.text()}`);
}

async function storageUpload(objectPath, { token = null, contentType = 'image/png', body = 'png-bytes' } = {}) {
  const encoded = encodeURIComponent(objectPath);
  const startHeaders = {
    'X-Goog-Upload-Protocol': 'resumable',
    'X-Goog-Upload-Command': 'start',
    'X-Goog-Upload-Header-Content-Type': contentType,
    'Content-Type': 'application/json',
  };
  if (token) startHeaders.Authorization = `Bearer ${token}`;

  const startRes = await fetch(`${STORAGE_BASE}?name=${encoded}`, {
    method: 'POST',
    headers: startHeaders,
    body: JSON.stringify({ contentType }),
  });
  if (!startRes.ok) return startRes;

  const uploadUrl = startRes.headers.get('x-goog-upload-url');
  if (!uploadUrl) return startRes;

  return fetch(uploadUrl, {
    method: 'PUT',
    headers: {
      'X-Goog-Upload-Command': 'upload, finalize',
      'X-Goog-Upload-Offset': '0',
      'Content-Type': contentType,
    },
    body,
  });
}

async function storageGet(objectPath, { token = null } = {}) {
  const encoded = encodeURIComponent(objectPath);
  const headers = {};
  if (token) headers.Authorization = `Bearer ${token}`;
  return fetch(`${STORAGE_BASE}/${encoded}?alt=media`, { method: 'GET', headers });
}

async function storageDelete(objectPath, { token = null } = {}) {
  const encoded = encodeURIComponent(objectPath);
  const headers = {};
  if (token) headers.Authorization = `Bearer ${token}`;
  return fetch(`${STORAGE_BASE}/${encoded}`, { method: 'DELETE', headers });
}

let passed = 0;
async function test(name, fn) {
  await fn();
  passed++;
  console.log(`  PASS: ${name}`);
}

function expectDenied(res, label) {
  assert.ok(
    res.status === 403 || res.status === 401,
    `Expected DENIED (401/403) for ${label}, got ${res.status}`
  );
}

function expectAllowed(res, label) {
  assert.ok(
    res.status >= 200 && res.status < 300,
    `Expected ALLOWED (2xx) for ${label}, got ${res.status}`
  );
}

async function main() {
  console.log(`Running Step 1 Security Emulator Tests against project=${PROJECT_ID}`);

  // Reset Firestore emulator data
  await fetch(`http://${FIRESTORE_HOST}/emulator/v1/projects/${PROJECT_ID}/databases/(default)/documents`, {
    method: 'DELETE',
  });

  const tokClient = makeFakeJwt('client1');
  const tokClientNoStatus = makeFakeJwt('client_nostatus');
  const tokOtherClient = makeFakeJwt('client2');
  const tokTrainer = makeFakeJwt('trainer1');
  const tokTrainer2 = makeFakeJwt('trainer2');
  const tokSuspended = makeFakeJwt('suspended1');
  const tokFakeAdminDocOnly = makeFakeJwt('fake_admin'); // users.role='ADMIN', NO claim
  const tokRealAdmin = makeFakeJwt('real_admin', { role: 'ADMIN', admin: true });

  // Seed realistic fixtures using emulator admin bypass
  await seedDoc('users/client1', { uid: 'client1', role: 'CLIENT', status: 'ACTIVE', isEmailVerified: true });
  await seedDoc('users/client_nostatus', { uid: 'client_nostatus', role: 'CLIENT', isEmailVerified: true });
  await seedDoc('users/client2', { uid: 'client2', role: 'CLIENT', status: 'ACTIVE', isEmailVerified: true });
  await seedDoc('users/trainer1', { uid: 'trainer1', role: 'TRAINER', status: 'ACTIVE', email: 'secret@trainer.com', phoneNumber: '+919999999999' });
  await seedDoc('users/trainer2', { uid: 'trainer2', role: 'TRAINER', status: 'ACTIVE' });
  await seedDoc('users/suspended1', { uid: 'suspended1', role: 'CLIENT', status: 'SUSPENDED' });
  await seedDoc('users/fake_admin', { uid: 'fake_admin', role: 'ADMIN', status: 'ACTIVE' });
  await seedDoc('users/real_admin', { uid: 'real_admin', role: 'ADMIN', status: 'ACTIVE' });

  await seedDoc('trainer_profiles/trainer1', {
    uid: 'trainer1',
    displayName: 'Coach One',
    verificationStatus: 'APPROVED',
    isActive: true,
    category: 'TRAINER',
    rating: 4.8,
    ratingAvg: 4.8,
    reviewCount: 12,
    totalReviews: 12,
    postAcceptCancellationCount: 1,
    approvedBy: 'real_admin',
    bio: 'Initial bio',
  });
  await seedDoc('trainer_private/trainer1', {
    uid: 'trainer1',
    phoneNumber: '+919999999999',
    adminReviewNotes: 'Verified ID proof manually.',
  });
  await seedDoc('bookings/bk_pending', {
    id: 'bk_pending',
    clientId: 'client1',
    trainerId: 'trainer1',
    status: 'PENDING',
    packagePrice: 500,
    paymentStatus: 'PENDING',
  });
  await seedDoc('bookings/bk_accepted', {
    id: 'bk_accepted',
    clientId: 'client1',
    trainerId: 'trainer1',
    status: 'CONFIRMED',
    packagePrice: 500,
    paymentStatus: 'COMPLETED',
  });
  await seedDoc('email_otps/client1', { uid: 'client1', otpHash: 'deadbeef', attempts: 0 });
  await seedDoc('admins/real_admin', { uid: 'real_admin', email: 'admin@trainz.app' });
  await seedDoc('reviews/rev1', { id: 'rev1', clientId: 'client1', trainerId: 'trainer1', isPublic: true, rating: 5 });

  // ── 1. Admin & Role Immutability ──────────────────────────────────────────
  await test('1a. User cannot create users/{uid} with role ADMIN', async () => {
    const r = await fsRequest('PATCH', 'users/attacker1', {
      token: makeFakeJwt('attacker1'),
      data: { uid: 'attacker1', role: 'ADMIN' },
    });
    expectDenied(r, 'create ADMIN');
  });

  await test('1b. User can create without role, set CLIENT once, then cannot change or escalate to ADMIN', async () => {
    const tok = makeFakeJwt('newuser1');
    expectAllowed(
      await fsRequest('PATCH', 'users/newuser1', { token: tok, data: { uid: 'newuser1', displayName: 'New' } }),
      'create without role'
    );
    expectDenied(
      await fsRequest('PATCH', 'users/newuser1?updateMask.fieldPaths=role', {
        token: tok,
        data: { role: 'ADMIN' },
      }),
      'escalate omitted role to ADMIN'
    );
    expectAllowed(
      await fsRequest('PATCH', 'users/newuser1?updateMask.fieldPaths=role', {
        token: tok,
        data: { role: 'CLIENT' },
      }),
      'set role once to CLIENT'
    );
    expectDenied(
      await fsRequest('PATCH', 'users/newuser1?updateMask.fieldPaths=role', {
        token: tok,
        data: { role: 'TRAINER' },
      }),
      'change role after first set'
    );
  });

  await test('1c. Firestore role==ADMIN WITHOUT custom claim is denied admin access', async () => {
    expectDenied(await fsRequest('GET', 'admins/real_admin', { token: tokFakeAdminDocOnly }), 'read admins without claim');
    expectDenied(await fsRequest('GET', 'trainers/trainer1', { token: tokFakeAdminDocOnly }), 'read legacy trainers without claim');
    expectDenied(await fsRequest('GET', 'trainer_private/trainer1', { token: tokFakeAdminDocOnly }), 'read trainer_private without claim');
  });

  await test('1d. Custom claim ADMIN succeeds on admin collections', async () => {
    expectAllowed(await fsRequest('GET', 'admins/real_admin', { token: tokRealAdmin }), 'admin claim read admins');
    expectAllowed(await fsRequest('GET', 'trainer_private/trainer1', { token: tokRealAdmin }), 'admin claim read trainer_private');
  });

  // ── 2. Bookings Lockdown ──────────────────────────────────────────────────
  await test('2a. Client cannot directly create or edit bookings', async () => {
    expectDenied(
      await fsRequest('PATCH', 'bookings/bk_direct', {
        token: tokClient,
        data: { clientId: 'client1', trainerId: 'trainer1', status: 'CONFIRMED', paymentStatus: 'COMPLETED', packagePrice: 1 },
      }),
      'client direct create booking'
    );
    expectDenied(
      await fsRequest('PATCH', 'bookings/bk_pending?updateMask.fieldPaths=paymentStatus&updateMask.fieldPaths=status', {
        token: tokClient,
        data: { paymentStatus: 'COMPLETED', status: 'CONFIRMED' },
      }),
      'client direct mark paid'
    );
  });

  await test('2b. Trainer cannot directly edit booking status/price', async () => {
    expectDenied(
      await fsRequest('PATCH', 'bookings/bk_pending?updateMask.fieldPaths=packagePrice', {
        token: tokTrainer,
        data: { packagePrice: 99999 },
      }),
      'trainer direct edit booking price'
    );
  });

  await test('2c. Participants can read their own booking; unrelated user cannot', async () => {
    expectAllowed(await fsRequest('GET', 'bookings/bk_accepted', { token: tokClient }), 'client read own booking');
    expectAllowed(await fsRequest('GET', 'bookings/bk_accepted', { token: tokTrainer }), 'trainer read own booking');
    expectDenied(await fsRequest('GET', 'bookings/bk_accepted', { token: tokOtherClient }), 'other client read booking');
  });

  // ── 3. Privacy ────────────────────────────────────────────────────────────
  await test('3a. Client cannot read trainer record in users collection', async () => {
    expectDenied(await fsRequest('GET', 'users/trainer1', { token: tokClient }), 'client read trainer users doc');
  });

  await test('3b. Client CAN read approved active trainer_profiles, CANNOT read trainer_private', async () => {
    expectAllowed(await fsRequest('GET', 'trainer_profiles/trainer1', { token: tokClient }), 'client read public trainer_profiles');
    expectDenied(await fsRequest('GET', 'trainer_private/trainer1', { token: tokClient }), 'client read trainer_private');
    expectAllowed(await fsRequest('GET', 'trainer_private/trainer1', { token: tokTrainer }), 'owner read trainer_private');
    expectDenied(
      await fsRequest('PATCH', 'trainer_private/trainer1?updateMask.fieldPaths=adminReviewNotes', {
        token: tokTrainer,
        data: { adminReviewNotes: 'tampered' },
      }),
      'trainer write trainer_private'
    );
  });

  // ── 4. Support Attachments Storage Rules ──────────────────────────────────
  await test('4a. Owner can upload/read own support attachment; other user cannot read/overwrite/delete', async () => {
    const path = 'support_attachments/client1/t1/proof.png';
    expectAllowed(await storageUpload(path, { token: tokClient }), 'owner upload');
    expectAllowed(await storageGet(path, { token: tokClient }), 'owner read');
    expectDenied(await storageGet(path, { token: tokOtherClient }), 'other user read');
    expectDenied(await storageUpload(path, { token: tokOtherClient, body: 'overwrite' }), 'other user overwrite');
    expectDenied(await storageDelete(path, { token: tokOtherClient }), 'other user delete');
    expectAllowed(await storageGet(path, { token: tokRealAdmin }), 'admin read');
    expectAllowed(await storageDelete(path, { token: tokClient }), 'owner delete');
  });

  await test('4b. Legacy two-segment support_attachments/{ticketId}/{file} path is blocked', async () => {
    expectDenied(await storageUpload('support_attachments/t1/proof.png', { token: tokClient }), 'legacy path upload');
  });

  // ── 5. Email OTP Lockdown ─────────────────────────────────────────────────
  await test('5a. Client cannot read or write email_otps', async () => {
    expectDenied(await fsRequest('GET', 'email_otps/client1', { token: tokClient }), 'read own email_otps');
    expectDenied(
      await fsRequest('PATCH', 'email_otps/client1', { token: tokClient, data: { uid: 'client1', otpHash: 'fake' } }),
      'write own email_otps'
    );
  });

  await test('5b. Client cannot self-mark isEmailVerified=true on users', async () => {
    await seedDoc('users/client_unverified', {
      uid: 'client_unverified',
      role: 'CLIENT',
      status: 'ACTIVE',
      isEmailVerified: false,
    });
    expectDenied(
      await fsRequest('PATCH', 'users/client_unverified?updateMask.fieldPaths=isEmailVerified', {
        token: makeFakeJwt('client_unverified'),
        data: { isEmailVerified: true },
      }),
      'update isEmailVerified'
    );
    expectDenied(
      await fsRequest('PATCH', 'users/verify_cheat', {
        token: makeFakeJwt('verify_cheat'),
        data: { uid: 'verify_cheat', role: 'CLIENT', isEmailVerified: true },
      }),
      'create with isEmailVerified=true'
    );
  });

  // ── 6. Suspended Users (missing status == ACTIVE) ─────────────────────────
  await test('6a. Suspended user is blocked from reads/writes (except reading own users doc)', async () => {
    expectAllowed(await fsRequest('GET', 'users/suspended1', { token: tokSuspended }), 'suspended read own users doc');
    expectDenied(await fsRequest('GET', 'trainer_profiles/trainer1', { token: tokSuspended }), 'suspended read trainer_profiles');
    expectDenied(
      await fsRequest('PATCH', 'support_tickets/tk_susp', {
        token: tokSuspended,
        data: { clientId: 'suspended1', subject: 'hi' },
      }),
      'suspended create support ticket'
    );
    expectDenied(
      await fsRequest('PATCH', 'users/suspended1?updateMask.fieldPaths=displayName', {
        token: tokSuspended,
        data: { displayName: 'New Name' },
      }),
      'suspended update profile'
    );
  });

  await test('6b. User with missing status field is treated as ACTIVE', async () => {
    expectAllowed(await fsRequest('GET', 'trainer_profiles/trainer1', { token: tokClientNoStatus }), 'missing status read trainer_profiles');
    expectAllowed(
      await fsRequest('PATCH', 'support_tickets/tk_ok', {
        token: tokClientNoStatus,
        data: { clientId: 'client_nostatus', subject: 'Question' },
      }),
      'missing status create ticket'
    );
  });

  // ── 7. Trainer Profile Protected Fields ───────────────────────────────────
  await test('7a. Trainer cannot create profile with active=true, category, or non-zero rating', async () => {
    const tokNewT = makeFakeJwt('new_trainer');
    await seedDoc('users/new_trainer', { uid: 'new_trainer', role: 'TRAINER', status: 'ACTIVE' });
    expectDenied(
      await fsRequest('PATCH', 'trainer_profiles/new_trainer', {
        token: tokNewT,
        data: { uid: 'new_trainer', verificationStatus: 'APPROVED', isActive: false },
      }),
      'self-approve on create'
    );
    expectDenied(
      await fsRequest('PATCH', 'trainer_profiles/new_trainer', {
        token: tokNewT,
        data: { uid: 'new_trainer', category: 'ADVANCED_TRAINER', isActive: false },
      }),
      'set category on create'
    );
    expectDenied(
      await fsRequest('PATCH', 'trainer_profiles/new_trainer', {
        token: tokNewT,
        data: { uid: 'new_trainer', ratingAvg: 5, isActive: false },
      }),
      'set ratingAvg on create'
    );
    expectAllowed(
      await fsRequest('PATCH', 'trainer_profiles/new_trainer', {
        token: tokNewT,
        data: { uid: 'new_trainer', displayName: 'New Coach', verificationStatus: 'PENDING', isActive: false, ratingAvg: 0, totalReviews: 0 },
      }),
      'valid pending create'
    );
  });

  await test('7b. Trainer cannot modify OR remove protected fields on update, CAN update bio', async () => {
    expectDenied(
      await fsRequest('PATCH', 'trainer_profiles/trainer1?updateMask.fieldPaths=ratingAvg', {
        token: tokTrainer,
        data: { ratingAvg: 5.0 },
      }),
      'change ratingAvg'
    );
    expectDenied(
      await fsRequest('PATCH', 'trainer_profiles/trainer1?updateMask.fieldPaths=category', {
        token: tokTrainer,
        data: { category: 'ADVANCED_TRAINER' },
      }),
      'change category'
    );
    expectDenied(
      await fsRequest('PATCH', 'trainer_profiles/trainer1?updateMask.fieldPaths=postAcceptCancellationCount', {
        token: tokTrainer,
        data: { postAcceptCancellationCount: 0 },
      }),
      'reset cancellation count'
    );
    expectDenied(
      await fsRequest('PATCH', 'trainer_profiles/trainer1?updateMask.fieldPaths=approvedBy', {
        token: tokTrainer,
        data: {},
      }),
      'remove approvedBy'
    );
    expectAllowed(
      await fsRequest('PATCH', 'trainer_profiles/trainer1?updateMask.fieldPaths=bio', {
        token: tokTrainer,
        data: { bio: 'Updated coaching bio' },
      }),
      'update bio'
    );
  });

  // ── 8. Chat Requires Accepted Booking ──────────────────────────────────────
  await test('8a. Chat creation fails without booking or with PENDING booking', async () => {
    expectDenied(
      await fsRequest('PATCH', 'conversations/c_empty', {
        token: tokClient,
        data: { clientId: 'client1', trainerId: 'trainer1', bookingId: '' },
      }),
      'empty bookingId'
    );
    expectDenied(
      await fsRequest('PATCH', 'conversations/c_fake', {
        token: tokClient,
        data: { clientId: 'client1', trainerId: 'trainer1', bookingId: 'does_not_exist' },
      }),
      'nonexistent bookingId'
    );
    expectDenied(
      await fsRequest('PATCH', 'conversations/c_pending', {
        token: tokClient,
        data: { clientId: 'client1', trainerId: 'trainer1', bookingId: 'bk_pending' },
      }),
      'PENDING bookingId'
    );
  });

  await test('8b. Chat creation SUCCEEDS with CONFIRMED booking shared by exact participants', async () => {
    expectAllowed(
      await fsRequest('PATCH', 'conversations/c_ok', {
        token: tokClient,
        data: { clientId: 'client1', trainerId: 'trainer1', bookingId: 'bk_accepted' },
      }),
      'CONFIRMED booking chat create'
    );
  });

  // ── 9. Trainer Availability & Merged review_reports ───────────────────────
  await test('9a. Client cannot create trainer_availability; Trainer can create own only', async () => {
    expectDenied(
      await fsRequest('PATCH', 'trainer_availability/av_client', {
        token: tokClient,
        data: { trainerId: 'client1', day: 'MON' },
      }),
      'client create availability'
    );
    expectDenied(
      await fsRequest('PATCH', 'trainer_availability/av_other', {
        token: tokTrainer,
        data: { trainerId: 'trainer2', day: 'MON' },
      }),
      'trainer create availability for other trainer'
    );
    expectAllowed(
      await fsRequest('PATCH', 'trainer_availability/av_ok', {
        token: tokTrainer,
        data: { trainerId: 'trainer1', day: 'MON' },
      }),
      'trainer create own availability'
    );
  });

  await test('9b. Merged review_reports prevents reporter spoofing and cross-user reads', async () => {
    expectDenied(
      await fsRequest('PATCH', 'review_reports/rr_spoof', {
        token: tokClient,
        data: { reporterId: 'client2', reviewId: 'rev1', reason: 'spam' },
      }),
      'spoof reporterId'
    );
    expectAllowed(
      await fsRequest('PATCH', 'review_reports/rr_ok', {
        token: tokClient,
        data: { reporterId: 'client1', reviewId: 'rev1', reason: 'spam' },
      }),
      'valid report create'
    );
    expectAllowed(await fsRequest('GET', 'review_reports/rr_ok', { token: tokClient }), 'reporter read own report');
    expectDenied(await fsRequest('GET', 'review_reports/rr_ok', { token: tokOtherClient }), 'other user read report');
  });

  // ── 10. Spark-free Fixed-Plan First-Coach-Wins Broadcasts ─────────────────
  await test('10a. fixed_broadcasts rejects PII on create and validates client/status invariants', async () => {
    expectDenied(
      await fsRequest('PATCH', 'fixed_broadcasts/fb_pii', {
        token: tokClient,
        data: {
          clientId: 'client1',
          trainerId: '',
          status: 'PENDING',
          paymentStatus: 'PENDING',
          flowType: 'FIXED_PLAN_BROADCAST',
          clientGender: 'MALE',
          packageId: 'pkg_7d',
          packagePrice: 2999,
          sessionsCount: 7,
          validityDays: 10,
          clientPhone: '+919876543210',
        },
      }),
      'clientPhone PII disallowed in fixed_broadcasts'
    );
    expectAllowed(
      await fsRequest('PATCH', 'fixed_broadcasts/fb_ok', {
        token: tokClient,
        data: {
          clientId: 'client1',
          trainerId: '',
          status: 'PENDING',
          paymentStatus: 'PENDING',
          flowType: 'FIXED_PLAN_BROADCAST',
          clientGender: 'MALE',
          packageId: 'pkg_7d',
          packagePrice: 2999,
          sessionsCount: 7,
          validityDays: 10,
          area: 'Baner',
          city: 'Pune',
        },
      }),
      'privacy-safe client create fixed_broadcast'
    );
  });

  await test('10b. fixed_broadcasts allows first approved coach claim and blocks second coach or unapproved coach', async () => {
    await seedDoc('trainer_profiles/trainer1', {
      uid: 'trainer1',
      displayName: 'Coach One',
      verificationStatus: 'APPROVED',
      isActive: true,
      gender: 'MALE',
    });
    await seedDoc('trainer_profiles/trainer2', {
      uid: 'trainer2',
      displayName: 'Coach Two',
      verificationStatus: 'PENDING',
      isActive: true,
      gender: 'MALE',
    });

    // Unapproved trainer2 cannot read or claim
    expectDenied(
      await fsRequest('GET', 'fixed_broadcasts/fb_ok', { token: tokTrainer2 }),
      'pending trainer cannot read open broadcast'
    );
    // Approved trainer1 claims atomically
    expectAllowed(
      await fsRequest(
        'PATCH',
        'fixed_broadcasts/fb_ok?updateMask.fieldPaths=status&updateMask.fieldPaths=trainerId&updateMask.fieldPaths=trainerName&updateMask.fieldPaths=paymentStatus',
        {
          token: tokTrainer,
          data: {
            status: 'RESERVED',
            trainerId: 'trainer1',
            trainerName: 'Coach One',
            paymentStatus: 'PENDING',
          },
        }
      ),
      'approved coach1 claim'
    );

    // Promote trainer2 to approved, verify trainer2 CANNOT overwrite claimed booking
    await seedDoc('trainer_profiles/trainer2', {
      uid: 'trainer2',
      displayName: 'Coach Two',
      verificationStatus: 'APPROVED',
      isActive: true,
      gender: 'MALE',
    });
    expectDenied(
      await fsRequest(
        'PATCH',
        'fixed_broadcasts/fb_ok?updateMask.fieldPaths=status&updateMask.fieldPaths=trainerId&updateMask.fieldPaths=trainerName&updateMask.fieldPaths=paymentStatus',
        {
          token: tokTrainer2,
          data: {
            status: 'RESERVED',
            trainerId: 'trainer2',
            trainerName: 'Coach Two',
            paymentStatus: 'PENDING',
          },
        }
      ),
      'second coach overwrite blocked after first wins'
    );
  });

  await test('10c. Coach selfie upload & Admin Web profile visibility sync rules hold', async () => {
    const selfiePath = 'profile_pictures/trainer1/selfie.jpg';
    expectAllowed(
      await storageUpload(selfiePath, { token: tokTrainer, contentType: 'image/jpeg' }),
      'trainer upload own selfie'
    );
    expectDenied(
      await storageUpload(selfiePath, { token: tokTrainer2, contentType: 'image/jpeg' }),
      'other trainer overwrite selfie blocked'
    );
    expectAllowed(await storageGet(selfiePath, { token: tokClient }), 'client read coach selfie');
    expectAllowed(await storageGet(selfiePath, { token: tokRealAdmin }), 'admin read coach selfie');

    await seedDoc('trainer_profiles/trainer_pending', {
      uid: 'trainer_pending',
      fullName: 'Coach New',
      phoneNumber: '+919876500001',
      bio: 'Functional & strength home workout specialist.',
      serviceAreas: ['Kalyani Nagar, Pune'],
      hourlyRate: 700,
      verificationStatus: 'PENDING',
      isActive: false,
      gender: 'MALE',
    });
    expectDenied(
      await fsRequest('GET', 'trainer_profiles/trainer_pending', { token: tokClient }),
      'client cannot see pending trainer'
    );
    expectAllowed(
      await fsRequest('GET', 'trainer_profiles/trainer_pending', { token: tokRealAdmin }),
      'admin web reads pending trainer details'
    );
  });

  await test('10d. Full First Coach Wins E2E lifecycle: client broadcast -> pass -> first claim -> client & trainer & admin read -> cancel', async () => {
    const tokTrainer3 = makeFakeJwt('trainer3');
    await seedDoc('users/trainer3', { uid: 'trainer3', role: 'TRAINER', status: 'ACTIVE' });
    await seedDoc('trainer_profiles/trainer3', {
      uid: 'trainer3',
      displayName: 'Pending Coach Three',
      verificationStatus: 'PENDING',
      isActive: false,
      gender: 'MALE',
    });

    // 1. Client creates privacy-safe Fixed Plan Broadcast
    expectAllowed(
      await fsRequest('PATCH', 'fixed_broadcasts/fb_e2e', {
        token: tokClient,
        data: {
          clientId: 'client1',
          trainerId: '',
          status: 'PENDING',
          paymentStatus: 'PENDING',
          flowType: 'FIXED_PLAN_BROADCAST',
          clientGender: 'MALE',
          packageId: 'plan_1_month',
          packageName: '1 Month',
          packagePrice: 10799,
          sessionsCount: 26,
          validityDays: 30,
          area: 'Kalyani Nagar',
          city: 'Pune',
          cityId: 'city_pune',
          declinedTrainerIds: [],
        },
      }),
      'client creates fixed_broadcast fb_e2e'
    );

    // 2. Unapproved trainer3 cannot read; Approved trainer1 & trainer2 can read
    expectDenied(await fsRequest('GET', 'fixed_broadcasts/fb_e2e', { token: tokTrainer3 }), 'pending coach3 denied');
    expectAllowed(await fsRequest('GET', 'fixed_broadcasts/fb_e2e', { token: tokTrainer }), 'approved coach1 reads');
    expectAllowed(await fsRequest('GET', 'fixed_broadcasts/fb_e2e', { token: tokTrainer2 }), 'approved coach2 reads');

    // 3. Coach2 passes without claiming
    expectAllowed(
      await fsRequest('PATCH', 'fixed_broadcasts/fb_e2e?updateMask.fieldPaths=declinedTrainerIds', {
        token: tokTrainer2,
        data: { declinedTrainerIds: ['trainer2'] },
      }),
      'coach2 passes open broadcast'
    );

    // 4. Coach1 claims atomically -> First Coach Wins
    expectAllowed(
      await fsRequest(
        'PATCH',
        'fixed_broadcasts/fb_e2e?updateMask.fieldPaths=status&updateMask.fieldPaths=trainerId&updateMask.fieldPaths=trainerName&updateMask.fieldPaths=paymentStatus',
        {
          token: tokTrainer,
          data: {
            status: 'RESERVED',
            trainerId: 'trainer1',
            trainerName: 'Coach One',
            paymentStatus: 'PENDING',
          },
        }
      ),
      'coach1 wins claim'
    );

    // 5. After Coach1 wins, Coach2 cannot read or overwrite; Client, Coach1, and Admin CAN read
    expectDenied(await fsRequest('GET', 'fixed_broadcasts/fb_e2e', { token: tokTrainer2 }), 'coach2 cannot read claimed broadcast');
    expectAllowed(await fsRequest('GET', 'fixed_broadcasts/fb_e2e', { token: tokTrainer }), 'winning coach1 reads claimed broadcast');
    expectAllowed(await fsRequest('GET', 'fixed_broadcasts/fb_e2e', { token: tokClient }), 'client reads assigned coach');
    expectAllowed(await fsRequest('GET', 'fixed_broadcasts/fb_e2e', { token: tokRealAdmin }), 'admin web reads broadcast');

    // 6. Client cancels unpaid reservation cleanly
    expectAllowed(
      await fsRequest('PATCH', 'fixed_broadcasts/fb_e2e?updateMask.fieldPaths=status&updateMask.fieldPaths=cancellationReason', {
        token: tokClient,
        data: {
          status: 'CANCELLED',
          cancellationReason: 'TEST_CLEANUP',
        },
      }),
      'client cancels unpaid broadcast'
    );
  });

  await test('10e. fixed_broadcasts Pay-After-Session confirms RESERVED -> CONFIRMED, blocks fake PAID, unlocks chat & completion', async () => {
    await fsRequest('PATCH', 'fixed_broadcasts/fb_paylater', {
      token: 'ADMIN_BYPASS',
      data: {
        id: 'fb_paylater',
        clientId: 'client1',
        trainerId: 'trainer1',
        status: 'RESERVED',
        paymentStatus: 'PENDING',
        flowType: 'FIXED_PLAN_BROADCAST',
        clientGender: 'MALE',
        packageId: 'plan_1_month',
        packagePrice: 10799,
        sessionsCount: 26,
        validityDays: 30,
        area: 'Baner',
        city: 'Pune',
      },
    });

    // Forging PAID or COMPLETED directly from client must fail
    expectDenied(
      await fsRequest('PATCH', 'fixed_broadcasts/fb_paylater?updateMask.fieldPaths=status&updateMask.fieldPaths=paymentStatus', {
        token: tokClient,
        data: { status: 'CONFIRMED', paymentStatus: 'PAID' },
      }),
      'client cannot forge PAID paymentStatus'
    );

    // Valid Pay-After-Session confirmation unlocks exact address & completes booking
    expectAllowed(
      await fsRequest(
        'PATCH',
        'fixed_broadcasts/fb_paylater?updateMask.fieldPaths=status&updateMask.fieldPaths=paymentStatus&updateMask.fieldPaths=paymentMethod&updateMask.fieldPaths=exactAddress&updateMask.fieldPaths=clientName&updateMask.fieldPaths=clientPhone',
        {
          token: tokClient,
          data: {
            status: 'CONFIRMED',
            paymentStatus: 'PAY_AFTER_SESSION',
            paymentMethod: 'PAY_AFTER_SESSION',
            exactAddress: 'Flat 302, Baner Road, Pune',
            clientName: 'Aarav Patel',
            clientPhone: '+919800000001',
          },
        }
      ),
      'client confirms broadcast with PAY_AFTER_SESSION'
    );

    // Chat room creation succeeds for confirmed broadcast
    expectAllowed(
      await fsRequest('PATCH', 'conversations/conv_fb_ok', {
        token: tokClient,
        data: {
          bookingId: 'fb_paylater',
          clientId: 'client1',
          trainerId: 'trainer1',
        },
      }),
      'chat allowed after broadcast confirmed'
    );

    // Assigned coach can mark confirmed broadcast completed
    expectAllowed(
      await fsRequest('PATCH', 'fixed_broadcasts/fb_paylater?updateMask.fieldPaths=status&updateMask.fieldPaths=sessionsCompleted', {
        token: tokTrainer,
        data: { status: 'COMPLETED', sessionsCompleted: 1 },
      }),
      'assigned coach completes confirmed broadcast'
    );
  });

  await test('10f. direct_requests Choose Specific Coach lifecycle: create -> target coach accept -> client Pay-After-Session -> chat -> complete', async () => {
    // Client cannot create direct request targeting a pending trainer
    expectDenied(
      await fsRequest('PATCH', 'direct_requests/dr_pending', {
        token: tokClient,
        data: {
          id: 'dr_pending',
          clientId: 'client1',
          trainerId: 'trainer_pending',
          status: 'PENDING',
          paymentStatus: 'PENDING',
          flowType: 'DIRECT_SPECIFIC_COACH',
          packageId: 'plan_1_week',
          packagePrice: 2799,
          sessionsCount: 6,
          validityDays: 7,
        },
      }),
      'client cannot direct-book pending trainer'
    );

    // Client cannot embed exactAddress pre-confirmation
    expectDenied(
      await fsRequest('PATCH', 'direct_requests/dr_pii', {
        token: tokClient,
        data: {
          id: 'dr_pii',
          clientId: 'client1',
          trainerId: 'trainer1',
          status: 'PENDING',
          paymentStatus: 'PENDING',
          flowType: 'DIRECT_SPECIFIC_COACH',
          packageId: 'plan_1_week',
          packagePrice: 2799,
          sessionsCount: 6,
          validityDays: 7,
          exactAddress: 'Secret House 12',
        },
      }),
      'direct_requests forbids pre-confirm PII'
    );

    // Client creates privacy-safe direct request to Approved Coach1
    expectAllowed(
      await fsRequest('PATCH', 'direct_requests/dr_ok', {
        token: tokClient,
        data: {
          id: 'dr_ok',
          clientId: 'client1',
          trainerId: 'trainer1',
          status: 'PENDING',
          paymentStatus: 'PENDING',
          flowType: 'DIRECT_SPECIFIC_COACH',
          packageId: 'plan_1_week',
          packagePrice: 2799,
          sessionsCount: 6,
          validityDays: 7,
          area: 'Baner',
          city: 'Pune',
        },
      }),
      'client creates privacy-safe direct_requests doc'
    );

    // Other trainer2 cannot read or accept another coach direct request
    expectDenied(await fsRequest('GET', 'direct_requests/dr_ok', { token: tokTrainer2 }), 'non-target trainer read denied');
    expectDenied(
      await fsRequest('PATCH', 'direct_requests/dr_ok?updateMask.fieldPaths=status', {
        token: tokTrainer2,
        data: { status: 'RESERVED' },
      }),
      'non-target trainer accept denied'
    );

    // Target Coach1 accepts -> RESERVED
    expectAllowed(
      await fsRequest('PATCH', 'direct_requests/dr_ok?updateMask.fieldPaths=status', {
        token: tokTrainer,
        data: { status: 'RESERVED' },
      }),
      'target coach1 accepts direct request'
    );

    // Client confirms Pay-After-Session -> CONFIRMED
    expectAllowed(
      await fsRequest(
        'PATCH',
        'direct_requests/dr_ok?updateMask.fieldPaths=status&updateMask.fieldPaths=paymentStatus&updateMask.fieldPaths=exactAddress',
        {
          token: tokClient,
          data: {
            status: 'CONFIRMED',
            paymentStatus: 'PAY_AFTER_SESSION',
            exactAddress: 'Flat 101, Kalyani Nagar, Pune',
          },
        }
      ),
      'client confirms direct request with PAY_AFTER_SESSION'
    );

    // Admin reads direct request on Admin Web
    expectAllowed(await fsRequest('GET', 'direct_requests/dr_ok', { token: tokRealAdmin }), 'admin reads direct request');

    // Chat allowed for confirmed direct request
    expectAllowed(
      await fsRequest('PATCH', 'conversations/conv_dr_ok', {
        token: tokTrainer,
        data: {
          bookingId: 'dr_ok',
          clientId: 'client1',
          trainerId: 'trainer1',
        },
      }),
      'chat allowed for confirmed direct request'
    );

    // Coach1 completes session
    expectAllowed(
      await fsRequest('PATCH', 'direct_requests/dr_ok?updateMask.fieldPaths=status', {
        token: tokTrainer,
        data: { status: 'COMPLETED' },
      }),
      'coach1 completes direct request'
    );
  });

  await test('10g. PAY_AFTER_SESSION bookings allow exact address on create and direct PENDING -> CONFIRMED accept', async () => {
    // Fixed-plan broadcast with PAY_AFTER_SESSION & exact address
    expectAllowed(
      await fsRequest('PATCH', 'fixed_broadcasts/fb_pas_ok', {
        token: tokClient,
        data: {
          id: 'fb_pas_ok',
          clientId: 'client1',
          trainerId: '',
          clientGender: 'MALE',
          trainerGender: 'MALE',
          packageId: 'pkg_7d',
          packageName: '1 Week',
          packagePrice: 2799,
          sessionsCount: 6,
          validityDays: 7,
          startTime: '07:00 AM',
          endTime: '08:00 AM',
          status: 'PENDING',
          flowType: 'FIXED_PLAN_BROADCAST',
          paymentStatus: 'PAY_AFTER_SESSION',
          paymentMethod: 'PAY_AFTER_SESSION',
          clientName: 'Aarav Patel',
          clientPhone: '+919800000001',
          exactAddress: 'Flat 12, Koregaon Park, Pune',
          area: 'Koregaon Park',
          city: 'Pune',
          cityId: 'pune',
          declinedTrainerIds: [],
        },
      }),
      'client creates PAY_AFTER_SESSION fixed_broadcast with exact address'
    );

    // Coach1 directly confirms PAY_AFTER_SESSION broadcast (First Coach Wins)
    expectAllowed(
      await fsRequest(
        'PATCH',
        'fixed_broadcasts/fb_pas_ok?updateMask.fieldPaths=status&updateMask.fieldPaths=trainerId&updateMask.fieldPaths=trainerName&updateMask.fieldPaths=trainerGender&updateMask.fieldPaths=confirmedAt&updateMask.fieldPaths=updatedAt',
        {
          token: tokTrainer,
          data: {
            status: 'CONFIRMED',
            trainerId: 'trainer1',
            trainerName: 'Coach Vikram',
            trainerGender: 'MALE',
            confirmedAt: new Date().toISOString(),
            updatedAt: new Date().toISOString(),
          },
        }
      ),
      'coach1 directly confirms PAY_AFTER_SESSION fixed_broadcast'
    );

    // Direct Specific Coach request with PAY_AFTER_SESSION & exact address
    expectAllowed(
      await fsRequest('PATCH', 'direct_requests/dr_pas_ok', {
        token: tokClient,
        data: {
          id: 'dr_pas_ok',
          clientId: 'client1',
          trainerId: 'trainer1',
          clientGender: 'MALE',
          trainerGender: 'MALE',
          packageId: 'custom_1_session',
          packageName: 'Custom Session',
          packagePrice: 1299,
          sessionsCount: 1,
          validityDays: 7,
          startTime: '06:00 PM',
          endTime: '07:00 PM',
          status: 'PENDING',
          flowType: 'DIRECT_SPECIFIC_COACH',
          paymentStatus: 'PAY_AFTER_SESSION',
          paymentMethod: 'PAY_AFTER_SESSION',
          clientName: 'Aarav Patel',
          clientPhone: '+919800000001',
          exactAddress: 'Flat 12, Koregaon Park, Pune',
          area: 'Koregaon Park',
          city: 'Pune',
          cityId: 'pune',
        },
      }),
      'client creates PAY_AFTER_SESSION direct_request with exact address'
    );

    // Target coach1 directly confirms PAY_AFTER_SESSION direct_request
    expectAllowed(
      await fsRequest(
        'PATCH',
        'direct_requests/dr_pas_ok?updateMask.fieldPaths=status&updateMask.fieldPaths=confirmedAt&updateMask.fieldPaths=updatedAt',
        {
          token: tokTrainer,
          data: {
            status: 'CONFIRMED',
            confirmedAt: new Date().toISOString(),
            updatedAt: new Date().toISOString(),
          },
        }
      ),
      'coach1 directly confirms PAY_AFTER_SESSION direct_request'
    );
  });

  // ── 11. Self-Service Account Deletion (Play Store Spark Compliance) ───────
  await test('11a. Client self-deletion works, blocks privilege escalation, and revokes further access', async () => {
    const tokClientDel = makeFakeJwt('client_del');
    await seedDoc('users/client_del', {
      uid: 'client_del',
      role: 'CLIENT',
      status: 'ACTIVE',
      displayName: 'Delete Me',
      phoneNumber: '+919999888877',
    });
    await seedDoc('client_profiles/client_del', {
      uid: 'client_del',
      preferredWorkoutTime: '07:00 AM',
    });
    await seedDoc('users/client_del/settings/addresses', {
      defaultAddressId: 'addr1',
      items: { addr1: { area: 'Baner', city: 'Pune' } },
    });

    // Cannot escalate status to ADMIN or set ACTIVE/SUSPENDED via deletion path
    expectDenied(
      await fsRequest('PATCH', 'users/client_del?updateMask.fieldPaths=status', {
        token: tokClientDel,
        data: { status: 'SUSPENDED' },
      }),
      'client cannot set status=SUSPENDED'
    );

    // Must provide deletedAt when marking DELETED
    expectDenied(
      await fsRequest('PATCH', 'users/client_del?updateMask.fieldPaths=status', {
        token: tokClientDel,
        data: { status: 'DELETED' },
      }),
      'client cannot mark DELETED without deletedAt'
    );

    // Allowed deletion records + anonymize + clear profile/addresses
    expectAllowed(
      await fsRequest('PATCH', 'deletion_requests/client_del', {
        token: tokClientDel,
        data: { userId: 'client_del', status: 'PROCESSED', reason: 'Testing' },
      }),
      'client creates deletion_requests doc'
    );
    expectAllowed(await fsRequest('DELETE', 'client_profiles/client_del', { token: tokClientDel }), 'client deletes client_profiles doc');
    expectAllowed(await fsRequest('DELETE', 'users/client_del/settings/addresses', { token: tokClientDel }), 'client deletes saved addresses doc');
    expectAllowed(
      await fsRequest(
        'PATCH',
        'users/client_del?updateMask.fieldPaths=displayName&updateMask.fieldPaths=status&updateMask.fieldPaths=deletedAt',
        {
          token: tokClientDel,
          data: {
            displayName: 'Deleted User',
            status: 'DELETED',
            deletedAt: new Date().toISOString(),
          },
        }
      ),
      'client marks own user doc DELETED with deletedAt'
    );

    // Deleted user is now blocked from creating new bookings or updating profile
    expectDenied(
      await fsRequest('PATCH', 'fixed_broadcasts/fb_after_del', {
        token: tokClientDel,
        data: {
          clientId: 'client_del',
          trainerId: '',
          status: 'PENDING',
          paymentStatus: 'PENDING',
          flowType: 'FIXED_PLAN_BROADCAST',
          clientGender: 'MALE',
          packageId: 'pkg_7d',
          packagePrice: 2999,
          sessionsCount: 7,
          validityDays: 10,
        },
      }),
      'deleted client blocked from creating new broadcast'
    );
  });

  await test('11b. Trainer self-deletion deactivates profile, blocks self-reactivation, and locks further writes', async () => {
    const tokTrainerDel = makeFakeJwt('trainer_del');
    await seedDoc('users/trainer_del', {
      uid: 'trainer_del',
      role: 'TRAINER',
      status: 'ACTIVE',
      displayName: 'Coach Delete',
    });
    await seedDoc('trainer_profiles/trainer_del', {
      uid: 'trainer_del',
      displayName: 'Coach Delete',
      verificationStatus: 'APPROVED',
      isActive: true,
    });
    await seedDoc('users/trainer_inactive_del', {
      uid: 'trainer_inactive_del',
      role: 'TRAINER',
      status: 'ACTIVE',
    });
    await seedDoc('trainer_profiles/trainer_inactive_del', {
      uid: 'trainer_inactive_del',
      displayName: 'Inactive Coach',
      verificationStatus: 'PENDING',
      isActive: false,
    });

    // Cannot self-activate even with deletedAt
    expectDenied(
      await fsRequest(
        'PATCH',
        'trainer_profiles/trainer_inactive_del?updateMask.fieldPaths=isActive&updateMask.fieldPaths=deletedAt',
        {
          token: makeFakeJwt('trainer_inactive_del'),
          data: { isActive: true, deletedAt: new Date().toISOString() },
        }
      ),
      'trainer cannot set isActive=true'
    );

    // Allowed trainer deactivation + deletion request + user DELETED
    expectAllowed(
      await fsRequest('PATCH', 'account_deletion_requests/del_trainer_del_1', {
        token: tokTrainerDel,
        data: { userId: 'trainer_del', role: 'TRAINER', status: 'PENDING_REVIEW' },
      }),
      'trainer creates account_deletion_requests doc'
    );
    expectAllowed(
      await fsRequest(
        'PATCH',
        'trainer_profiles/trainer_del?updateMask.fieldPaths=isActive&updateMask.fieldPaths=deletedAt',
        {
          token: tokTrainerDel,
          data: { isActive: false, deletedAt: new Date().toISOString() },
        }
      ),
      'trainer deactivates public coach profile with deletedAt'
    );
    expectAllowed(
      await fsRequest(
        'PATCH',
        'users/trainer_del?updateMask.fieldPaths=status&updateMask.fieldPaths=deletedAt',
        {
          token: tokTrainerDel,
          data: { status: 'DELETED', deletedAt: new Date().toISOString() },
        }
      ),
      'trainer marks user status DELETED'
    );

    // Subsequent bio edits by deleted trainer are blocked
    expectDenied(
      await fsRequest('PATCH', 'trainer_profiles/trainer_del?updateMask.fieldPaths=bio', {
        token: tokTrainerDel,
        data: { bio: 'Should fail after deletion' },
      }),
      'deleted trainer blocked from subsequent writes'
    );
  });

  console.log(`\nALL ${passed} STEP 1 SECURITY EMULATOR TESTS PASSED!`);
}

main().catch((err) => {
  console.error('\nSECURITY TEST FAILED:', err);
  process.exit(1);
});
