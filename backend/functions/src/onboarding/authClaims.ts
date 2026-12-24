import * as admin from 'firebase-admin';
import { HttpsError } from 'firebase-functions/v2/https';

export type AppRole = 'CLIENT' | 'TRAINER' | 'ADMIN';

/**
 * Verifies the caller has an ADMIN Firebase Auth custom claim.
 * Falls back to `users/{uid}.role === 'ADMIN'` temporarily so existing admins
 * aren't locked out before running `scripts/set-super-admin.ts`.
 */
export async function verifyAdminClaim(
  db: admin.firestore.Firestore,
  auth?: { uid: string; token?: Record<string, unknown> }
): Promise<boolean> {
  if (!auth) return false;
  const token = auth.token || {};
  if (token.role === 'ADMIN' || token.admin === true) {
    return true;
  }
  const userSnap = await db.collection('users').doc(auth.uid).get();
  if (!userSnap.exists) return false;
  return userSnap.data()?.role === 'ADMIN';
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

/** Sets Firebase Auth custom claim AND mirrors `role` into `users/{uid}`. */
export async function assignUserRoleClaim(
  db: admin.firestore.Firestore,
  uid: string,
  role: AppRole
): Promise<void> {
  const claims = role === 'ADMIN' ? { role: 'ADMIN', admin: true } : { role, admin: false };
  await admin.auth().setCustomUserClaims(uid, claims);
  await db.collection('users').doc(uid).set(
    {
      role,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    },
    { merge: true }
  );
}
