import { initializeApp } from 'firebase/app';
import { getFirestore, collection, getDocs } from 'firebase/firestore';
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

const app = initializeApp(firebaseConfig);
const db = getFirestore(app);

const inspectCollections = ['users', 'Users', 'clients', 'Clients', 'trainers', 'Trainers', 'bookings', 'Bookings', 'plans', 'Plans'];

console.log('Inspecting Firestore collections in project:', firebaseConfig.projectId);

for (const colName of inspectCollections) {
  try {
    const snap = await getDocs(collection(db, colName));
    console.log(`\n=== Collection: "${colName}" (${snap.docs.length} docs) ===`);
    snap.docs.slice(0, 5).forEach((d) => {
      console.log(`Doc ID: ${d.id}`);
      console.log('Data:', JSON.stringify(d.data(), null, 2));
    });
  } catch (err) {
    console.log(`Error reading collection "${colName}":`, err.message);
  }
}
process.exit(0);
