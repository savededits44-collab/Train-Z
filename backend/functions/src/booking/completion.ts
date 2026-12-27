import { onCall, HttpsError } from 'firebase-functions/v2/https';
import * as admin from 'firebase-admin';
import {
  computeFeeSplit,
  getBookingConfig,
  writeNotification,
} from './config';
import { assertNotSuspended } from '../onboarding/authClaims';

/**
 * Shared atomic completion finalizer (used by client confirmation AND 24-hour auto-confirm scheduler).
 * Marks session COMPLETED, creates payable `trainer_earnings` entry, and updates parent booking.
 */
export async function finalizeSessionCompletion(
  db: admin.firestore.Firestore,
  params: {
    bookingId: string;
    sessionId: string;
    confirmedBy: 'CLIENT_CONFIRMED' | 'AUTO_CONFIRMED_24H';
  }
): Promise<{ alreadyCompleted: boolean; bookingStatus: string }> {
  const config = await getBookingConfig(db);

  return await db.runTransaction(async (tx) => {
    const bookingRef = db.collection('bookings').doc(params.bookingId);
    const sessionRef = bookingRef.collection('sessions').doc(params.sessionId);
    const earningRef = db.collection('trainer_earnings').doc(`flex_${params.sessionId}`);

    const [bookingSnap, sessionSnap, allSessionsSnap, earningSnap] = await Promise.all([
      tx.get(bookingRef),
      tx.get(sessionRef),
      tx.get(bookingRef.collection('sessions')),
      tx.get(earningRef),
    ]);

    if (!bookingSnap.exists || !sessionSnap.exists) {
      throw new HttpsError('not-found', 'Booking or session not found.');
    }

    const booking = bookingSnap.data()!;
    const session = sessionSnap.data()!;

    if (session.status === 'COMPLETED') {
      return { alreadyCompleted: true, bookingStatus: String(booking.status) };
    }
    if (session.status !== 'TRAINER_MARKED_COMPLETE' && session.status !== 'CONFIRMED') {
      throw new HttpsError(
        'failed-precondition',
        `Cannot complete session in status: ${session.status}`
      );
    }

    const grossAmount = Number(session.unitPrice || booking.pricePerSession || 0);
    const { platformFeeAmount, trainerPayoutAmount } = computeFeeSplit(
      grossAmount,
      config.platformFeePercent
    );

    tx.update(sessionRef, {
      status: 'COMPLETED',
      confirmedBy: params.confirmedBy,
      completedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    // Stub payout ledger: mark earnings PAYABLE to the trainer after each completed session
    if (!earningSnap.exists) {
      tx.set(earningRef, {
        id: earningRef.id,
        flowType: 'FLEXIBLE_MULTI_DATE',
        trainerId: booking.trainerId,
        clientId: booking.clientId,
        clientName: booking.clientName || 'Athlete',
        bookingId: params.bookingId,
        sessionId: params.sessionId,
        sessionDate: session.sessionDate || admin.firestore.FieldValue.serverTimestamp(),
        dateKey: session.date || '',
        grossAmount,
        platformFeeAmount,
        platformFeePercent: config.platformFeePercent,
        netPayoutAmount: trainerPayoutAmount,
        currency: booking.currency || config.currency,
        status: 'PAYABLE',
        payoutId: null,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }

    // Update parent booking if all non-cancelled sessions are complete
    const otherDone = allSessionsSnap.docs
      .filter((d) => d.id !== params.sessionId)
      .every((d) => {
        const st = String(d.data().status);
        return st === 'COMPLETED' || st === 'CANCELLED';
      });
    const nextBookingStatus = otherDone ? 'COMPLETED' : String(booking.status);

    tx.update(bookingRef, {
      completedSessionsCount: admin.firestore.FieldValue.increment(1),
      status: nextBookingStatus,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    writeNotification(
      db,
      {
        userId: booking.trainerId,
        title: 'Session Confirmed — Earnings Added',
        body: `₹${trainerPayoutAmount} is now payable for your ${session.date} session with ${booking.clientName}.`,
        type: 'SESSION_COMPLETED',
        data: {
          bookingId: params.bookingId,
          sessionId: params.sessionId,
          earningAmount: trainerPayoutAmount,
        },
      },
      tx
    );

    if (params.confirmedBy === 'AUTO_CONFIRMED_24H') {
      writeNotification(
        db,
        {
          userId: booking.clientId,
          title: 'Session Auto-Confirmed',
          body: `Your ${session.date} session with ${booking.trainerName || 'your trainer'} was confirmed automatically. Leave a review!`,
          type: 'SESSION_COMPLETED',
          data: { bookingId: params.bookingId, sessionId: params.sessionId },
        },
        tx
      );
    }

    return { alreadyCompleted: false, bookingStatus: nextBookingStatus };
  });
}

export function createMarkSessionCompletedByTrainerHandler(db: admin.firestore.Firestore) {
  return onCall(async (request) => {
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Please sign in as a trainer.');
    }
    await assertNotSuspended(db, request.auth.uid, request.auth.token);

    const trainerId = request.auth.uid;
    const { bookingId, sessionId } = request.data || {};
    if (!bookingId || !sessionId) {
      throw new HttpsError('invalid-argument', 'bookingId and sessionId are required.');
    }

    const config = await getBookingConfig(db);
    const bookingRef = db.collection('bookings').doc(bookingId);
    const sessionRef = bookingRef.collection('sessions').doc(sessionId);

    const autoConfirmAt = new Date(Date.now() + config.autoConfirmHours * 60 * 60 * 1000);

    await db.runTransaction(async (tx) => {
      const [bookingSnap, sessionSnap] = await Promise.all([
        tx.get(bookingRef),
        tx.get(sessionRef),
      ]);
      if (!bookingSnap.exists || !sessionSnap.exists) {
        throw new HttpsError('not-found', 'Booking or session not found.');
      }
      const booking = bookingSnap.data()!;
      const session = sessionSnap.data()!;

      if (booking.trainerId !== trainerId) {
        throw new HttpsError('permission-denied', 'You are not assigned to this booking.');
      }
      if (session.status !== 'CONFIRMED') {
        throw new HttpsError(
          'failed-precondition',
          `Only CONFIRMED sessions can be marked complete (current: ${session.status}).`
        );
      }

      tx.update(sessionRef, {
        status: 'TRAINER_MARKED_COMPLETE',
        trainerCompletedAt: admin.firestore.FieldValue.serverTimestamp(),
        autoConfirmAt: admin.firestore.Timestamp.fromDate(autoConfirmAt),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      writeNotification(
        db,
        {
          userId: booking.clientId,
          title: 'Confirm Session Completion',
          body: `${booking.trainerName || 'Your trainer'} marked your ${session.date} session complete. Please confirm (auto-confirms in ${config.autoConfirmHours}h).`,
          type: 'SESSION_COMPLETION_PENDING',
          data: { bookingId, sessionId },
        },
        tx
      );
    });

    return {
      success: true,
      bookingId,
      sessionId,
      status: 'TRAINER_MARKED_COMPLETE',
      autoConfirmAt: autoConfirmAt.toISOString(),
    };
  });
}

export function createConfirmSessionCompletionByClientHandler(db: admin.firestore.Firestore) {
  return onCall(async (request) => {
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Please sign in as a client.');
    }
    await assertNotSuspended(db, request.auth.uid, request.auth.token);

    const clientId = request.auth.uid;
    const { bookingId, sessionId } = request.data || {};
    if (!bookingId || !sessionId) {
      throw new HttpsError('invalid-argument', 'bookingId and sessionId are required.');
    }

    const bookingSnap = await db.collection('bookings').doc(bookingId).get();
    if (!bookingSnap.exists) {
      throw new HttpsError('not-found', 'Booking not found.');
    }
    if (bookingSnap.data()?.clientId !== clientId) {
      throw new HttpsError('permission-denied', 'Unauthorized.');
    }

    const result = await finalizeSessionCompletion(db, {
      bookingId,
      sessionId,
      confirmedBy: 'CLIENT_CONFIRMED',
    });

    return { success: true, ...result };
  });
}

export function createSubmitFlexibleSessionReviewHandler(db: admin.firestore.Firestore) {
  return onCall(async (request) => {
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Please sign in to submit a review.');
    }
    await assertNotSuspended(db, request.auth.uid, request.auth.token);

    const clientId = request.auth.uid;
    const { bookingId, sessionId, rating, comment } = request.data || {};
    const numRating = Number(rating);

    if (!bookingId || !sessionId) {
      throw new HttpsError('invalid-argument', 'bookingId and sessionId are required.');
    }
    if (!Number.isFinite(numRating) || numRating < 1 || numRating > 5) {
      throw new HttpsError('invalid-argument', 'Rating must be between 1 and 5.');
    }

    const cleanComment = typeof comment === 'string' ? comment.trim() : '';
    const reviewId = `flex_${sessionId}`;

    await db.runTransaction(async (tx) => {
      const bookingRef = db.collection('bookings').doc(bookingId);
      const sessionRef = bookingRef.collection('sessions').doc(sessionId);
      const reviewRef = db.collection('reviews').doc(reviewId);

      const [bookingSnap, sessionSnap, reviewSnap] = await Promise.all([
        tx.get(bookingRef),
        tx.get(sessionRef),
        tx.get(reviewRef),
      ]);

      if (!bookingSnap.exists || !sessionSnap.exists) {
        throw new HttpsError('not-found', 'Booking or session not found.');
      }
      if (reviewSnap.exists) {
        throw new HttpsError('already-exists', 'You already reviewed this session.');
      }

      const booking = bookingSnap.data()!;
      const session = sessionSnap.data()!;
      if (booking.clientId !== clientId) {
        throw new HttpsError('permission-denied', 'You do not own this booking.');
      }
      if (session.status !== 'COMPLETED') {
        throw new HttpsError('failed-precondition', 'Only completed sessions can be reviewed.');
      }

      const trainerProfileRef = db.collection('trainer_profiles').doc(booking.trainerId);
      const tpSnap = await tx.get(trainerProfileRef);
      const tp = tpSnap.exists ? tpSnap.data() || {} : {};
      const oldCount = Number(tp.totalReviews || 0);
      const oldAvg = Number(tp.ratingAvg || 5.0);
      const newCount = oldCount + 1;
      const newAvg =
        Math.round((((oldCount === 0 ? 0 : oldAvg * oldCount) + numRating) / newCount) * 10) / 10;

      tx.set(reviewRef, {
        id: reviewId,
        flowType: 'FLEXIBLE_MULTI_DATE',
        bookingId,
        sessionId,
        clientId,
        clientName: booking.clientName || 'Athlete',
        clientPhotoUrl: booking.clientPhotoUrl || null,
        trainerId: booking.trainerId,
        rating: numRating,
        comment: cleanComment,
        isPublic: true,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      tx.update(sessionRef, {
        reviewSubmitted: true,
        reviewId,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      tx.set(
        trainerProfileRef,
        {
          ratingAvg: newAvg,
          totalReviews: newCount,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );

      writeNotification(
        db,
        {
          userId: booking.trainerId,
          title: 'New Session Review',
          body: `${booking.clientName || 'A client'} rated you ${numRating.toFixed(1)}★.`,
          type: 'REVIEW_RECEIVED',
          data: { bookingId, sessionId, reviewId, rating: numRating },
        },
        tx
      );
    });

    return { success: true, reviewId };
  });
}
