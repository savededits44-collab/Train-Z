# trainz-otp

Lightweight Node.js serverless backend for **TRAIN Z** email OTP authentication, built for **Vercel** using the **Brevo REST API** and **Firebase Admin SDK**.

## Features

- **6-digit email OTP** generated with `crypto.randomInt`.
- **Brevo REST API v3** integration via native `fetch` (zero extra email dependencies).
- **Cloud Firestore storage** for OTPs (`otp_codes`) and rate limits (`otp_rate_limits`) — zero in-memory state.
- **HMAC-SHA256 hashed OTPs** with constant-time verification (`crypto.timingSafeEqual`).
- **5-minute OTP expiry**, **60-second resend cooldown**, and **max 5 verification attempts** (locks and clears hash on the 5th failure).
- **Atomic invalidation** on successful verification (replay-proof) and on resend (previous codes stop working immediately).
- **Rate limiting** (transaction-safe in Firestore):
  - 5 OTP sends / 15 min per email
  - 15 OTP sends / 15 min per IP
  - 30 verify attempts / 15 min per IP
- **Firebase Auth custom tokens** issued after OTP verification while preserving existing user accounts, UIDs, and profile data.
- **Trainz-branded email template** (obsidian `#111111` + electric lime `#C8F135`, HTML + plain text fallback).
- **Single runtime dependency**: `firebase-admin`.

## Project Structure

```text
trainz-otp/
├── api/
│   ├── health.js        # GET  /api/health
│   ├── send-otp.js      # POST /api/send-otp
│   └── verify-otp.js    # POST /api/verify-otp
├── lib/
│   ├── brevo.js         # Brevo REST API client
│   ├── email-template.js# Trainz HTML + text OTP template
│   ├── firebase.js      # Lazy singleton Firebase Admin SDK
│   ├── http.js          # CORS, JSON body parsing, IP extraction
│   ├── otp.js           # OTP generation, HMAC hashing, validation
│   └── rate-limit.js    # Firestore-backed atomic rate limiter
├── test/
│   └── otp-flow.test.js # Node built-in test suite
├── .env.example
├── .gitignore
├── package.json
└── vercel.json
```

## API Endpoints

### `GET /api/health`
Returns service status and whether all required environment variables are present.

### `POST /api/send-otp`
Request body:
```json
{
  "email": "user@example.com",
  "purpose": "signup | login | verify | auto",
  "name": "Optional Recipient Name"
}
```
Success (`200`):
```json
{
  "ok": true,
  "message": "Verification code sent successfully.",
  "purpose": "signup",
  "expiresInSeconds": 300,
  "resendCooldownSeconds": 60
}
```

### `POST /api/verify-otp`
Request body:
```json
{
  "email": "user@example.com",
  "otp": "482913",
  "purpose": "signup | login | verify | auto",
  "name": "Optional Display Name"
}
```
Success (`200`):
```json
{
  "ok": true,
  "customToken": "<firebase-custom-token>",
  "uid": "<firebase-uid>",
  "email": "user@example.com",
  "emailVerified": true,
  "isNewUser": false
}
```

---

## Step 1: Brevo Configuration

1. Sign in to [Brevo](https://www.brevo.com/).
2. Go to **Senders, Domains & Dedicated IPs → Senders** and add/verify your sender email address (e.g. `no-reply@yourdomain.com`).
3. (Recommended for production) Verify your domain's SPF and DKIM DNS records in Brevo so OTP emails land in the inbox instead of Spam.
4. Go to **SMTP & API → API Keys → Generate a new API key**.
5. Copy the key (`xkeysib-...`) and save it as `BREVO_API_KEY`.

## Step 2: Firebase Configuration

1. Open the [Firebase Console](https://console.firebase.google.com/) and select your TRAIN Z project.
2. Go to **Project Settings → Service accounts → Generate new private key**.
3. From the downloaded JSON file, copy:
   - `project_id` → `FIREBASE_PROJECT_ID`
   - `client_email` → `FIREBASE_CLIENT_EMAIL`
   - `private_key` → `FIREBASE_PRIVATE_KEY` (keep the `\n` escapes intact)
4. Ensure **Cloud Firestore** and **Firebase Authentication** are enabled in your project.
5. Deploy updated Firestore rules (explicitly blocks client reads/writes to `otp_codes` and `otp_rate_limits`):
   ```bash
   firebase deploy --only firestore:rules
   ```
6. *(Optional cleanup)* In **Firestore → Time-to-live (TTL)**, add TTL policies on field `expiresAt` for both `otp_codes` and `otp_rate_limits` so expired records are automatically purged.

## Step 3: Deploy to Vercel

1. Push this repo (or just `trainz-otp/`) to GitHub/GitLab/Bitbucket, or deploy directly with the Vercel CLI:
   ```bash
   cd trainz-otp
   npm install
   npx vercel --prod
   ```
2. If using the Vercel Dashboard:
   - Import the repository.
   - Set **Root Directory** to `trainz-otp`.
   - Framework Preset: **Other**.
3. Generate an HMAC secret:
   ```bash
   node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
   ```
4. Add these **Environment Variables** in **Vercel → Project Settings → Environment Variables**:
   - `FIREBASE_PROJECT_ID`
   - `FIREBASE_CLIENT_EMAIL`
   - `FIREBASE_PRIVATE_KEY`
   - `BREVO_API_KEY`
   - `BREVO_SENDER_EMAIL`
   - `BREVO_SENDER_NAME` (e.g. `TRAIN Z`)
   - `OTP_HMAC_SECRET`
   - `ALLOWED_ORIGINS` *(optional, comma-separated origins for web clients)*
5. Redeploy after setting environment variables and verify:
   ```bash
   curl https://<your-project>.vercel.app/api/health
   ```
   Confirm `"configured": true`.

## Step 4: Configure the Mobile App

Add your deployed Vercel URL to `mobile/.env` (or pass via `--dart-define`):

```env
OTP_API_BASE_URL=https://<your-project>.vercel.app
```

Or run with `--dart-define`:
```bash
flutter run --dart-define=OTP_API_BASE_URL=https://<your-project>.vercel.app
```

## Running Tests Locally

```bash
cd trainz-otp
npm test
```

All tests use Node's built-in test runner (`node:test`) with in-memory test doubles for Firestore, Firebase Auth, and Brevo.
