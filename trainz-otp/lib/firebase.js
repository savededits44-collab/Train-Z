let cachedAdmin = null;
let cachedApp = null;

function getRequiredEnv(name) {
  const value = process.env[name]?.trim();
  if (!value) {
    throw new Error(`Missing required environment variable: ${name}`);
  }
  return value;
}

function formatPrivateKey(rawKey) {
  // Strip accidental surrounding quotes and convert literal "\n" escapes to real newlines
  return rawKey
    .trim()
    .replace(/^["']|["']$/g, '')
    .replace(/\\n/g, '\n');
}

async function loadAdmin() {
  if (!cachedAdmin) {
    const mod = await import('firebase-admin');
    cachedAdmin = mod.default ?? mod;
  }
  return cachedAdmin;
}

/**
 * Lazily initializes and returns the singleton Firebase Admin app.
 * Reused safely across warm Vercel serverless invocations.
 */
export async function getFirebaseAdmin() {
  if (cachedApp) return cachedApp;

  const admin = await loadAdmin();
  if (admin.apps.length > 0) {
    cachedApp = admin.apps[0];
    return cachedApp;
  }

  const projectId = getRequiredEnv('FIREBASE_PROJECT_ID');
  const clientEmail = getRequiredEnv('FIREBASE_CLIENT_EMAIL');
  const privateKey = formatPrivateKey(getRequiredEnv('FIREBASE_PRIVATE_KEY'));

  cachedApp = admin.initializeApp({
    credential: admin.credential.cert({
      projectId,
      clientEmail,
      privateKey,
    }),
  });

  return cachedApp;
}

export async function getDb() {
  const app = await getFirebaseAdmin();
  return app.firestore();
}

export async function getAuth() {
  const app = await getFirebaseAdmin();
  return app.auth();
}

export async function getServerTimestamp() {
  const admin = await loadAdmin();
  return admin.firestore.FieldValue.serverTimestamp();
}
