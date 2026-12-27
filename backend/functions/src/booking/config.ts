import * as admin from 'firebase-admin';
import * as crypto from 'crypto';
import { defineSecret } from 'firebase-functions/params';

// Secrets must be set via:
//   firebase functions:secrets:set RAZORPAY_KEY_ID
//   firebase functions:secrets:set RAZORPAY_KEY_SECRET
//   firebase functions:secrets:set RAZORPAY_WEBHOOK_SECRET
export const RAZORPAY_KEY_ID = defineSecret('RAZORPAY_KEY_ID');
export const RAZORPAY_KEY_SECRET = defineSecret('RAZORPAY_KEY_SECRET');
export const RAZORPAY_WEBHOOK_SECRET = defineSecret('RAZORPAY_WEBHOOK_SECRET');

export interface BookingConfig {
  requestExpiryMinutes: number;
  paymentWindowMinutes: number;
  cancellationFullRefundHours: number;
  autoConfirmHours: number;
  quickMatchCount: number;
  platformFeePercent: number;
  paymentReminderMinutesBefore: number;
  sessionReminderHoursBefore: number;
  currency: string;
}

export const DEFAULT_BOOKING_CONFIG: BookingConfig = {
  requestExpiryMinutes: 120,
  paymentWindowMinutes: 30,
  cancellationFullRefundHours: 24,
  autoConfirmHours: 24,
  quickMatchCount: 5,
  platformFeePercent: 15,
  paymentReminderMinutesBefore: 10,
  sessionReminderHoursBefore: 2,
  currency: 'INR',
};

export interface RequestedSessionSlot {
  date: string; // YYYY-MM-DD
  startTime: string; // e.g. "07:00 AM" or "07:00"
  endTime: string; // e.g. "08:00 AM" or "08:00"
}

export type TrainsGenderPreference = 'MEN' | 'WOMEN' | 'ANYONE';

export function normalizeTrainsGenderPreference(
  value: unknown
): TrainsGenderPreference | null {
  const token = String(value ?? '').trim().toUpperCase();
  if (token === 'MEN' || token === 'MALE' || token === 'MEN_ONLY') return 'MEN';
  if (token === 'WOMEN' || token === 'FEMALE' || token === 'WOMEN_ONLY') return 'WOMEN';
  if (token === 'ANYONE' || token === 'ALL' || token === 'ANY' || token === 'BOTH') return 'ANYONE';
  return null;
}

/**
 * Step 2 Gender Rule:
 * - Trainers choose whom they train: MEN, WOMEN, or ANYONE.
 * - Legacy trainers with no preference set stay same-gender only until they change it themselves.
 */
export function trainerAcceptsClientGender(params: {
  trainerPreference?: unknown;
  trainerGender?: unknown;
  clientGender?: unknown;
}): boolean {
  const client = String(params.clientGender ?? '').trim().toUpperCase();
  if (!client) return true;

  const pref = normalizeTrainsGenderPreference(params.trainerPreference);
  if (pref === 'ANYONE') return true;
  if (pref === 'MEN') return client === 'MALE' || client === 'MEN';
  if (pref === 'WOMEN') return client === 'FEMALE' || client === 'WOMEN';

  // Legacy fallback: trainers who already joined stay same-gender only.
  const trainer = String(params.trainerGender ?? '').trim().toUpperCase();
  if (!trainer) return false;
  return client === trainer;
}

export async function getBookingConfig(
  db: admin.firestore.Firestore
): Promise<BookingConfig> {
  try {
    const snap = await db.collection('platform_settings').doc('booking_config').get();
    if (!snap.exists) return DEFAULT_BOOKING_CONFIG;
    const d = snap.data() || {};
    const num = (key: keyof BookingConfig, fallback: number, min = 1): number => {
      const val = Number(d[key]);
      return Number.isFinite(val) && val >= min ? val : fallback;
    };
    return {
      requestExpiryMinutes: num('requestExpiryMinutes', DEFAULT_BOOKING_CONFIG.requestExpiryMinutes),
      paymentWindowMinutes: num('paymentWindowMinutes', DEFAULT_BOOKING_CONFIG.paymentWindowMinutes),
      cancellationFullRefundHours: num('cancellationFullRefundHours', DEFAULT_BOOKING_CONFIG.cancellationFullRefundHours, 0),
      autoConfirmHours: num('autoConfirmHours', DEFAULT_BOOKING_CONFIG.autoConfirmHours),
      quickMatchCount: Math.min(5, Math.max(3, num('quickMatchCount', DEFAULT_BOOKING_CONFIG.quickMatchCount, 3))),
      platformFeePercent: Math.min(50, Math.max(0, num('platformFeePercent', DEFAULT_BOOKING_CONFIG.platformFeePercent, 0))),
      paymentReminderMinutesBefore: num('paymentReminderMinutesBefore', DEFAULT_BOOKING_CONFIG.paymentReminderMinutesBefore),
      sessionReminderHoursBefore: num('sessionReminderHoursBefore', DEFAULT_BOOKING_CONFIG.sessionReminderHoursBefore),
      currency: typeof d.currency === 'string' && d.currency.trim() ? d.currency.trim().toUpperCase() : 'INR',
    };
  } catch {
    return DEFAULT_BOOKING_CONFIG;
  }
}

export function isProhibitedTrainingLocation(location?: string | null): boolean {
  if (!location) return false;
  const prohibitedPattern =
    /\b(home|residential|residence|flat|apartment|villa|condo|outdoor|public park|jogging track)\b|house\s*no/i;
  return prohibitedPattern.test(String(location).trim());
}

export function calculateHaversineDistanceKm(
  lat1: number,
  lon1: number,
  lat2: number,
  lon2: number
): number {
  const earthRadiusKm = 6371.0;
  const dLat = ((lat2 - lat1) * Math.PI) / 180.0;
  const dLon = ((lon2 - lon1) * Math.PI) / 180.0;
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos((lat1 * Math.PI) / 180.0) *
      Math.cos((lat2 * Math.PI) / 180.0) *
      Math.sin(dLon / 2) *
      Math.sin(dLon / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return earthRadiusKm * c;
}

export function timingSafeHexEqual(expectedHex: string, receivedHex: string): boolean {
  try {
    const a = Buffer.from(expectedHex.trim().toLowerCase(), 'utf8');
    const b = Buffer.from(receivedHex.trim().toLowerCase(), 'utf8');
    if (a.length !== b.length || a.length === 0) return false;
    return crypto.timingSafeEqual(a, b);
  } catch {
    return false;
  }
}

export function writeNotification(
  db: admin.firestore.Firestore,
  params: {
    userId: string;
    title: string;
    body: string;
    type: string;
    data?: Record<string, string | number | boolean | null>;
  },
  tx?: admin.firestore.Transaction
): admin.firestore.DocumentReference {
  const ref = db.collection('notifications').doc();
  const payload = {
    id: ref.id,
    userId: params.userId,
    title: params.title,
    body: params.body,
    type: params.type,
    isRead: false,
    data: params.data || {},
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  };
  if (tx) {
    tx.set(ref, payload);
  } else {
    void ref.set(payload);
  }
  return ref;
}

export async function writeNotificationAsync(
  db: admin.firestore.Firestore,
  params: {
    userId: string;
    title: string;
    body: string;
    type: string;
    data?: Record<string, string | number | boolean | null>;
  }
): Promise<admin.firestore.DocumentReference> {
  const ref = db.collection('notifications').doc();
  await ref.set({
    id: ref.id,
    userId: params.userId,
    title: params.title,
    body: params.body,
    type: params.type,
    isRead: false,
    data: params.data || {},
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  return ref;
}

export function computeFeeSplit(
  grossAmount: number,
  platformFeePercent: number
): { platformFeeAmount: number; trainerPayoutAmount: number } {
  const platformFeeAmount = Math.round((grossAmount * platformFeePercent) / 100);
  const trainerPayoutAmount = Math.max(0, grossAmount - platformFeeAmount);
  return { platformFeeAmount, trainerPayoutAmount };
}
