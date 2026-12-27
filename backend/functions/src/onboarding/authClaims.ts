import * as admin from 'firebase-admin';
import { HttpsError } from 'firebase-functions/v2/https';

export type AppRole = 'CLIENT' | 'TRAINER' | 'ADMIN';

/**
 * Step 1.1: Verifies the caller carries an ADMIN Firebase Auth custom claim.
 * Never trusts mutable Firestore `users/{uid}.role` for Admin privileges.
 * Before deploying live rules, run `scripts/audit-and-grant-admins.ts` to grant
 * custom claims to your verified admin accounts and confirm admin login works.
 */
export async function verifyAdminClaim(
  _db: admin.firestore.Firestore,
  auth?: { uid: string; token?: Record<string, unknown> }
): Promise<boolean> {
  if (!auth) return false;
  const token = auth.token || {};
  return token.role === 'ADMIN' || token.admin === true;
}

export async function requireAdmin(
  db: admin.firestore.Firestore,
  auth?: { uid: string; token?: Record<string, unknown> }
): Promise<string> {
  if (!auth) {
    throw new HttpsError('unauthenticated', 'Authentication required.');
  }
  const ok = await verifyAdminClaim(db, auth);
  if (!ok) {
    throw new HttpsError(
      'permission-denied',
      'Admin privileges (custom claim) are required for this action.'
    );
  }
  return auth.uid;
}

/**
 * Step 1.6: Blocks suspended users inside Cloud Functions.
 * A missing `users/{uid}` doc or missing `status` field is treated as ACTIVE.
 */
export async function assertNotSuspended(
  db: admin.firestore.Firestore,
  uid: string,
  authToken?: Record<string, unknown>
): Promise<void> {
  if (!uid) {
    throw new HttpsError('unauthenticated', 'Authentication required.');
  }
  if (authToken && (authToken.role === 'ADMIN' || authToken.admin === true)) {
    return;
  }
  const userSnap = await db.collection('users').doc(uid).get();
  if (!userSnap.exists) return;
  const status = String(userSnap.data()?.status ?? '').trim().toUpperCase();
  if (status === 'SUSPENDED') {
    throw new HttpsError(
      'permission-denied',
      'Your account is suspended. Please contact Train Z support.'
    );
  }
}

/** Sets Firebase Auth custom claim AND mirrors `role` into `users/{uid}`. */
export async function assignUserRoleClaim(
  db: admin.firestore.Firestore,
  uid: string,
  role: AppRole
): Promise<void> {
  const claims =
    role === 'ADMIN' ? { role: 'ADMIN', admin: true } : { role, admin: false };
  await admin.auth().setCustomUserClaims(uid, claims);
  await db.collection('users').doc(uid).set(
    {
      role,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    },
    { merge: true }
  );
}
