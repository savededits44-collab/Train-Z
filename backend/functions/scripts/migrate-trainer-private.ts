/**
 * Safe backfill script to copy legacy private fields from `trainer_profiles/{uid}`
 * into `trainer_private/{uid}` (dry-run by default).
 *
 * Usage:
 *   GOOGLE_APPLICATION_CREDENTIALS=/path/to/serviceAccount.json \
 *     npx ts-node scripts/migrate-trainer-private.ts           # dry run
 *     npx ts-node scripts/migrate-trainer-private.ts --apply   # commit writes
 */
import * as admin from 'firebase-admin';

async function main() {
  const apply = process.argv.includes('--apply');
  admin.initializeApp();
  const db = admin.firestore();

  const snap = await db.collection('trainer_profiles').get();
  console.log(`Found ${snap.size} trainer_profiles docs (apply=${apply}).`);

  let migrated = 0;
  for (const doc of snap.docs) {
    const d = doc.data() || {};
    const privatePayload: Record<string, unknown> = {
      uid: doc.id,
      phoneNumber: d.mobileNumber || d.phoneNumber || null,
      idProofPath: Array.isArray(d.verificationDocuments) ? d.verificationDocuments[0] || null : null,
      certificationPaths: Array.isArray(d.certificationDocuments) ? d.certificationDocuments : [],
      adminReviewNotes: d.adminReviewNotes || null,
      approvedBy: d.approvedBy || null,
      approvedAt: d.approvedAt || null,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };

    if (apply) {
      await db.collection('trainer_private').doc(doc.id).set(privatePayload, { merge: true });
    }
    migrated++;
  }

  console.log(`${apply ? 'Migrated' : 'Would migrate'} ${migrated} trainer_private documents.`);
}

main().catch((err) => {
  console.error('Migration failed:', err);
  process.exit(1);
});
