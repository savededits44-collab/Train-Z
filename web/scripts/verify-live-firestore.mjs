import { initializeApp } from 'firebase/app';
import { getFirestore, doc, setDoc, getDoc, deleteDoc, collection, query, where, getDocs } from 'firebase/firestore';
import fs from 'fs';

const envContent = fs.readFileSync('.env.local', 'utf8');
const env = {};
envContent.split('\n').forEach(line => {
  const match = line.match(/^([^=]+)=(.*)$/);
  if (match) {
    let val = match[2].trim();
    if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
      val = val.slice(1, -1);
    }
    env[match[1].trim()] = val;
  }
});

const firebaseConfig = {
  apiKey: env.NEXT_PUBLIC_FIREBASE_API_KEY,
  authDomain: env.NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN,
  projectId: env.NEXT_PUBLIC_FIREBASE_PROJECT_ID,
  storageBucket: env.NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET,
  messagingSenderId: env.NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID,
  appId: env.NEXT_PUBLIC_FIREBASE_APP_ID,
};

console.log('Connecting to Live Firebase Project:', firebaseConfig.projectId);
const app = initializeApp(firebaseConfig);
const db = getFirestore(app);

const CANARY_UID = 'canary_test_live_' + Date.now();

async function runLiveTest() {
  console.log('--- 1. Testing Live Read on trainer_profiles ---');
  const tpSnap = await getDocs(query(collection(db, 'trainer_profiles'), where('verificationStatus', '==', 'APPROVED')));
  console.log(`Live APPROVED trainers in Firestore: ${tpSnap.size} profiles found.`);

  console.log('\n--- 2. Testing Live Write (Trainer Submits Profile) ---');
  const canaryRef = doc(db, 'trainer_profiles', CANARY_UID);
  await setDoc(canaryRef, {
    uid: CANARY_UID,
    fullName: 'Live Test Coach Canary',
    verificationStatus: 'PENDING',
    isActive: true,
    isProfileCompleted: true,
    createdAt: new Date().toISOString()
  });
  console.log('Created temporary pending trainer in Firestore with ID:', CANARY_UID);

  const pendingDoc = await getDoc(canaryRef);
  if (pendingDoc.exists() && pendingDoc.data().verificationStatus === 'PENDING') {
    console.log('✅ Pending profile verified in live database!');
  } else {
    throw new Error('Failed to verify pending profile');
  }

  console.log('\n--- 3. Testing Live Admin Approval Write ---');
  await setDoc(canaryRef, {
    verificationStatus: 'APPROVED',
    isApproved: true,
    isActive: true,
    approvedAt: new Date().toISOString()
  }, { merge: true });

  const approvedDoc = await getDoc(canaryRef);
  if (approvedDoc.exists() && approvedDoc.data().verificationStatus === 'APPROVED') {
    console.log('✅ Approved status verified in live database!');
  } else {
    throw new Error('Failed to verify approved profile');
  }

  console.log('\n--- 4. Cleaning up Live Canary Doc ---');
  await deleteDoc(canaryRef);
  console.log('✅ Live canary doc deleted cleanly.');

  console.log('\n🎉 ALL LIVE CLOUD FIRESTORE TESTS PASSED 100%!');
  process.exit(0);
}

runLiveTest().catch(err => {
  console.error('❌ Live test error:', err);
  process.exit(1);
});
