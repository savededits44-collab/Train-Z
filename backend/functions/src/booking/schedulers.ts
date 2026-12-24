import { onSchedule } from 'firebase-functions/v2/scheduler';
import * as admin from 'firebase-admin';
import {
  getBookingConfig,
  RequestedSessionSlot,
  writeNotification,
  writeNotificationAsync,
} from './config';
import { slotLockDocId } from './availability';
import { findMatchingTrainers } from './matching';
import { finalizeSessionCompletion } from './completion';

/**
 * Every 5 minutes: expire pending booking requests older than `requestExpiryMinutes` (default 2h),
 * release their soft-held slot_locks, and notify client with alternative trainer suggestions for direct requests.
 */
export function createExpirePendingBookingRequestsScheduler(
  db: admin.firestore.Firestore
) {
  return onSchedule('every 5 minutes', async () => {
    const now = admin.firestore.Timestamp.now();
    const expiredSnap = await db
      .collection('booking_requests')
      .where('status', '==', 'PENDING')
      .where('expiresAt', '<=', now)
      .limit(100)
      .get();

    if (expiredSnap.empty) return;

    const touchedBookingIds = new Set<string>();
    const batch = db.batch();

    for (const rDoc of expiredSnap.docs) {
      const rd = rDoc.data();
      batch.update(rDoc.ref, {
        status: 'EXPIRED',
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      touchedBookingIds.add(String(rd.bookingId));

      const slots: RequestedSessionSlot[] = Array.isArray(rd.dates) ? rd.dates : [];
      for (const s of slots) {
        const lockRef = db
          .collection('slot_locks')
          .doc(slotLockDocId(rd.trainerId, s.date, s.startTime));
        batch.delete(lockRef);
      }
    }

    await batch.commit();

    // Update parent bookings where no PENDING requests remain
    for (const bookingId of touchedBookingIds) {
      const bookingRef = db.collection('bookings').doc(bookingId);
      const bookingSnap = await bookingRef.get();
      if (!bookingSnap.exists) continue;
      const booking = bookingSnap.data()!;
      if (booking.status !== 'PENDING') continue;

      const remainingSnap = await db
        .collection('booking_requests')
        .where('bookingId', '==', bookingId)
        .where('status', '==', 'PENDING')
        .limit(1)
        .get();

      if (!remainingSnap.empty) continue;

      const sessionsSnap = await bookingRef.collection('sessions').get();
      const updBatch = db.batch();
      updBatch.update(bookingRef, {
        status: 'EXPIRED',
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      for (const sDoc of sessionsSnap.docs) {
        updBatch.update(sDoc.ref, {
          status: 'EXPIRED',
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
      await updBatch.commit();

      let suggestionText = '';
      let suggestedIds: string[] = [];
      try {
        const alts = await findMatchingTrainers(db, {
          clientGender: booking.clientGender || null,
          goal: booking.goal || '',
          slots: Array.isArray(booking.requestedSlots) ? booking.requestedSlots : [],
          minBudget: 0,
          maxBudget: 100000,
          cityId: booking.cityId || null,
          gymLat: booking.gymLat ?? null,
          gymLng: booking.gymLng ?? null,
          excludeTrainerIds: Array.isArray(booking.notifiedTrainerIds)
            ? booking.notifiedTrainerIds
            : [],
        });
        const top3 = alts.slice(0, 3);
        suggestedIds = top3.map((t) => t.trainerId);
        if (top3.length > 0) {
          suggestionText = ` Try: ${top3.map((t) => t.displayName).join(', ')}.`;
        }
      } catch {
        // Non-blocking suggestion lookup
      }

      await writeNotificationAsync(db, {
        userId: booking.clientId,
        title: 'Booking Request Expired',
        body: `Your request at ${booking.gymName} expired without a response. Your slots are free and you were not charged.${suggestionText}`,
        type: 'BOOKING_EXPIRED',
        data: {
          bookingId,
          suggestedTrainerIds: suggestedIds.join(','),
        },
      });
    }
  });
}

/**
 * Every 5 minutes: expire accepted bookings whose `paymentWindowMinutes` (default 30m) elapsed unpaid,
 * and release all soft-held slots.
 */
export function createExpireUnpaidAcceptedBookingsScheduler(
  db: admin.firestore.Firestore
) {
  return onSchedule('every 5 minutes', async () => {
    const now = admin.firestore.Timestamp.now();
    const expiredSnap = await db
      .collection('bookings')
      .where('status', '==', 'ACCEPTED_AWAITING_PAYMENT')
      .where('paymentDueAt', '<=', now)
      .limit(100)
      .get();

    if (expiredSnap.empty) return;

    for (const bDoc of expiredSnap.docs) {
      await db.runTransaction(async (tx) => {
        const fresh = await tx.get(bDoc.ref);
        if (!fresh.exists || fresh.data()?.status !== 'ACCEPTED_AWAITING_PAYMENT') return;
        const b = fresh.data()!;
        const sesSnap = await tx.get(bDoc.ref.collection('sessions'));
        const lockSnap = await tx.get(
          db.collection('slot_locks').where('bookingId', '==', bDoc.id)
        );

        tx.update(bDoc.ref, {
          status: 'EXPIRED',
          cancellationReason: 'Payment window expired',
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });

        for (const sDoc of sesSnap.docs) {
          tx.update(sDoc.ref, {
            status: 'EXPIRED',
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        }
        for (const lDoc of lockSnap.docs) {
          if (lDoc.data().status !== 'CONFIRMED') {
            tx.delete(lDoc.ref);
          }
        }

        writeNotification(
          db,
          {
            userId: b.clientId,
            title: 'Payment Window Expired',
            body: `Your booking with ${b.trainerName || 'your trainer'} at ${b.gymName} expired because payment wasn't completed in time.`,
            type: 'BOOKING_EXPIRED',
            data: { bookingId: bDoc.id },
          },
          tx
        );

        if (b.trainerId) {
          writeNotification(
            db,
            {
              userId: b.trainerId,
              title: 'Unpaid Hold Released',
              body: `${b.clientName} didn't complete payment in time. Your slots at ${b.gymName} are open again.`,
              type: 'BOOKING_EXPIRED',
              data: { bookingId: bDoc.id },
            },
            tx
          );
        }
      });
    }
  });
}

/**
 * Every 5 minutes: remind clients whose accepted booking payment deadline is approaching
 * (within `paymentReminderMinutesBefore`, default 10 minutes).
 */
export function createSendPaymentRemindersScheduler(
  db: admin.firestore.Firestore
) {
  return onSchedule('every 5 minutes', async () => {
    const config = await getBookingConfig(db);
    const nowMs = Date.now();
    const soonTs = admin.firestore.Timestamp.fromMillis(
      nowMs + config.paymentReminderMinutesBefore * 60 * 1000
    );

    const snap = await db
      .collection('bookings')
      .where('status', '==', 'ACCEPTED_AWAITING_PAYMENT')
      .where('paymentDueAt', '<=', soonTs)
      .limit(100)
      .get();

    if (snap.empty) return;

    for (const doc of snap.docs) {
      const b = doc.data();
      if (b.paymentReminderSent === true) continue;
      const dueMs = b.paymentDueAt?.toMillis ? b.paymentDueAt.toMillis() : 0;
      if (dueMs <= nowMs) continue;

      const minsLeft = Math.max(1, Math.ceil((dueMs - nowMs) / 60000));
      await doc.ref.update({
        paymentReminderSent: true,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      await writeNotificationAsync(db, {
        userId: b.clientId,
        title: `Pay in ${minsLeft} min to Keep Your Slot`,
        body: `Complete your ₹${b.totalPrice} payment for ${b.trainerName || 'your trainer'} at ${b.gymName} before the hold expires.`,
        type: 'PAYMENT_REMINDER',
        data: { bookingId: doc.id, minutesLeft: minsLeft },
      });
    }
  });
}

/**
 * Every hour: auto-confirm sessions marked complete by the trainer more than `autoConfirmHours` (default 24h) ago
 * and mark trainer earnings PAYABLE.
 */
export function createAutoConfirmSessionsScheduler(
  db: admin.firestore.Firestore
) {
  return onSchedule('every 1 hours', async () => {
    const now = admin.firestore.Timestamp.now();
    const snap = await db
      .collectionGroup('sessions')
      .where('status', '==', 'TRAINER_MARKED_COMPLETE')
      .where('autoConfirmAt', '<=', now)
      .limit(100)
      .get();

    if (snap.empty) return;

    for (const sDoc of snap.docs) {
      const sd = sDoc.data();
      if (!sd.bookingId) continue;
      try {
        await finalizeSessionCompletion(db, {
          bookingId: String(sd.bookingId),
          sessionId: sDoc.id,
          confirmedBy: 'AUTO_CONFIRMED_24H',
        });
      } catch (err) {
        console.error('Auto-confirm error for session', sDoc.id, err);
      }
    }
  });
}

/**
 * Every hour: send upcoming session reminders to both client and trainer
 * within `sessionReminderHoursBefore` (default 2h).
 */
export function createSendFlexibleSessionRemindersScheduler(
  db: admin.firestore.Firestore
) {
  return onSchedule('every 1 hours', async () => {
    const config = await getBookingConfig(db);
    const nowMs = Date.now();
    const soonTs = admin.firestore.Timestamp.fromMillis(
      nowMs + config.sessionReminderHoursBefore * 60 * 60 * 1000
    );
    const nowTs = admin.firestore.Timestamp.fromMillis(nowMs);

    const snap = await db
      .collectionGroup('sessions')
      .where('status', '==', 'CONFIRMED')
      .where('sessionDate', '>=', nowTs)
      .where('sessionDate', '<=', soonTs)
      .limit(100)
      .get();

    if (snap.empty) return;

    for (const sDoc of snap.docs) {
      const s = sDoc.data();
      if (s.reminderSent === true) continue;

      await sDoc.ref.update({
        reminderSent: true,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      const bodyText = `Upcoming session at ${s.gymName || 'your gym'} on ${s.date} at ${s.startTime}.`;
      await Promise.all([
        writeNotificationAsync(db, {
          userId: s.clientId,
          title: 'Upcoming Session Reminder',
          body: bodyText,
          type: 'SESSION_REMINDER',
          data: { bookingId: s.bookingId, sessionId: sDoc.id },
        }),
        writeNotificationAsync(db, {
          userId: s.trainerId,
          title: 'Upcoming Session Reminder',
          body: bodyText,
          type: 'SESSION_REMINDER',
          data: { bookingId: s.bookingId, sessionId: sDoc.id },
        }),
      ]);
    }
  });
}
