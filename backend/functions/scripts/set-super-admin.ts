/**
 * One-time local script to grant Super Admin Firebase custom claims.
 * NEVER expose this as an HTTP endpoint.
 *
 * Usage:
 *   GOOGLE_APPLICATION_CREDENTIALS=/path/to/serviceAccount.json \
 *     npx ts-node scripts/set-super-admin.ts --email=admin@trainz.app
 *   or with --uid=<firebaseUid>
 */
import * as admin from 'firebase-admin';

async function main() {
  const args = process.argv.slice(2);
  const emailArg = args.find((a) => a.startsWith('--email='))?.split('=')[1];
  const uidArg = args.find((a) => a.startsWith('--uid='))?.split('=')[1];

  if (!emailArg && !uidArg) {
    console.error('Usage: npx ts-node scripts/set-super-admin.ts --email=<email> | --uid=<uid>');
    process.exit(1);
  }

  admin.initializeApp();
  const user = uidArg
    ? await admin.auth().getUser(uidArg)
    : await admin.auth().getUserByEmail(emailArg!);

  await admin.auth().setCustomUserClaims(user.uid, {
    role: 'ADMIN',
    admin: true,
  });

  await admin
    .firestore()
    .collection('users')
    .doc(user.uid)
    .set(
      {
        uid: user.uid,
        email: user.email || '',
        role: 'ADMIN',
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

  console.log(`Super Admin claims granted to ${user.email || user.uid} (uid=${user.uid}).`);
  console.log('Ask the user to sign out and sign back in so their ID token refreshes.');
}

main().catch((err) => {
  console.error('Failed to set super admin:', err);
  process.exit(1);
});
