import { logSecurityEvent } from '../lib/abuse.js';
import { verifyAppCheckRequest } from '../lib/app-check.js';
import { getAuth, getDb, getFirebaseAdmin } from '../lib/firebase.js';
import {
  enforceHttps,
  handlePreflight,
  InvalidBodyError,
  parseJsonBody,
  PayloadTooLargeError,
  sendJson,
  validateAllowedKeys,
} from '../lib/http.js';

const ALLOWED_KEYS = [
  'type',
  'bookingId',
  'conversationId',
  'messageText',
  'senderName',
  'trainerId',
  'status',
  'reason',
];
const BROADCAST_COLLECTION = 'fixed_broadcasts';
const ALLOWED_TYPES = new Set([
  'BOOKING_CREATED',
  'BOOKING_ACCEPTED',
  'CHAT_MESSAGE',
  'TRAINER_STATUS',
]);

function extractTokens(userData = {}) {
  const out = new Set();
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

function normalizeCity(val) {
  return String(val || '')
    .trim()
    .toLowerCase()
    .replace(/\bcity\b/g, '')
    .replace(/\s+/g, ' ')
    .trim();
}

function citiesMatch(a, b) {
  const na = normalizeCity(a);
  const nb = normalizeCity(b);
  if (!na || !nb) return true; // Don't drop when either side hasn't set city
  return na === nb || na.includes(nb) || nb.includes(na);
}

function acceptsClientGender(trainerData, clientGender) {
  const cg = String(clientGender || '').trim().toUpperCase();
  if (!cg) return true;
  const pref = String(trainerData.trainsGenderPreference || '').trim().toUpperCase();
  if (pref === 'ANYONE') return true;
  if (pref === 'MEN') return cg === 'MALE';
  if (pref === 'WOMEN') return cg === 'FEMALE';
  const tg = String(trainerData.gender || '').trim().toUpperCase();
  if (!tg) return true;
  return tg === cg;
}

async function sendMulticast(messaging, tokens, messageBuilder) {
  if (!tokens.length) return { sent: 0, failed: 0 };
  let sent = 0;
  let failed = 0;
  const unique = Array.from(new Set(tokens));
  for (let i = 0; i < unique.length; i += 500) {
    const chunk = unique.slice(i, i + 500);
    try {
      const res = await messaging.sendEachForMulticast(messageBuilder(chunk));
      sent += res?.successCount || 0;
      failed += res?.failureCount || 0;
    } catch {
      failed += chunk.length;
    }
  }
  return { sent, failed };
}

/**
 * Verifies the caller's Firebase Auth ID token from `Authorization: Bearer <token>`.
 */
async function verifyBearerUser(req, auth) {
  const header = String(req.headers?.authorization || req.headers?.Authorization || '').trim();
  if (!header.startsWith('Bearer ')) return null;
  const idToken = header.slice(7).trim();
  if (!idToken) return null;
  try {
    return await auth.verifyIdToken(idToken);
  } catch {
    return null;
  }
}

export default async function handler(req, res) {
  if (handlePreflight(req, res)) return;
  if (!enforceHttps(req, res)) return;

  if (req.method !== 'POST') {
    return sendJson(res, 405, { ok: false, error: 'Method not allowed. Use POST.' });
  }

  // App Check verification
  const appCheck = await verifyAppCheckRequest(req);
  if (!appCheck.ok) {
    logSecurityEvent('app_check_rejected', {
      endpoint: 'notify-booking',
      code: appCheck.code,
    });
    return sendJson(res, appCheck.statusCode, {
      ok: false,
      code: appCheck.code,
      error: appCheck.error,
    });
  }

  let body;
  try {
    body = await parseJsonBody(req);
  } catch (err) {
    if (err instanceof PayloadTooLargeError || err instanceof InvalidBodyError) {
      return sendJson(res, err.statusCode, { ok: false, code: err.code, error: err.message });
    }
    return sendJson(res, 400, { ok: false, error: 'Invalid request body.' });
  }

  const keyCheck = validateAllowedKeys(body, ALLOWED_KEYS);
  if (!keyCheck.ok) {
    return sendJson(res, 400, { ok: false, code: 'invalid_fields', error: keyCheck.error });
  }

  const type = String(body.type || '').trim().toUpperCase();
  if (!ALLOWED_TYPES.has(type)) {
    return sendJson(res, 400, {
      ok: false,
      code: 'invalid_request',
      error: 'Valid notification type is required.',
    });
  }

  const bookingId = String(body.bookingId || '').trim();
  if ((type === 'BOOKING_CREATED' || type === 'BOOKING_ACCEPTED') && !bookingId) {
    return sendJson(res, 400, {
      ok: false,
      code: 'invalid_request',
      error: 'Valid type and bookingId are required.',
    });
  }

  try {
    const auth = await getAuth();
    const caller = await verifyBearerUser(req, auth);
    if (!caller?.uid) {
      return sendJson(res, 401, {
        ok: false,
        code: 'unauthenticated',
        error: 'Authentication required.',
      });
    }

    const db = await getDb();
    const app = await getFirebaseAdmin();
    const messaging = app.messaging();

    // ── CHAT_MESSAGE: notify the other participant in a conversation ──
    if (type === 'CHAT_MESSAGE') {
      const conversationId = String(body.conversationId || '').trim();
      if (!conversationId) {
        return sendJson(res, 400, {
          ok: false,
          code: 'invalid_request',
          error: 'conversationId is required.',
        });
      }
      const convSnap = await db.collection('conversations').doc(conversationId).get();
      if (!convSnap.exists) {
        return sendJson(res, 404, {
          ok: false,
          code: 'conversation_not_found',
          error: 'Conversation not found.',
        });
      }
      const conv = convSnap.data() || {};
      const isClientSender = conv.clientId === caller.uid;
      const isTrainerSender = conv.trainerId === caller.uid;
      if (!isClientSender && !isTrainerSender) {
        return sendJson(res, 403, { ok: false, code: 'forbidden', error: 'Not authorized.' });
      }
      const recipientId = String(isClientSender ? conv.trainerId : conv.clientId || '').trim();
      if (!recipientId) {
        return sendJson(res, 200, { ok: true, sent: 0 });
      }
      const recipientSnap = await db.collection('users').doc(recipientId).get();
      const recipientTokens = recipientSnap.exists ? extractTokens(recipientSnap.data() || {}) : [];
      const fallbackName = isClientSender ? conv.clientName || 'Client' : conv.trainerName || 'Coach';
      const senderName = String(body.senderName || fallbackName).trim() || 'TRAIN Z';
      const messageText = String(body.messageText || conv.lastMessage || 'Sent you a message')
        .trim()
        .slice(0, 240);

      const stats = await sendMulticast(messaging, recipientTokens, (chunk) => ({
        tokens: chunk,
        notification: {
          title: `${senderName} • TRAIN Z`,
          body: messageText,
        },
        data: {
          type: 'CHAT_MESSAGE',
          conversationId,
          senderId: caller.uid,
          senderName,
          messageText,
          clientId: String(conv.clientId || ''),
          trainerId: String(conv.trainerId || ''),
          clientName: String(conv.clientName || ''),
          trainerName: String(conv.trainerName || ''),
        },
        android: {
          priority: 'high',
          notification: {
            channelId: 'trainz_updates',
            priority: 'max',
            visibility: 'public',
            tag: `chat_${conversationId}`,
          },
        },
        apns: {
          headers: { 'apns-priority': '10' },
          payload: {
            aps: {
              sound: 'default',
              interruptionLevel: 'time-sensitive',
            },
          },
        },
      }));
      return sendJson(res, 200, { ok: true, ...stats });
    }

    // ── TRAINER_STATUS: notify trainer when Admin approves/rejects/requests changes/suspends ──
    if (type === 'TRAINER_STATUS') {
      const isAdmin = caller.role === 'ADMIN' || caller.admin === true;
      if (!isAdmin) {
        return sendJson(res, 403, { ok: false, code: 'forbidden', error: 'Admin access required.' });
      }
      const trainerId = String(body.trainerId || '').trim();
      const status = String(body.status || '').trim().toUpperCase();
      const reason = String(body.reason || '').trim().slice(0, 240);
      if (!trainerId || !status) {
        return sendJson(res, 400, {
          ok: false,
          code: 'invalid_request',
          error: 'trainerId and status are required.',
        });
      }

      const statusMeta = {
        APPROVED: {
          notifType: 'TRAINER_APPROVED',
          title: 'Welcome to TRAIN Z • Approved',
          body: 'Your profile is verified and live. Switch ON DUTY anytime to receive fixed-plan bookings nearby.',
        },
        REJECTED: {
          notifType: 'TRAINER_REJECTED',
          title: 'Application Update • TRAIN Z',
          body: reason
            ? `We couldn't approve your application yet: ${reason}`
            : 'We couldn\'t approve your application at this time. Contact support for guidance.',
        },
        CHANGES_REQUESTED: {
          notifType: 'TRAINER_CHANGES_REQUESTED',
          title: 'One Quick Update Needed',
          body: reason
            ? `${reason} — update your profile to complete verification.`
            : 'Please update your trainer profile details so we can verify you right away.',
        },
        SUSPENDED: {
          notifType: 'TRAINER_SUSPENDED',
          title: 'Account Paused • TRAIN Z',
          body: reason
            ? `Your trainer account is temporarily paused: ${reason}`
            : 'Your trainer account is temporarily paused. Contact support for details.',
        },
        REACTIVATED: {
          notifType: 'TRAINER_REACTIVATED',
          title: 'You\'re Back Live • TRAIN Z',
          body: 'Your verified trainer account is active again. Switch ON DUTY to receive nearby bookings.',
        },
      }[status];

      if (!statusMeta) {
        return sendJson(res, 400, {
          ok: false,
          code: 'invalid_status',
          error: 'Unsupported trainer status.',
        });
      }

      const trainerSnap = await db.collection('users').doc(trainerId).get();
      const trainerTokens = trainerSnap.exists ? extractTokens(trainerSnap.data() || {}) : [];

      const stats = await sendMulticast(messaging, trainerTokens, (chunk) => ({
        tokens: chunk,
        notification: {
          title: statusMeta.title,
          body: statusMeta.body,
        },
        data: {
          type: statusMeta.notifType,
          trainerId,
          title: statusMeta.title,
          body: statusMeta.body,
          status,
        },
        android: {
          priority: 'high',
          notification: {
            channelId: 'trainz_updates',
            priority: 'max',
            visibility: 'public',
            tag: `trainer_status_${trainerId}`,
          },
        },
        apns: {
          headers: { 'apns-priority': '10' },
          payload: {
            aps: {
              sound: 'default',
              interruptionLevel: 'time-sensitive',
            },
          },
        },
      }));
      return sendJson(res, 200, { ok: true, ...stats });
    }

    const snap = await db.collection(BROADCAST_COLLECTION).doc(bookingId).get();
    if (!snap.exists) {
      return sendJson(res, 404, { ok: false, code: 'booking_not_found', error: 'Booking not found.' });
    }
    const booking = snap.data() || {};

    if (type === 'BOOKING_CREATED') {
      // Only the booking owner (client) may trigger trainer broadcast push
      if (booking.clientId !== caller.uid) {
        return sendJson(res, 403, { ok: false, code: 'forbidden', error: 'Not authorized.' });
      }
      if (String(booking.status || '').toUpperCase() !== 'PENDING') {
        return sendJson(res, 200, { ok: true, skipped: true, sent: 0 });
      }

      const trainersSnap = await db
        .collection('trainer_profiles')
        .where('verificationStatus', '==', 'APPROVED')
        .where('isActive', '==', true)
        .get();

      const candidateIds = [];
      for (const doc of trainersSnap.docs) {
        if (doc.id === booking.clientId) continue;
        const t = doc.data() || {};
        if (!acceptsClientGender(t, booking.clientGender)) continue;
        if (!citiesMatch(t.city || t.cityId || t.primaryCity, booking.city || booking.cityId)) {
          continue;
        }
        candidateIds.push(doc.id);
      }

      if (!candidateIds.length) {
        return sendJson(res, 200, { ok: true, sent: 0, matchedTrainers: 0 });
      }

      const userRefs = candidateIds.map((id) => db.collection('users').doc(id));
      const userSnaps = await db.getAll(...userRefs);
      const tokens = [];
      for (const uSnap of userSnaps) {
        if (!uSnap.exists) continue;
        const uData = uSnap.data() || {};
        // Respect the trainer's Ola/Uber-style ON DUTY toggle (default true if unset)
        if (uData.isOnDuty === false) continue;
        tokens.push(...extractTokens(uData));
      }

      const packageName = String(booking.packageName || 'Personal Training');
      const price = String(booking.packagePrice || '');
      const area = String(booking.area || booking.meetingLocation || 'Nearby');
      const city = String(booking.city || '');
      const locationLabel = [area, city].filter(Boolean).join(', ');

      const stats = await sendMulticast(messaging, tokens, (chunk) => ({
        tokens: chunk,
        notification: {
          title: price ? `New Booking • ₹${price}` : 'New Booking Request',
          body: `${packageName} • ${locationLabel} — Review details & accept to confirm.`,
        },
        data: {
          type: 'INSTANT_BOOKING_ALERT',
          bookingId,
          area,
          city,
          goal: packageName,
          priceRupees: price || '0',
        },
        android: {
          priority: 'high',
          ttl: 120 * 1000,
          notification: {
            channelId: 'instant_booking_siren',
            sound: 'instant_booking_siren',
            priority: 'max',
            visibility: 'public',
            tag: `instant_${bookingId}`,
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
      }));

      return sendJson(res, 200, {
        ok: true,
        matchedTrainers: candidateIds.length,
        ...stats,
      });
    }

    // BOOKING_ACCEPTED — notify the client even when their app is closed
    if (booking.trainerId !== caller.uid) {
      return sendJson(res, 403, { ok: false, code: 'forbidden', error: 'Not authorized.' });
    }
    const clientSnap = await db.collection('users').doc(String(booking.clientId || '')).get();
    const clientTokens = clientSnap.exists ? extractTokens(clientSnap.data() || {}) : [];
    const trainerName = String(booking.trainerName || 'Your coach');
    const packageName = String(booking.packageName || 'training');

    const stats = await sendMulticast(messaging, clientTokens, (chunk) => ({
      tokens: chunk,
      notification: {
        title: 'Coach Assigned • Booking Confirmed',
        body: `${trainerName} is confirmed for your ${packageName} plan. View photo, call & chat anytime. ₹0 upfront.`,
      },
      data: {
        type: 'BOOKING_CONFIRMED',
        bookingId,
        trainerId: String(booking.trainerId || ''),
        trainerName,
      },
      android: {
        priority: 'high',
        notification: {
          channelId: 'booking_confirmed_chime',
          sound: 'booking_confirmed_chime',
          priority: 'max',
          visibility: 'public',
          tag: `booking_confirmed_${bookingId}`,
        },
      },
      apns: {
        headers: { 'apns-priority': '10' },
        payload: {
          aps: {
            sound: 'booking_confirmed_chime.wav',
            interruptionLevel: 'time-sensitive',
          },
        },
      },
    }));

    return sendJson(res, 200, { ok: true, ...stats });
  } catch {
    logSecurityEvent('internal_error', { level: 'error', endpoint: 'notify-booking' });
    return sendJson(res, 500, {
      ok: false,
      error: 'Unable to send notification right now.',
    });
  }
}
