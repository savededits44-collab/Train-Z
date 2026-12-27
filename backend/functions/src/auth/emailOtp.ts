import * as admin from 'firebase-admin';
import * as crypto from 'crypto';
import * as net from 'net';
import * as tls from 'tls';
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { defineSecret } from 'firebase-functions/params';
import { assertNotSuspended } from '../onboarding/authClaims';

// Configure in Firebase Secret Manager before deploying:
//   firebase functions:secrets:set BREVO_SMTP_HOST
//   firebase functions:secrets:set BREVO_SMTP_PORT
//   firebase functions:secrets:set BREVO_SMTP_USER
//   firebase functions:secrets:set BREVO_SMTP_KEY
//   firebase functions:secrets:set BREVO_FROM_EMAIL
//   firebase functions:secrets:set BREVO_FROM_NAME
//   firebase functions:secrets:set OTP_HMAC_SECRET
export const BREVO_SMTP_HOST = defineSecret('BREVO_SMTP_HOST');
export const BREVO_SMTP_PORT = defineSecret('BREVO_SMTP_PORT');
export const BREVO_SMTP_USER = defineSecret('BREVO_SMTP_USER');
export const BREVO_SMTP_KEY = defineSecret('BREVO_SMTP_KEY');
export const BREVO_FROM_EMAIL = defineSecret('BREVO_FROM_EMAIL');
export const BREVO_FROM_NAME = defineSecret('BREVO_FROM_NAME');
export const OTP_HMAC_SECRET = defineSecret('OTP_HMAC_SECRET');

const EMAIL_OTPS_COLLECTION = 'email_otps';
const OTP_EXPIRY_MS = 10 * 60 * 1000; // 10 minutes
const RESEND_COOLDOWN_MS = 60 * 1000; // 60 seconds
const MAX_SENDS_PER_HOUR = 5;
const MAX_VERIFY_ATTEMPTS = 5;

function generateOtp(): string {
  return String(crypto.randomInt(100000, 1000000));
}

function generateSalt(): string {
  return crypto.randomBytes(16).toString('hex');
}

function hashOtp(secret: string, uid: string, salt: string, otp: string): string {
  return crypto
    .createHmac('sha256', secret)
    .update(`${uid}:${salt}:${otp}`)
    .digest('hex');
}

function timingSafeHexEqual(expectedHex: string, actualHex: string): boolean {
  if (!expectedHex || expectedHex.length !== actualHex.length) return false;
  return crypto.timingSafeEqual(
    Buffer.from(expectedHex, 'utf8'),
    Buffer.from(actualHex, 'utf8')
  );
}

function escapeHtml(input: string): string {
  return input
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

class SmtpLineReader {
  private buffer = '';
  private queue: string[] = [];
  private waiters: Array<{
    resolve: (line: string) => void;
    reject: (err: Error) => void;
  }> = [];
  private closed = false;
  private socket: net.Socket | tls.TLSSocket;

  private readonly onData = (chunk: Buffer) => {
    this.buffer += chunk.toString('utf8');
    let idx = this.buffer.indexOf('\n');
    while (idx !== -1) {
      const line = this.buffer.slice(0, idx).replace(/\r$/, '');
      this.buffer = this.buffer.slice(idx + 1);
      const waiter = this.waiters.shift();
      if (waiter) {
        waiter.resolve(line);
      } else {
        this.queue.push(line);
      }
      idx = this.buffer.indexOf('\n');
    }
  };

  private readonly onError = (err: Error) => {
    this.closed = true;
    while (this.waiters.length > 0) {
      this.waiters.shift()!.reject(err);
    }
  };

  private readonly onClose = () => {
    this.closed = true;
    while (this.waiters.length > 0) {
      this.waiters.shift()!.reject(new Error('SMTP connection closed unexpectedly.'));
    }
  };

  constructor(socket: net.Socket | tls.TLSSocket) {
    this.socket = socket;
    socket.on('data', this.onData);
    socket.on('error', this.onError);
    socket.on('close', this.onClose);
  }

  private nextLine(timeoutMs = 15000): Promise<string> {
    if (this.queue.length > 0) {
      return Promise.resolve(this.queue.shift()!);
    }
    if (this.closed) {
      return Promise.reject(new Error('SMTP connection closed unexpectedly.'));
    }
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        const i = this.waiters.findIndex((w) => w.resolve === wrappedResolve);
        if (i >= 0) this.waiters.splice(i, 1);
        reject(new Error('SMTP server response timed out.'));
      }, timeoutMs);

      const wrappedResolve = (line: string) => {
        clearTimeout(timer);
        resolve(line);
      };
      const wrappedReject = (err: Error) => {
        clearTimeout(timer);
        reject(err);
      };
      this.waiters.push({ resolve: wrappedResolve, reject: wrappedReject });
    });
  }

  async expectCode(expectedCode: number): Promise<string> {
    const lines: string[] = [];
    for (;;) {
      const line = await this.nextLine();
      lines.push(line);
      if (line.length >= 3 && (line.length === 3 || line[3] === ' ')) {
        const code = Number(line.slice(0, 3));
        if (code !== expectedCode && !(expectedCode === 250 && code === 251)) {
          throw new Error(`SMTP error (${code}): ${line.trim()}`);
        }
        return lines.join('\n');
      }
    }
  }

  detach(): void {
    this.socket.off('data', this.onData);
    this.socket.off('error', this.onError);
    this.socket.off('close', this.onClose);
  }
}

async function sendViaSmtp(params: {
  host: string;
  port: number;
  username: string;
  password: string;
  fromEmail: string;
  fromName: string;
  toEmail: string;
  subject: string;
  textBody: string;
  htmlBody: string;
}): Promise<void> {
  let socket: net.Socket | tls.TLSSocket | null = null;
  let reader: SmtpLineReader | null = null;

  const writeCmd = (s: net.Socket | tls.TLSSocket, cmd: string) =>
    new Promise<void>((resolve, reject) => {
      s.write(`${cmd}\r\n`, (err) => (err ? reject(err) : resolve()));
    });

  try {
    if (params.port === 465) {
      socket = await new Promise<tls.TLSSocket>((resolve, reject) => {
        const s = tls.connect(
          { host: params.host, port: params.port, servername: params.host },
          () => resolve(s)
        );
        s.setTimeout(15000, () => s.destroy(new Error('SMTP TLS connect timeout.')));
        s.once('error', reject);
      });
      reader = new SmtpLineReader(socket);
      await reader.expectCode(220);
      await writeCmd(socket, 'EHLO trainz.app');
      await reader.expectCode(250);
    } else {
      const raw = await new Promise<net.Socket>((resolve, reject) => {
        const s = net.connect({ host: params.host, port: params.port }, () => resolve(s));
        s.setTimeout(15000, () => s.destroy(new Error('SMTP connect timeout.')));
        s.once('error', reject);
      });
      socket = raw;
      reader = new SmtpLineReader(raw);
      await reader.expectCode(220);
      await writeCmd(raw, 'EHLO trainz.app');
      await reader.expectCode(250);
      await writeCmd(raw, 'STARTTLS');
      await reader.expectCode(220);
      reader.detach();

      const secure = await new Promise<tls.TLSSocket>((resolve, reject) => {
        const s = tls.connect({ socket: raw, servername: params.host }, () => resolve(s));
        s.setTimeout(15000, () => s.destroy(new Error('SMTP STARTTLS timeout.')));
        s.once('error', reject);
      });
      socket = secure;
      reader = new SmtpLineReader(secure);
      await writeCmd(secure, 'EHLO trainz.app');
      await reader.expectCode(250);
    }

    await writeCmd(socket, 'AUTH LOGIN');
    await reader.expectCode(334);
    await writeCmd(socket, Buffer.from(params.username, 'utf8').toString('base64'));
    await reader.expectCode(334);
    await writeCmd(socket, Buffer.from(params.password, 'utf8').toString('base64'));
    await reader.expectCode(235);

    await writeCmd(socket, `MAIL FROM:<${params.fromEmail}>`);
    await reader.expectCode(250);
    await writeCmd(socket, `RCPT TO:<${params.toEmail}>`);
    await reader.expectCode(250);
    await writeCmd(socket, 'DATA');
    await reader.expectCode(354);

    const nowUtc = new Date();
    const boundary = `trainz_${nowUtc.getTime()}`;
    const safeFromName = params.fromName.replace(/[\r\n"]/g, '');
    const safeSubject = params.subject.replace(/[\r\n]/g, '');
    const senderDomain = params.fromEmail.includes('@')
      ? params.fromEmail.split('@')[1].trim()
      : 'trainz.app';
    const messageId = `<${nowUtc.getTime()}.${generateSalt()}@${senderDomain}>`;

    const mime = [
      `Date: ${nowUtc.toUTCString()}`,
      `Message-ID: ${messageId}`,
      `From: "${safeFromName}" <${params.fromEmail}>`,
      `Reply-To: <${params.fromEmail}>`,
      `To: <${params.toEmail}>`,
      `Subject: ${safeSubject}`,
      'MIME-Version: 1.0',
      `Content-Type: multipart/alternative; boundary="${boundary}"`,
      '',
      `--${boundary}`,
      'Content-Type: text/plain; charset=utf-8',
      'Content-Transfer-Encoding: 8bit',
      '',
      params.textBody.replace(/\r?\n/g, '\r\n'),
      `--${boundary}`,
      'Content-Type: text/html; charset=utf-8',
      'Content-Transfer-Encoding: 8bit',
      '',
      params.htmlBody.replace(/\r?\n/g, '\r\n'),
      `--${boundary}--`,
      '',
    ].join('\r\n');

    const stuffed = mime.replace(/\r\n\./g, '\r\n..');
    await new Promise<void>((resolve, reject) => {
      socket!.write(`${stuffed}\r\n.\r\n`, (err) => (err ? reject(err) : resolve()));
    });
    await reader.expectCode(250);
    await writeCmd(socket, 'QUIT').catch(() => undefined);
  } finally {
    reader?.detach();
    socket?.destroy();
  }
}

export function createSendEmailVerificationOtpHandler(db: admin.firestore.Firestore) {
  return onCall(
    {
      secrets: [
        BREVO_SMTP_HOST,
        BREVO_SMTP_PORT,
        BREVO_SMTP_USER,
        BREVO_SMTP_KEY,
        BREVO_FROM_EMAIL,
        BREVO_FROM_NAME,
        OTP_HMAC_SECRET,
      ],
    },
    async (request) => {
      if (!request.auth) {
        throw new HttpsError('unauthenticated', 'Authentication required.');
      }
      const uid = request.auth.uid;
      await assertNotSuspended(db, uid, request.auth.token);

      const authUser = await admin.auth().getUser(uid);
      const email = (authUser.email || '').trim().toLowerCase();
      if (!email) {
        throw new HttpsError('failed-precondition', 'No email address associated with this account.');
      }

      const userSnap = await db.collection('users').doc(uid).get();
      if (authUser.emailVerified || userSnap.data()?.isEmailVerified === true) {
        return {
          alreadyVerified: true,
          resendCooldownSeconds: 0,
          expiresInSeconds: 0,
        };
      }

      const smtpHost = (BREVO_SMTP_HOST.value() || 'smtp-relay.brevo.com').trim();
      const smtpPort = Number(BREVO_SMTP_PORT.value() || 587) || 587;
      const smtpUser = (BREVO_SMTP_USER.value() || '').trim();
      const smtpKey = (BREVO_SMTP_KEY.value() || '').trim();
      const fromEmail = (BREVO_FROM_EMAIL.value() || smtpUser).trim();
      const fromName = (BREVO_FROM_NAME.value() || 'TRAIN Z').trim();
      const hmacSecret = (OTP_HMAC_SECRET.value() || '').trim();

      if (!smtpUser || !smtpKey || !hmacSecret) {
        throw new HttpsError(
          'failed-precondition',
          'Email OTP secrets are not configured in Cloud Functions.'
        );
      }

      const otpRef = db.collection(EMAIL_OTPS_COLLECTION).doc(uid);
      const otp = generateOtp();
      const salt = generateSalt();
      const otpHash = hashOtp(hmacSecret, uid, salt, otp);
      const now = Date.now();

      await db.runTransaction(async (tx) => {
        const existingSnap = await tx.get(otpRef);
        let sendCount = 1;
        let sendWindowStartMs = now;

        if (existingSnap.exists) {
          const prev = existingSnap.data() || {};
          const resendAvailableAtMs = Number(prev.resendAvailableAtMs || 0);
          if (resendAvailableAtMs > now) {
            const retrySec = Math.ceil((resendAvailableAtMs - now) / 1000);
            throw new HttpsError(
              'resource-exhausted',
              `Please wait ${retrySec}s before requesting another verification code.`
            );
          }
          const prevWindowStart = Number(prev.sendWindowStartMs || 0);
          const prevCount = Number(prev.sendCount || 0);
          if (now - prevWindowStart < 60 * 60 * 1000) {
            if (prevCount >= MAX_SENDS_PER_HOUR) {
              throw new HttpsError(
                'resource-exhausted',
                'Hourly verification code limit reached. Please try again in an hour.'
              );
            }
            sendCount = prevCount + 1;
            sendWindowStartMs = prevWindowStart;
          }
        }

        tx.set(otpRef, {
          uid,
          email,
          otpHash,
          salt,
          attempts: 0,
          maxAttempts: MAX_VERIFY_ATTEMPTS,
          sendCount,
          sendWindowStartMs,
          expiresAtMs: now + OTP_EXPIRY_MS,
          resendAvailableAtMs: now + RESEND_COOLDOWN_MS,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      });

      const recipientName = (authUser.displayName || '').trim() || 'Athlete';
      try {
        await sendViaSmtp({
          host: smtpHost,
          port: smtpPort,
          username: smtpUser,
          password: smtpKey,
          fromEmail,
          fromName,
          toEmail: email,
          subject: `Your Train Z verification code: ${otp}`,
          textBody:
            `Hi ${recipientName},\n\n` +
            `Your Train Z verification code is ${otp}.\n` +
            'It expires in 10 minutes.\n\n' +
            'If you did not create a Train Z account, you can safely ignore this message.\n\n' +
            'Thanks,\nTrain Z Team',
          htmlBody:
            '<!DOCTYPE html><html><body style="font-family:Arial,sans-serif;color:#222;line-height:1.5;">' +
            '<div style="max-width:480px;margin:0 auto;padding:24px;border:1px solid #e5e7eb;border-radius:10px;">' +
            '<h2 style="margin:0 0 12px;font-size:18px;color:#111;">Verify your email address</h2>' +
            `<p style="margin:0 0 16px;font-size:14px;">Hi ${escapeHtml(recipientName)},</p>` +
            '<p style="margin:0 0 16px;font-size:14px;">Use this verification code in the Train Z app:</p>' +
            `<div style="margin:20px 0;padding:14px 16px;background:#f3f4f6;border-radius:8px;text-align:center;font-size:26px;font-weight:700;letter-spacing:4px;color:#111;">${otp}</div>` +
            '<p style="margin:0 0 8px;font-size:13px;color:#555;">This code expires in 10 minutes.</p>' +
            '</div></body></html>',
        });
      } catch (err) {
        await otpRef.delete().catch(() => undefined);
        throw new HttpsError(
          'unavailable',
          `Unable to send verification email: ${err instanceof Error ? err.message : 'SMTP error'}`
        );
      }

      return {
        alreadyVerified: false,
        resendCooldownSeconds: Math.floor(RESEND_COOLDOWN_MS / 1000),
        expiresInSeconds: Math.floor(OTP_EXPIRY_MS / 1000),
      };
    }
  );
}

export function createVerifyEmailVerificationOtpHandler(db: admin.firestore.Firestore) {
  return onCall({ secrets: [OTP_HMAC_SECRET] }, async (request) => {
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Authentication required.');
    }
    const uid = request.auth.uid;
    await assertNotSuspended(db, uid, request.auth.token);

    const cleanOtp = String(request.data?.otp || '').trim();
    if (!/^\d{6}$/.test(cleanOtp)) {
      throw new HttpsError(
        'invalid-argument',
        'Please enter a valid 6-digit verification code.'
      );
    }

    const hmacSecret = (OTP_HMAC_SECRET.value() || '').trim();
    if (!hmacSecret) {
      throw new HttpsError(
        'failed-precondition',
        'OTP_HMAC_SECRET is not configured in Cloud Functions.'
      );
    }

    const otpRef = db.collection(EMAIL_OTPS_COLLECTION).doc(uid);
    const now = Date.now();

    const result = await db.runTransaction(async (tx) => {
      const snap = await tx.get(otpRef);
      if (!snap.exists) {
        return { error: 'not-found' as const };
      }
      const data = snap.data() || {};
      const expiresAtMs = Number(data.expiresAtMs || 0);
      const attempts = Number(data.attempts || 0);
      const maxAttempts = Number(data.maxAttempts || MAX_VERIFY_ATTEMPTS);

      if (expiresAtMs < now) {
        tx.delete(otpRef);
        return { error: 'expired' as const };
      }
      if (attempts >= maxAttempts) {
        tx.delete(otpRef);
        return { error: 'locked' as const };
      }

      const expectedHex = String(data.otpHash || '');
      const salt = String(data.salt || '');
      const actualHex = hashOtp(hmacSecret, uid, salt, cleanOtp);

      if (!timingSafeHexEqual(expectedHex, actualHex)) {
        const nextAttempts = attempts + 1;
        if (nextAttempts >= maxAttempts) {
          tx.delete(otpRef);
          return { error: 'locked' as const };
        }
        tx.update(otpRef, {
          attempts: nextAttempts,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        return { error: 'invalid' as const, remaining: maxAttempts - nextAttempts };
      }

      tx.delete(otpRef);
      tx.set(
        db.collection('users').doc(uid),
        {
          isEmailVerified: true,
          emailVerifiedAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      return { ok: true as const };
    });

    if ('error' in result) {
      if (result.error === 'not-found') {
        throw new HttpsError(
          'not-found',
          'No active verification code found. Please tap Resend OTP.'
        );
      }
      if (result.error === 'expired') {
        throw new HttpsError(
          'deadline-exceeded',
          'Verification code has expired. Please tap Resend OTP.'
        );
      }
      if (result.error === 'locked') {
        throw new HttpsError(
          'resource-exhausted',
          'Too many incorrect attempts. Please request a new verification code.'
        );
      }
      throw new HttpsError(
        'permission-denied',
        `Invalid verification code. ${result.remaining} attempt(s) remaining.`
      );
    }

    await admin.auth().updateUser(uid, { emailVerified: true }).catch(() => undefined);
    return { verified: true };
  });
}
