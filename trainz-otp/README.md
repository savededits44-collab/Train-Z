# trainz-otp

Hardened Node.js serverless backend for **TRAIN Z** email OTP authentication, built for **Vercel** using **Firebase App Check**, **Firebase Admin SDK**, **Cloud Firestore**, and the **Brevo REST API**.

## Security Architecture

- **Firebase App Check Enforcement**: Both `/api/send-otp` and `/api/verify-otp` verify `X-Firebase-AppCheck` before touching Firestore or Brevo (Play Integrity on Android, App Attest on iOS).
- **Zero Server Memory**: All OTPs, rate limits, global quotas, and temporary abuse blocks are stored atomically in Cloud Firestore (`otp_codes`, `otp_rate_limits`, `otp_abuse_blocks`), working identically across multiple Vercel serverless instances.
- **OTP Protection**: CSPRNG 6-digit codes, HMAC-SHA256 hashing (`crypto.timingSafeEqual`), 5-minute expiry, atomic replay/race-condition prevention, and immediate invalidation of previous codes on resend.
- **Account Enumeration Protection**: Consistent `200` responses on `/api/send-otp` (no `404 user_not_found` leaks) and generic invalid-code errors on `/api/verify-otp`.
- **Multi-Layer Rate Limiting** (shared across `signup`, `login`, `verify`, `auto` so purpose-switching cannot bypass limits):
  - 1 OTP request / email / 60 seconds
  - 5 OTP requests / email / 15 minutes
  - 10 OTP requests / email / 24 hours
  - 15 OTP requests / IP / 15 minutes (trusted Vercel IP headers)
  - 30 verification attempts / IP / 15 minutes
  - 5 verification attempts per OTP (locks & wipes hash on 5th failure)
  - Global hourly (`200`) & daily (`1000`) caps to protect Brevo quota
- **Abuse Monitoring & Kill Switch**:
  - Automatic temporary blocks (`otp_abuse_blocks`) after repeated violations (default: 5 violations in 15 min → 30 min block).
  - Emergency kill switch supported via optional `OTP_SENDING_ENABLED=false` override in Vercel.
  - Structured JSON security logs with **zero** OTPs, tokens, emails, or stack traces.
- **HTTP Hardening**: HTTPS enforcement, strict 4 KB payload size limit, strict JSON key allowlist, restricted HTTP methods, HSTS/CSP-safe security headers, CORS control, and 10s Brevo timeout.
- **Zero-Boilerplate Configuration**: All rate limits, timeouts, abuse protection, and security flags live in [`lib/config.js`](lib/config.js) with secure defaults and optional environment variable overrides when needed.

## Project Structure

```text
trainz-otp/
├── api/
│   ├── health.js          # GET  /api/health
│   ├── send-otp.js        # POST /api/send-otp
│   └── verify-otp.js      # POST /api/verify-otp
├── lib/
│   ├── abuse.js           # Abuse blocks, kill switch, PII-free security logs
│   ├── app-check.js       # Firebase App Check token verification
│   ├── brevo.js           # Brevo REST API client (native fetch + timeout)
│   ├── config.js          # Centralized security defaults & optional env overrides
│   ├── email-template.js  # Trainz HTML + text OTP template
│   ├── firebase.js        # Lazy singleton Firebase Admin SDK
│   ├── http.js            # Security headers, HTTPS, CORS, 4 KB body guard, IP
│   ├── otp.js             # CSPRNG OTP, HMAC-SHA256, timing-safe compare
│   └── rate-limit.js      # Firestore atomic per-email/IP & global quota limiter
├── test/
│   └── otp-flow.test.js   # Functional + security test suite (node:test)
├── .env.example
├── .gitignore
├── package.json
└── vercel.json
```

## Setup Guide

### 1. Mandatory Environment Variables

Only **6 environment variables** are required to deploy to Vercel:

| Variable | Description |
| --- | --- |
| `FIREBASE_PROJECT_ID` | Firebase project ID from your service account JSON |
| `FIREBASE_CLIENT_EMAIL` | Firebase service account `client_email` |
| `FIREBASE_PRIVATE_KEY` | Firebase service account `private_key` (preserve `\n` escapes) |
| `BREVO_API_KEY` | Brevo transactional API key (`xkeysib-...`) |
| `BREVO_SENDER_EMAIL` | Verified sender email address in Brevo |
| `OTP_HMAC_SECRET` | Random 32+ byte secret (`node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"`) |

All other settings (sender name, Brevo timeout, rate limits, global email caps, abuse thresholds, App Check enforcement, HTTPS enforcement, kill switch, and CORS origins) use secure production defaults in [`lib/config.js`](lib/config.js) and can be optionally overridden via environment variables only when needed.

### 2. Firebase & App Check Setup
1. Download a Service Account private key JSON from **Firebase Console → Project Settings → Service accounts**.
2. Deploy Firestore rules (blocks client access to `otp_codes`, `otp_rate_limits`, and `otp_abuse_blocks`):
   ```bash
   firebase deploy --only firestore:rules
   ```
3. Before enforcing App Check in production, confirm your apps are registered in **Firebase Console → App Check**:
   - **Android**: Register with **Play Integrity** (add your release SHA-256 fingerprint).
   - **iOS**: Register with **App Attest** (and ensure the App Attest capability/entitlement is enabled in Xcode).
   - **Local Debug**: Copy the debug token printed by Flutter in debug mode and add it under **App Check → Apps → Manage debug tokens**.
4. *(Recommended)* Configure Firestore **TTL policies** on field `expiresAt` for `otp_codes`, `otp_rate_limits`, and `otp_abuse_blocks` for automatic cleanup.

### 3. Deploy to Vercel
```bash
cd trainz-otp
npm install
npx vercel --prod
```
Add only the 6 mandatory environment variables from `.env.example` in **Vercel → Project Settings → Environment Variables**, then redeploy.

Verify readiness:
```bash
curl https://<your-project>.vercel.app/api/health
```
Expected fields include `"configured": true`, `"appCheckRequired": true`, and `"otpSendingEnabled": true`.

### 4. Flutter App Configuration
Add only the public backend URL to `mobile/.env` or `--dart-define`:
```env
OTP_API_BASE_URL=https://<your-project>.vercel.app
```
Never place `BREVO_API_KEY`, `OTP_HMAC_SECRET`, or Firebase service account credentials in the mobile app.

### 5. Running Tests
```bash
cd trainz-otp
npm test
```
