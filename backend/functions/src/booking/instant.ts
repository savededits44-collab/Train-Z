import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import * as admin from 'firebase-admin';
import * as crypto from 'crypto';
import Razorpay from 'razorpay';
import {
  calculateHaversineDistanceKm,
  computeFeeSplit,
  RAZORPAY_KEY_ID,
  RAZORPAY_KEY_SECRET,
  timingSafeHexEqual,
  trainerAcceptsClientGender,
  writeNotificationAsync,
} from './config';
import { revealWorkoutLocationAfterPayment } from './workoutLocationReveal';
import { assertNotSuspended } from '../onboarding/authClaims';

export interface InstantBookingConfig {
  priceRupees: number;
  currency: string;
  expirySeconds: number;
  sirenDurationSeconds: number;
  sessionDurationMinutes: number;
  platformFeePercent: number;
}

export const DEFAULT_INSTANT_BOOKING_CONFIG: InstantBookingConfig = {
  priceRupees: 999,
  currency: 'INR',
  expirySeconds: 120,
  sirenDurationSeconds: 60,
  sessionDurationMinutes: 60,
  platformFeePercent: 15,
};

export async function getInstantBookingConfig(
  db: admin.firestore.Firestore
): Promise<InstantBookingConfig> {
  try {
    const snap = await db.collection('platform_settings').doc('instant_booking_config').get();
    if (!snap.exists) return DEFAULT_INSTANT_BOOKING_CONFIG;
    const d = snap.data() || {};
    const num = (key: keyof InstantBookingConfig, fallback: number, min = 1): number => {
      const val = Number(d[key]);
      return Number.isFinite(val) && val >= min ? val : fallback;
    };
    return {
      priceRupees: num('priceRupees', DEFAULT_INSTANT_BOOKING_CONFIG.priceRupees),
      currency:
        typeof d.currency === 'string' && d.currency.trim()
          ? d.currency.trim().toUpperCase()
          : DEFAULT_INSTANT_BOOKING_CONFIG.currency,
      expirySeconds: num('expirySeconds', DEFAULT_INSTANT_BOOKING_CONFIG.expirySeconds, 30),
      sirenDurationSeconds: num(
        'sirenDurationSeconds',
        DEFAULT_INSTANT_BOOKING_CONFIG.sirenDurationSeconds,
        15
      ),
      sessionDurationMinutes: num(
        'sessionDurationMinutes',
        DEFAULT_INSTANT_BOOKING_CONFIG.sessionDurationMinutes,
        30
      ),
      platformFeePercent: Math.min(
        50,
        Math.max(0, num('platformFeePercent', DEFAULT_INSTANT_BOOKING_CONFIG.platformFeePercent, 0))
      ),
    };
  } catch {
    return DEFAULT_INSTANT_BOOKING_CONFIG;
  }
}

function getRazorpayClient(): Razorpay {
  const keyId = RAZORPAY_KEY_ID.value();
  const keySecret = RAZORPAY_KEY_SECRET.value();
  if (!keyId || !keySecret) {
    throw new HttpsError(
      'failed-precondition',
      'Razorpay secrets are not configured in Cloud Functions.'
    );
  }
  return new Razorpay({ key_id: keyId, key_secret: keySecret });
}

function normalizeCityToken(value: unknown): string {
  return String(value || '')
    .trim()
    .toLowerCase()
    .replace(/\bcity\b/g, '')
    .replace(/\s+/g, ' ')
    .trim();
}

function citiesMatch(clientCity: string, trainerCity: string): boolean {
  const c = normalizeCityToken(clientCity);
  const t = normalizeCityToken(trainerCity);
  if (!c || !t) return false;
  return c === t || t.includes(c) || c.includes(t);
}

interface EligibleInstantTrainer {
  trainerId: string;
  trainerName: string;
  trainerPhotoUrl: string | null;
  distanceKm: number | null;
  fcmTokens: string[];
}

function extractTokens(userData: admin.firestore.DocumentData): string[] {
  const out = new Set<string>();
  if (Array.isArray(userData.fcmTokens)) {
    for (const t of userData.fcmTokens) {
      if (typeof t === 'string' && t.trim()) out.add(t.trim());
    }
  }
  if (typeof userData.fcmToken === 'string' && userData.fcmToken.trim()) {
    out.add(userData.fcmToken.trim());
  }
  return Array.from(out);
}

async function findEligibleInstantTrainers(
  db: admin.firestore.Firestore,
  params: {
    clientGender: string | null;
    clientCity: string;
    clientLat: number | null;
    clientLng: number | null;
  }
): Promise<EligibleInstantTrainer[]> {
  const snap = await db
    .collection('trainer_profiles')
    .where('verificationStatus', '==', 'APPROVED')
    .where('isActive', '==', true)
    .get();

  const candidates: Array<{
    trainerId: string;
    trainerName: string;
    trainerPhotoUrl: string | null;
    distanceKm: number | null;
  }> = [];

  for (const doc of snap.docs) {
    const t = doc.data() || {};
    const trainerId = doc.id;

    // 1. Step 2 Gender Rule: trainer chooses MEN, WOMEN, or ANYONE; legacy stays same-gender only
    const trainerGender = String(t.gender || '').trim().toUpperCase();
    const clientGender = String(params.clientGender || '').trim().toUpperCase();
    if (
      !trainerAcceptsClientGender({
        trainerPreference: t.trainsGenderPreference,
        trainerGender,
        clientGender,
      })
    ) {
      continue;
    }

    // 2. Same city match (cityId / city / primaryGymCity)
    const trainerCity = String(t.city || t.cityId || t.primaryCity || '');
    if (params.clientCity && trainerCity && !citiesMatch(params.clientCity, trainerCity)) {
      continue;
    }

    // 3. Travel radius check when coordinates exist on both sides
    const tLat = Number(
      t.activeLat ?? t.primaryGymLat ?? t.latitude ?? t.lat ?? t.currentLat
    );
    const tLng = Number(
      t.activeLng ?? t.primaryGymLng ?? t.longitude ?? t.lng ?? t.currentLng
    );
    const radiusKm = Number(t.travelRadiusKm ?? 15);
    let distanceKm: number | null = null;
    if (
      params.clientLat !== null &&
      params.clientLng !== null &&
      Number.isFinite(tLat) &&
      Number.isFinite(tLng) &&
      tLat !== 0 &&
      tLng !== 0
    ) {
      distanceKm = Number(
        calculateHaversineDistanceKm(tLat, tLng, params.clientLat, params.clientLng).toFixed(1)
      );
      if (Number.isFinite(radiusKm) && radiusKm > 0 && distanceKm > radiusKm) {
        continue;
      }
    }

    candidates.push({
      trainerId,
      trainerName: String(t.displayName || t.fullName || 'Coach'),
      trainerPhotoUrl: typeof t.photoUrl === 'string' ? t.photoUrl : null,
      distanceKm,
    });
  }

  if (candidates.length === 0) return [];

  const userRefs = candidates.map((c) => db.collection('users').doc(c.trainerId));
  const userSnaps = await db.getAll(...userRefs);

  return candidates.map((c, idx) => {
    const userData = userSnaps[idx]?.exists ? userSnaps[idx].data() || {} : {};
    return {
      ...c,
      trainerName:
        c.trainerName !== 'Coach'
          ? c.trainerName
          : String(userData.displayName || 'Coach'),
      fcmTokens: extractTokens(userData),
    };
  });
}

async function sendInstantAlertMulticast(
  tokens: string[],
  payload: {
    bookingId: string;
    area: string;
    city: string;
    goal: string;
    priceRupees: number;
    distanceKm: number | null;
    expiresAtIso: string;
    sirenExpiresAtIso: string;
  }
): Promise<void> {
  if (tokens.length === 0) return;

  const uniqueTokens = Array.from(new Set(tokens));
  const title = `INSTANT BOOKING • ₹${payload.priceRupees}`;
  const locationText = [payload.area, payload.city].filter(Boolean).join(', ');
  const body = `${payload.goal} in ${locationText} • Starts within 60 min`;

  // FCM multicast accepts max 500 tokens per call
  for (let i = 0; i < uniqueTokens.length; i += 500) {
    const chunk = uniqueTokens.slice(i, i + 500);
    try {
      await admin.messaging().sendEachForMulticast({
        tokens: chunk,
        notification: { title, body },
        data: {
          type: 'INSTANT_BOOKING_ALERT',
          bookingId: payload.bookingId,
          area: payload.area,
          city: payload.city,
          goal: payload.goal,
          priceRupees: String(payload.priceRupees),
          distanceKm: payload.distanceKm !== null ? String(payload.distanceKm) : '',
          expiresAtIso: payload.expiresAtIso,
          sirenExpiresAtIso: payload.sirenExpiresAtIso,
        },
        android: {
          priority: 'high',
          ttl: 120 * 1000,
          notification: {
            channelId: 'instant_booking_siren',
            sound: 'instant_booking_siren',
            priority: 'max',
            visibility: 'public',
            tag: `instant_${payload.bookingId}`,
          },
        },
        apns: {
          headers: { 'apns-priority': '10' },
          payload: {
            aps: {
              sound: 'instant_booking_siren.wav',
              interruptionLevel: 'time-sensitive',
              contentAvailable: true,
            },
          },
        },
      });
    } catch (err) {
      console.error('Instant booking FCM multicast notice:', err);
    }
  }
}

async function sendInstantCancelMulticast(
  db: admin.firestore.Firestore,
  trainerIds: string[],
  bookingId: string
): Promise<void> {
  if (trainerIds.length === 0) return;
  try {
    const refs = trainerIds.map((id) => db.collection('users').doc(id));
    const snaps = await db.getAll(...refs);
    const tokens = snaps.flatMap((s) => (s.exists ? extractTokens(s.data() || {}) : []));
    const uniqueTokens = Array.from(new Set(tokens));
    for (let i = 0; i < uniqueTokens.length; i += 500) {
      await admin.messaging().sendEachForMulticast({
        tokens: uniqueTokens.slice(i, i + 500),
        data: {
          type: 'INSTANT_BOOKING_CANCELLED',
          bookingId,
        },
        android: { priority: 'high', ttl: 60 * 1000 },
      });
    }
  } catch (err) {
    console.error('Instant booking cancel FCM notice:', err);
  }
}

async function issueInstantAutoRefund(
  db: admin.firestore.Firestore,
  params: {
    bookingId: string;
    paymentDocId: string;
    clientId: string;
    gatewayPaymentId: string;
    amountRupees: number;
    currency: string;
    reason: string;
  }
): Promise<{ status: string; refundDocId: string; gatewayRefundId: string | null }> {
  const refundRef = db.collection('refunds').doc();
  const amountPaise = Math.round(params.amountRupees * 100);
  let status = 'PENDING_MANUAL';
  let gatewayRefundId: string | null = null;
  let errorNote: string | null = null;

  try {
    const razorpay = getRazorpayClient();
    const refund = await razorpay.payments.refund(params.gatewayPaymentId, {
      amount: amountPaise,
      notes: {
        bookingId: params.bookingId,
        paymentDocId: params.paymentDocId,
        reason: params.reason,
      },
    });
    gatewayRefundId = refund.id;
    status = 'PROCESSED';
  } catch (err: any) {
    errorNote = String(err?.error?.description || err?.message || 'Auto-refund queued for review');
    status = 'PENDING_MANUAL';
    console.error('Instant booking auto-refund fallback:', errorNote);
  }

  await refundRef.set({
    id: refundRef.id,
    bookingId: params.bookingId,
    paymentDocId: params.paymentDocId,
    clientId: params.clientId,
    trainerId: null,
    amount: params.amountRupees,
    amountPaise,
    currency: params.currency,
    reason: params.reason,
    gatewayRefundId,
    status,
    errorNote,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  if (params.paymentDocId) {
    await db
      .collection('payments')
      .doc(params.paymentDocId)
      .set(
        {
          refundStatus: status,
          refundDocId: refundRef.id,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
  }

  return { status, refundDocId: refundRef.id, gatewayRefundId };
}

export async function expireAndRefundInstantBooking(
  db: admin.firestore.Firestore,
  bookingId: string,
  targetStatus: 'EXPIRED' | 'CANCELLED_BY_CLIENT'
): Promise<{ status: string; refundStatus: string | null }> {
  let notifiedTrainerIds: string[] = [];
  let refundParams: {
    paymentDocId: string;
    clientId: string;
    gatewayPaymentId: string;
    amountRupees: number;
    currency: string;
  } | null = null;

  const transitioned = await db.runTransaction(async (tx) => {
    const bookingRef = db.collection('bookings').doc(bookingId);
    const snap = await tx.get(bookingRef);
    if (!snap.exists) return false;
    const b = snap.data() || {};
    if (b.flowType !== 'INSTANT' || b.status !== 'SEARCHING_TRAINER') {
      return false;
    }

    const reqSnap = await tx.get(
      db.collection('booking_requests').where('bookingId', '==', bookingId)
    );
    notifiedTrainerIds = reqSnap.docs.map((d) => String(d.data().trainerId || '')).filter(Boolean);

    tx.update(bookingRef, {
      status: targetStatus,
      refundStatus: 'INITIATED',
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    const reqStatus = targetStatus === 'EXPIRED' ? 'EXPIRED' : 'CANCELLED';
    for (const rDoc of reqSnap.docs) {
      if (rDoc.data().status === 'PENDING') {
        tx.update(rDoc.ref, {
          status: reqStatus,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
    }

    if (b.paymentId && b.paymentDocId) {
      refundParams = {
        paymentDocId: String(b.paymentDocId),
        clientId: String(b.clientId || ''),
        gatewayPaymentId: String(b.paymentId),
        amountRupees: Number(b.totalPrice || 0),
        currency: String(b.currency || 'INR'),
      };
    }

    return true;
  });

  if (!transitioned) {
    const current = await db.collection('bookings').doc(bookingId).get();
    return {
      status: String(current.data()?.status || 'UNKNOWN'),
      refundStatus: (current.data()?.refundStatus as string | null) ?? null,
    };
  }

  let refundStatus: string | null = null;
  if (refundParams) {
    const rp = refundParams as {
      paymentDocId: string;
      clientId: string;
      gatewayPaymentId: string;
      amountRupees: number;
      currency: string;
    };
    const refundResult = await issueInstantAutoRefund(db, {
      bookingId,
      ...rp,
      reason:
        targetStatus === 'EXPIRED'
          ? 'No trainer accepted the instant booking within 2 minutes.'
          : 'Client cancelled instant booking before trainer assignment.',
    });
    refundStatus = refundResult.status;

    await db.collection('bookings').doc(bookingId).set(
      {
        refundStatus,
        refundDocId: refundResult.refundDocId,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

    await writeNotificationAsync(db, {
      userId: rp.clientId,
      title:
        targetStatus === 'EXPIRED'
          ? 'No trainer available right now'
          : 'Instant Booking Cancelled',
      body:
        refundStatus === 'PROCESSED'
          ? `Your ₹${rp.amountRupees} payment has been auto-refunded.`
          : `Your ₹${rp.amountRupees} refund has been initiated and queued for processing.`,
      type: 'INSTANT_BOOKING_REFUND',
      data: { bookingId, refundStatus },
    });
  }

  await sendInstantCancelMulticast(db, notifiedTrainerIds, bookingId);
  return { status: targetStatus, refundStatus };
}

/**
 * 1. Create upfront Razorpay order for an Instant Booking using authoritative config pricing.
 */
export function createInstantBookingOrderHandler(db: admin.firestore.Firestore) {
  return onCall(
    { secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET] },
    async (request) => {
      if (!request.auth) {
        throw new HttpsError('unauthenticated', 'Please sign in to book instantly.');
      }
      await assertNotSuspended(db, request.auth.uid, request.auth.token);

      const clientId = request.auth.uid;
      const { addressId, goal, notes } = request.data || {};
      const cleanAddressId = typeof addressId === 'string' ? addressId.trim() : '';
      const cleanGoal = typeof goal === 'string' ? goal.trim() : '';
      const cleanNotes = typeof notes === 'string' ? notes.trim().slice(0, 300) : '';

      if (!cleanAddressId) {
        throw new HttpsError('invalid-argument', 'Please select a saved Workout Location.');
      }
      if (!cleanGoal) {
        throw new HttpsError('invalid-argument', 'Please select a workout goal.');
      }

      const directAddrSnap = await db
        .collection('users')
        .doc(clientId)
        .collection('addresses')
        .doc(cleanAddressId)
        .get();
      let addr: admin.firestore.DocumentData | undefined = directAddrSnap.exists
        ? directAddrSnap.data()
        : undefined;
      if (!addr) {
        const settingsSnap = await db
          .collection('users')
          .doc(clientId)
          .collection('settings')
          .doc('addresses')
          .get();
        const items = settingsSnap.data()?.items as
          | Record<string, admin.firestore.DocumentData>
          | undefined;
        addr = items?.[cleanAddressId];
      }
      if (!addr) {
        throw new HttpsError('not-found', 'Selected Workout Location was not found.');
      }
      const area = String(addr.area || '').trim();
      const city = String(addr.city || '').trim();
      if (!area || !city) {
        throw new HttpsError(
          'failed-precondition',
          'Your saved Workout Location must include area and city.'
        );
      }

      const config = await getInstantBookingConfig(db);
      const amountPaise = Math.round(config.priceRupees * 100);
      const paymentDocRef = db.collection('payments').doc();
      const receiptNumber = `TZI-${Date.now()}-${paymentDocRef.id.slice(0, 6).toUpperCase()}`;

      const razorpay = getRazorpayClient();
      const order = await razorpay.orders.create({
        amount: amountPaise,
        currency: config.currency,
        receipt: receiptNumber,
        notes: {
          flowType: 'INSTANT',
          clientId,
          addressId: cleanAddressId,
          paymentDocId: paymentDocRef.id,
        },
      });

      await paymentDocRef.set({
        id: paymentDocRef.id,
        flowType: 'INSTANT',
        clientId,
        trainerId: null,
        addressId: cleanAddressId,
        goal: cleanGoal,
        notes: cleanNotes,
        area,
        city,
        amount: config.priceRupees,
        amountPaise,
        currency: config.currency,
        sessionsCount: 1,
        gateway: 'RAZORPAY',
        gatewayOrderId: order.id,
        receiptNumber,
        status: 'INITIATED',
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      return {
        success: true,
        orderId: order.id,
        amount: amountPaise,
        currency: config.currency,
        keyId: RAZORPAY_KEY_ID.value(),
        paymentDocId: paymentDocRef.id,
        receiptNumber,
        priceRupees: config.priceRupees,
        expirySeconds: config.expirySeconds,
        sirenDurationSeconds: config.sirenDurationSeconds,
        sessionDurationMinutes: config.sessionDurationMinutes,
        area,
        city,
      };
    }
  );
}

/**
 * 2. Verify upfront Razorpay signature & broadcast siren alert to eligible trainers.
 *    Strict privacy: only `area` and `city` are broadcast before a trainer accepts.
 */
export function createVerifyAndBroadcastInstantBookingHandler(
  db: admin.firestore.Firestore
) {
  return onCall(
    { secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET] },
    async (request) => {
      if (!request.auth) {
        throw new HttpsError('unauthenticated', 'Please sign in to verify payment.');
      }
      await assertNotSuspended(db, request.auth.uid, request.auth.token);

      const {
        paymentDocId,
        razorpayOrderId,
        razorpayPaymentId,
        razorpaySignature,
        paymentMethod,
      } = request.data || {};

      if (!paymentDocId || !razorpayOrderId || !razorpayPaymentId || !razorpaySignature) {
        throw new HttpsError('invalid-argument', 'Missing payment verification fields.');
      }

      const paymentRef = db.collection('payments').doc(String(paymentDocId));
      const paymentSnap = await paymentRef.get();
      if (!paymentSnap.exists) {
        throw new HttpsError('not-found', 'Payment record not found.');
      }

      const payment = paymentSnap.data() || {};
      if (payment.clientId !== request.auth.uid) {
        throw new HttpsError('permission-denied', 'Unauthorized payment verification.');
      }
      if (payment.gatewayOrderId !== razorpayOrderId) {
        throw new HttpsError('permission-denied', 'Order ID mismatch.');
      }

      // Idempotency guard
      if (payment.status === 'CAPTURED' && payment.bookingId) {
        return {
          success: true,
          alreadyBroadcast: true,
          bookingId: String(payment.bookingId),
        };
      }

      const expected = crypto
        .createHmac('sha256', RAZORPAY_KEY_SECRET.value())
        .update(`${razorpayOrderId}|${razorpayPaymentId}`)
        .digest('hex');

      if (!timingSafeHexEqual(expected, String(razorpaySignature))) {
        await paymentRef.update({
          status: 'FAILED',
          errorMessage: 'Razorpay signature verification failed.',
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        throw new HttpsError('permission-denied', 'Invalid payment signature.');
      }

      const clientId = String(payment.clientId);
      const addressId = String(payment.addressId || '');
      const goal = String(payment.goal || 'Personal Training');
      const notes = String(payment.notes || '');
      const config = await getInstantBookingConfig(db);

      const [clientUserSnap, addressSnap, settingsAddrSnap] = await Promise.all([
        db.collection('users').doc(clientId).get(),
        db.collection('users').doc(clientId).collection('addresses').doc(addressId).get(),
        db.collection('users').doc(clientId).collection('settings').doc('addresses').get(),
      ]);

      const clientData = clientUserSnap.data() || {};
      const settingsItems = settingsAddrSnap.data()?.items as
        | Record<string, admin.firestore.DocumentData>
        | undefined;
      const addrData = (addressSnap.exists ? addressSnap.data() : settingsItems?.[addressId]) || {};
      const area = String(addrData.area || payment.area || '').trim();
      const city = String(addrData.city || payment.city || '').trim();
      const label = String(addrData.label || 'Home').trim();
      const geo = addrData.location as admin.firestore.GeoPoint | undefined;
      const clientLat = geo ? geo.latitude : null;
      const clientLng = geo ? geo.longitude : null;
      const clientGender = typeof clientData.gender === 'string' ? clientData.gender : null;
      const clientName = String(clientData.displayName || 'TRAIN Z Athlete');
      const clientFirstName = clientName.split(' ')[0] || 'Athlete';

      const eligible = await findEligibleInstantTrainers(db, {
        clientGender,
        clientCity: city,
        clientLat,
        clientLng,
      });

      const bookingRef = db.collection('bookings').doc();
      const nowMs = Date.now();
      const expiresAt = new Date(nowMs + config.expirySeconds * 1000);
      const sirenExpiresAt = new Date(nowMs + config.sirenDurationSeconds * 1000);
      const startWindowEnd = new Date(nowMs + 60 * 60 * 1000);
      const feeSplit = computeFeeSplit(config.priceRupees, config.platformFeePercent);

      const batch = db.batch();
      batch.update(paymentRef, {
        status: 'CAPTURED',
        bookingId: bookingRef.id,
        gatewayPaymentId: String(razorpayPaymentId),
        gatewaySignature: String(razorpaySignature),
        paymentMethod: typeof paymentMethod === 'string' ? paymentMethod : 'ONLINE',
        paidAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      const initialStatus = eligible.length > 0 ? 'SEARCHING_TRAINER' : 'NO_TRAINER_FOUND';
      batch.set(bookingRef, {
        id: bookingRef.id,
        flowType: 'INSTANT',
        status: initialStatus,
        paymentStatus: 'PAID',
        paymentDocId: paymentRef.id,
        paymentId: String(razorpayPaymentId),
        clientId,
        clientName,
        clientPhone: String(clientData.phoneNumber || ''),
        clientPhotoUrl: clientData.photoUrl || null,
        clientGender: clientGender || 'MALE',
        trainerId: '',
        trainerName: null,
        trainerPhotoUrl: null,
        trainerGender: clientGender || 'MALE',
        goal,
        workoutType: goal,
        notes,
        sessionDate: admin.firestore.Timestamp.fromDate(new Date(nowMs)),
        startTime: 'NOW (within 60 min)',
        endTime: `${config.sessionDurationMinutes} min`,
        expectedStartBy: admin.firestore.Timestamp.fromDate(startWindowEnd),
        totalPrice: config.priceRupees,
        packagePrice: config.priceRupees,
        platformFeeAmount: feeSplit.platformFeeAmount,
        trainerPayoutAmount: feeSplit.trainerPayoutAmount,
        currency: config.currency,
        sessionsCount: 1,
        totalSessions: 1,
        sessionDurationMinutes: config.sessionDurationMinutes,
        // Pre-acceptance privacy: ONLY area and city are stored publicly on booking/requests.
        workoutLocation: {
          addressId,
          label,
          area,
          city,
          isExactShared: false,
        },
        meetingLocation: [area, city].filter(Boolean).join(', '),
        notifiedTrainerIds: eligible.map((t) => t.trainerId),
        notifiedCount: eligible.length,
        expiresAt: admin.firestore.Timestamp.fromDate(expiresAt),
        sirenExpiresAt: admin.firestore.Timestamp.fromDate(sirenExpiresAt),
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      for (const t of eligible) {
        const reqRef = db
          .collection('booking_requests')
          .doc(`${bookingRef.id}_${t.trainerId}`);
        batch.set(reqRef, {
          id: reqRef.id,
          flowType: 'INSTANT',
          bookingId: bookingRef.id,
          clientId,
          clientFirstName,
          trainerId: t.trainerId,
          status: 'PENDING',
          goal,
          area,
          city,
          priceRupees: config.priceRupees,
          trainerPayoutAmount: feeSplit.trainerPayoutAmount,
          currency: config.currency,
          distanceKm: t.distanceKm,
          sessionDurationMinutes: config.sessionDurationMinutes,
          notes,
          expiresAt: admin.firestore.Timestamp.fromDate(expiresAt),
          sirenExpiresAt: admin.firestore.Timestamp.fromDate(sirenExpiresAt),
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }

      await batch.commit();

      if (eligible.length === 0) {
        const refund = await issueInstantAutoRefund(db, {
          bookingId: bookingRef.id,
          paymentDocId: paymentRef.id,
          clientId,
          gatewayPaymentId: String(razorpayPaymentId),
          amountRupees: config.priceRupees,
          currency: config.currency,
          reason: 'No eligible trainers available in your city right now.',
        });
        await bookingRef.set(
          {
            refundStatus: refund.status,
            refundDocId: refund.refundDocId,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
        return {
          success: true,
          bookingId: bookingRef.id,
          status: 'NO_TRAINER_FOUND',
          notifiedCount: 0,
          refundStatus: refund.status,
        };
      }

      const allTokens = eligible.flatMap((t) => t.fcmTokens);
      await sendInstantAlertMulticast(allTokens, {
        bookingId: bookingRef.id,
        area,
        city,
        goal,
        priceRupees: config.priceRupees,
        distanceKm: null,
        expiresAtIso: expiresAt.toISOString(),
        sirenExpiresAtIso: sirenExpiresAt.toISOString(),
      });

      return {
        success: true,
        bookingId: bookingRef.id,
        status: 'SEARCHING_TRAINER',
        notifiedCount: eligible.length,
        expiresAtIso: expiresAt.toISOString(),
        sirenExpiresAtIso: sirenExpiresAt.toISOString(),
      };
    }
  );
}

/**
 * 3. First-trainer-to-accept atomically wins the paid Instant Booking and receives exact address.
 */
export function createRespondToInstantBookingHandler(db: admin.firestore.Firestore) {
  return onCall(async (request) => {
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Please sign in to respond.');
    }
    await assertNotSuspended(db, request.auth.uid, request.auth.token);

    const trainerId = request.auth.uid;
    const { bookingId, action } = request.data || {};
    const cleanBookingId = typeof bookingId === 'string' ? bookingId.trim() : '';
    const cleanAction = String(action || '').trim().toUpperCase();

    if (!cleanBookingId || (cleanAction !== 'ACCEPT' && cleanAction !== 'DECLINE')) {
      throw new HttpsError('invalid-argument', 'bookingId and ACCEPT/DECLINE action required.');
    }

    const reqRef = db.collection('booking_requests').doc(`${cleanBookingId}_${trainerId}`);

    if (cleanAction === 'DECLINE') {
      const reqSnap = await reqRef.get();
      if (reqSnap.exists && reqSnap.data()?.status === 'PENDING') {
        await reqRef.update({
          status: 'DECLINED',
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
      return { success: true, status: 'DECLINED' };
    }

    let otherTrainerIds: string[] = [];
    let clientId = '';
    let trainerName = 'Coach';

    await db.runTransaction(async (tx) => {
      const bookingRef = db.collection('bookings').doc(cleanBookingId);
      const [bookingSnap, reqSnap, trainerProfileSnap, allReqsSnap] = await Promise.all([
        tx.get(bookingRef),
        tx.get(reqRef),
        tx.get(db.collection('trainer_profiles').doc(trainerId)),
        tx.get(db.collection('booking_requests').where('bookingId', '==', cleanBookingId)),
      ]);

      if (!bookingSnap.exists) {
        throw new HttpsError('not-found', 'Instant booking not found.');
      }
      const booking = bookingSnap.data() || {};
      if (booking.flowType !== 'INSTANT') {
        throw new HttpsError('failed-precondition', 'Not an instant booking.');
      }
      if (!reqSnap.exists) {
        throw new HttpsError('permission-denied', 'You were not invited to this request.');
      }
      const reqData = reqSnap.data() || {};
      if (reqData.status !== 'PENDING') {
        throw new HttpsError(
          'failed-precondition',
          'This instant booking is no longer available.'
        );
      }

      const expiresMs = booking.expiresAt?.toMillis ? booking.expiresAt.toMillis() : 0;
      if (expiresMs > 0 && expiresMs <= Date.now()) {
        throw new HttpsError('deadline-exceeded', 'This instant booking has expired.');
      }

      if (booking.status !== 'SEARCHING_TRAINER') {
        throw new HttpsError(
          'already-exists',
          'Another trainer has already accepted this booking.'
        );
      }

      const tProfile = trainerProfileSnap.data() || {};
      trainerName = String(tProfile.displayName || tProfile.fullName || 'Coach');
      const trainerPhotoUrl = (tProfile.photoUrl || null) as string | null;
      clientId = String(booking.clientId || '');

      tx.update(bookingRef, {
        status: 'CONFIRMED',
        trainerId,
        trainerName,
        trainerPhotoUrl,
        acceptedAt: admin.firestore.FieldValue.serverTimestamp(),
        confirmedAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      tx.update(reqRef, {
        status: 'ACCEPTED',
        respondedAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      otherTrainerIds = [];
      for (const d of allReqsSnap.docs) {
        if (d.id !== reqRef.id && d.data().status === 'PENDING') {
          tx.update(d.ref, {
            status: 'TAKEN_BY_OTHER',
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          const oid = String(d.data().trainerId || '');
          if (oid) otherTrainerIds.push(oid);
        }
      }
    });

    // Reveal exact workout address strictly now that booking is paid AND assigned.
    await revealWorkoutLocationAfterPayment(db, cleanBookingId);

    if (clientId) {
      await writeNotificationAsync(db, {
        userId: clientId,
        title: `${trainerName} accepted your Instant Booking!`,
        body: 'Your coach is assigned and will arrive within ~60 minutes.',
        type: 'INSTANT_BOOKING_ASSIGNED',
        data: { bookingId: cleanBookingId, trainerId },
      });
    }

    await sendInstantCancelMulticast(db, otherTrainerIds, cleanBookingId);

    return {
      success: true,
      status: 'ACCEPTED',
      bookingId: cleanBookingId,
    };
  });
}

/**
 * 4. Cancel or finalize expiry for an Instant Booking (called by client UI or timeout check).
 */
export function createCancelOrExpireInstantBookingHandler(db: admin.firestore.Firestore) {
  return onCall(
    { secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET] },
    async (request) => {
      if (!request.auth) {
        throw new HttpsError('unauthenticated', 'Please sign in.');
      }
      await assertNotSuspended(db, request.auth.uid, request.auth.token);

      const { bookingId, reason } = request.data || {};
      const cleanBookingId = typeof bookingId === 'string' ? bookingId.trim() : '';
      if (!cleanBookingId) {
        throw new HttpsError('invalid-argument', 'bookingId is required.');
      }

      const snap = await db.collection('bookings').doc(cleanBookingId).get();
      if (!snap.exists) {
        throw new HttpsError('not-found', 'Booking not found.');
      }
      const b = snap.data() || {};
      if (b.flowType !== 'INSTANT') {
        throw new HttpsError('failed-precondition', 'Not an instant booking.');
      }

      const isExpireCheck = String(reason || '').toUpperCase() === 'EXPIRED';
      if (!isExpireCheck && b.clientId !== request.auth.uid) {
        throw new HttpsError('permission-denied', 'Only the booking owner can cancel.');
      }

      if (isExpireCheck) {
        const expiresMs = b.expiresAt?.toMillis ? b.expiresAt.toMillis() : 0;
        if (expiresMs > Date.now()) {
          return { success: true, status: String(b.status || 'SEARCHING_TRAINER') };
        }
      }

      const result = await expireAndRefundInstantBooking(
        db,
        cleanBookingId,
        isExpireCheck ? 'EXPIRED' : 'CANCELLED_BY_CLIENT'
      );
      return { success: true, ...result };
    }
  );
}

/**
 * 5. Background scheduler: every 1 minute, expire any unpaid-unassigned Instant Bookings
 *    past their 2-minute window and trigger auto-refunds.
 */
export function createExpireInstantBookingsScheduler(db: admin.firestore.Firestore) {
  return onSchedule(
    {
      schedule: 'every 1 minutes',
      secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
    },
    async () => {
      const now = admin.firestore.Timestamp.now();
      const snap = await db
        .collection('bookings')
        .where('flowType', '==', 'INSTANT')
        .where('status', '==', 'SEARCHING_TRAINER')
        .where('expiresAt', '<=', now)
        .limit(50)
        .get();

      for (const doc of snap.docs) {
        await expireAndRefundInstantBooking(db, doc.id, 'EXPIRED');
      }
    }
  );
}
