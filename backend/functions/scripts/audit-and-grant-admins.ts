/**
 * Step 1.1: Audit all admin accounts and optionally grant ADMIN custom claims
 * to an explicit allowlist of UIDs.
 *
 * Defaults to DRY RUN — never modifies any account without `--apply --uids=...`.
 *
 * Usage:
 *   GOOGLE_APPLICATION_CREDENTIALS=/path/to/serviceAccount.json \
 *     npx ts-node scripts/audit-and-grant-admins.ts
 *
 *   GOOGLE_APPLICATION_CREDENTIALS=/path/to/serviceAccount.json \
 *     npx ts-node scripts/audit-and-grant-admins.ts --apply --uids=uid1,uid2
 */
import * as admin from 'firebase-admin';

async function main() {
  const args = process.argv.slice(2);
  const apply = args.includes('--apply');
  const uidsArg = args.find((a) => a.startsWith('--uids='))?.split('=')[1] ?? '';
  const approvedUids = uidsArg
    .split(',')
    .map((u) => u.trim())
    .filter(Boolean);

  admin.initializeApp();
  const db = admin.firestore();
  const auth = admin.auth();

  const userAdminDocs = await db.collection('users').where('role', '==', 'ADMIN').get();
  const adminsColDocs = await db.collection('admins').get();

  const claimsAdmins: Array<{ uid: string; email?: string; claims: Record<string, unknown> }> = [];
  let pageToken: string | undefined;
  do {
    const page = await auth.listUsers(1000, pageToken);
    for (const u of page.users) {
      const c = (u.customClaims || {}) as Record<string, unknown>;
      if (c.role === 'ADMIN' || c.admin === true) {
        claimsAdmins.push({ uid: u.uid, email: u.email, claims: c });
      }
    }
    pageToken = page.pageToken;
  } while (pageToken);

  console.log('=== users/{uid} with role == ADMIN ===');
  for (const doc of userAdminDocs.docs) {
    const d = doc.data();
    console.log(`  - uid=${doc.id} email=${d.email || '(none)'} status=${d.status || '(missing=ACTIVE)'}`);
  }

  console.log('\n=== admins/{uid} docs ===');
  for (const doc of adminsColDocs.docs) {
    const d = doc.data();
    console.log(`  - uid=${doc.id} email=${d.email || '(none)'}`);
  }

  console.log('\n=== Firebase Auth custom claim admins ===');
  for (const u of claimsAdmins) {
    console.log(`  - uid=${u.uid} email=${u.email || '(none)'} claims=${JSON.stringify(u.claims)}`);
  }

  // Flag mismatches so unexpected admin records stand out immediately
  const claimUidSet = new Set(claimsAdmins.map((u) => u.uid));
  const missingClaims = userAdminDocs.docs
    .map((d) => d.id)
    .filter((uid) => !claimUidSet.has(uid));
  if (missingClaims.length > 0) {
    console.log('\n[!] Firestore role==ADMIN WITHOUT custom claim yet:', missingClaims);
  }

  if (!apply) {
    console.log('\nDry run complete. Re-run with --apply --uids=<uid1,uid2> after verifying every UID above.');
    return;
  }

  if (approvedUids.length === 0) {
    console.error('Error: --apply requires an explicit --uids=uid1,uid2 allowlist.');
    process.exit(1);
  }

  for (const uid of approvedUids) {
    const user = await auth.getUser(uid);
    const existingClaims = (user.customClaims || {}) as Record<string, unknown>;
    await auth.setCustomUserClaims(uid, {
      ...existingClaims,
      role: 'ADMIN',
      admin: true,
    });
    await db.collection('users').doc(uid).set(
      {
        uid,
        email: user.email || '',
        role: 'ADMIN',
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
    console.log(`Granted ADMIN custom claim to ${user.email || uid} (uid=${uid}).`);
  }

  console.log('Done. Ask each admin to sign out and back in so their ID token refreshes.');
}

main().catch((err) => {
  console.error('Admin audit script failed:', err);
  process.exit(1);
});
