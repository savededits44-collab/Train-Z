import { onCall, onRequest, HttpsError } from 'firebase-functions/v2/https';
import * as admin from 'firebase-admin';
import * as crypto from 'crypto';
import Razorpay from 'razorpay';
import {
  getBookingConfig,
  RAZORPAY_KEY_ID,
  RAZORPAY_KEY_SECRET,
  RAZORPAY_WEBHOOK_SECRET,
  RequestedSessionSlot,
  timingSafeHexEqual,
  writeNotification,
  writeNotificationAsync,
} from './config';
import { buildSessionStartDate, slotLockDocId } from './availability';
import { revealWorkoutLocationAfterPayment } from './workoutLocationReveal';
import { assertNotSuspended } from '../onboarding/authClaims';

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

export function createBookingRazorpayOrderHandler(db: admin.firestore.Firestore) {
  return onCall(
    { secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET] },
    async (request) => {
      if (!request.auth) {
        throw new HttpsError('unauthenticated', 'Please sign in to pay.');
      }
      await assertNotSuspended(db, request.auth.uid, request.auth.token);
      const clientId = request.auth.uid;
      const { bookingId } = request.data || {};
      if (!bookingId || typeof bookingId !== 'string') {
        throw new HttpsError('invalid-argument', 'bookingId is required.');
      }

      const bookingRef = db.collection('bookings').doc(bookingId);
      const bookingSnap = await bookingRef.get();
      if (!bookingSnap.exists) {
        throw new HttpsError('not-found', 'Booking not found.');
      }
      const booking = bookingSnap.data()!;
      if (booking.clientId !== clientId) {
        throw new HttpsError('permission-denied', 'You do not own this booking.');
      }
      if (booking.flowType !== 'FLEXIBLE_MULTI_DATE') {
        throw new HttpsError('failed-precondition', 'Invalid booking flow type.');
      }
      if (booking.status !== 'ACCEPTED_AWAITING_PAYMENT') {
        throw new HttpsError(
          'failed-precondition',
          `Payment is only allowed when trainer has accepted (current status: ${booking.status}).`
        );
      }

      const dueMs = booking.paymentDueAt?.toMillis ? booking.paymentDueAt.toMillis() : 0;
      if (dueMs > 0 && dueMs <= Date.now()) {
        throw new HttpsError(
          'deadline-exceeded',
          'The payment window for this booking has expired.'
        );
      }

      const amountRupees = Number(booking.totalPrice || 0);
      if (!Number.isFinite(amountRupees) || amountRupees <= 0) {
        throw new HttpsError('failed-precondition', 'Booking amount is invalid.');
      }
      const config = await getBookingConfig(db);
      const currency = String(booking.currency || config.currency || 'INR');
      const amountPaise = Math.round(amountRupees * 100);

      const razorpay = getRazorpayClient();
      const paymentDocRef = db.collection('payments').doc();
      const receiptNumber = `TZ-${Date.now()}-${paymentDocRef.id.slice(0, 6).toUpperCase()}`;

      const order = await razorpay.orders.create({
        amount: amountPaise,
        currency,
        receipt: receiptNumber,
        notes: {
          bookingId,
          clientId,
          trainerId: String(booking.trainerId || ''),
          paymentDocId: paymentDocRef.id,
        },
      });

      await paymentDocRef.set({
        id: paymentDocRef.id,
        flowType: 'FLEXIBLE_MULTI_DATE',
        bookingId,
        clientId,
        trainerId: booking.trainerId,
        trainerName: booking.trainerName || null,
        amount: amountRupees,
        amountPaise,
        currency,
        sessionsCount: Number(booking.sessionsCount || 1),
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
        currency,
        keyId: RAZORPAY_KEY_ID.value(),
        paymentDocId: paymentDocRef.id,
        receiptNumber,
        paymentDueAt: dueMs > 0 ? new Date(dueMs).toISOString() : null,
      };
    }
  );
}

/**
 * Idempotently marks payment captured, confirms booking & all sessions,
 * converts slot_locks from SOFT_HELD -> CONFIRMED (permanently blocked),
 * and notifies both client and trainer.
 */
export async function finalizeFlexiblePayment(
  db: admin.firestore.Firestore,
  params: {
    paymentDocId: string;
    razorpayPaymentId: string;
    razorpaySignature: string;
    paymentMethod?: string | null;
    webhookEventId?: string | null;
  }
): Promise<{ alreadyProcessed: boolean; bookingId: string; status: string }> {
  const result = await db.runTransaction(async (tx) => {
    const paymentRef = db.collection('payments').doc(params.paymentDocId);
    const paymentSnap = await tx.get(paymentRef);
    if (!paymentSnap.exists) {
      throw new HttpsError('not-found', 'Payment record not found.');
    }
    const payment = paymentSnap.data()!;
    const bookingId = String(payment.bookingId || '');
    const bookingRef = db.collection('bookings').doc(bookingId);
    const bookingSnap = await tx.get(bookingRef);
    if (!bookingSnap.exists) {
      throw new HttpsError('not-found', 'Associated booking not found.');
    }
    const booking = bookingSnap.data()!;

    // Idempotency guard
    if (payment.status === 'CAPTURED' && booking.status === 'CONFIRMED') {
      return { alreadyProcessed: true, bookingId, status: 'CONFIRMED' };
    }

    const sessionsSnap = await tx.get(bookingRef.collection('sessions'));
    const slots: RequestedSessionSlot[] = Array.isArray(booking.requestedSlots)
      ? booking.requestedSlots
      : [];
    const lockRefs = slots.map((s) =>
      db.collection('slot_locks').doc(slotLockDocId(booking.trainerId, s.date, s.startTime))
    );
    const lockSnaps = lockRefs.length > 0 ? await tx.getAll(...lockRefs) : [];

    // Update payment doc
    const paymentUpdate: Record<string, unknown> = {
      status: 'CAPTURED',
      gatewayPaymentId: params.razorpayPaymentId,
      gatewaySignature: params.razorpaySignature,
      paymentMethod: params.paymentMethod || payment.paymentMethod || null,
      paidAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    if (params.webhookEventId) {
      paymentUpdate.webhookEventIds = admin.firestore.FieldValue.arrayUnion(
        params.webhookEventId
      );
    }
    tx.update(paymentRef, paymentUpdate);

    // If booking already expired before payment captured (late webhook race), flag for manual/auto refund
    if (booking.status === 'EXPIRED' || booking.status === 'CANCELLED') {
      tx.update(paymentRef, { needsRefundReview: true });
      return { alreadyProcessed: false, bookingId, status: booking.status };
    }

    // Confirm booking
    tx.update(bookingRef, {
      status: 'CONFIRMED',
      paymentStatus: 'PAID',
      paymentDocId: params.paymentDocId,
      paymentId: params.razorpayPaymentId,
      confirmedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    // Confirm all sessions
    for (const sDoc of sessionsSnap.docs) {
      if (sDoc.data().status === 'ACCEPTED_AWAITING_PAYMENT' || sDoc.data().status === 'PENDING') {
        tx.update(sDoc.ref, {
          status: 'CONFIRMED',
          paymentStatus: 'PAID',
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
    }

    // Permanently block every slot lock
    lockSnaps.forEach((_lSnap, i) => {
      tx.set(lockRefs[i], {
        id: lockRefs[i].id,
        bookingId,
        trainerId: booking.trainerId,
        clientId: booking.clientId,
        date: slots[i].date,
        startTime: slots[i].startTime,
        endTime: slots[i].endTime,
        status: 'CONFIRMED',
        expiresAt: null,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    });

    writeNotification(
      db,
      {
        userId: booking.clientId,
        title: 'Booking Confirmed!',
        body: `Payment of ₹${payment.amount} succeeded. Your ${booking.sessionsCount} session(s) with ${booking.trainerName || 'your trainer'} at ${booking.gymName} are locked in.`,
        type: 'PAYMENT_SUCCESS',
        data: { bookingId, paymentDocId: params.paymentDocId },
      },
      tx
    );

    writeNotification(
      db,
      {
        userId: booking.trainerId,
        title: 'Session Confirmed & Paid',
        body: `${booking.clientName} completed payment for ${booking.sessionsCount} session(s) at ${booking.gymName}.`,
        type: 'BOOKING_CONFIRMED',
        data: { bookingId },
      },
      tx
    );

    return { alreadyProcessed: false, bookingId, status: 'CONFIRMED' };
  });

  if (result.status === 'CONFIRMED' && !result.alreadyProcessed && result.bookingId) {
    await revealWorkoutLocationAfterPayment(db, result.bookingId);
  }

  return result;
}

export function createVerifyBookingRazorpayPaymentHandler(db: admin.firestore.Firestore) {
  return onCall({ secrets: [RAZORPAY_KEY_SECRET] }, async (request) => {
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Please sign in to verify payment.');
    }
    await assertNotSuspended(db, request.auth.uid, request.auth.token);

    const { paymentDocId, razorpayOrderId, razorpayPaymentId, razorpaySignature, paymentMethod } =
      request.data || {};
    if (!paymentDocId || !razorpayOrderId || !razorpayPaymentId || !razorpaySignature) {
      throw new HttpsError('invalid-argument', 'Missing payment verification fields.');
    }

    const paymentRef = db.collection('payments').doc(paymentDocId);
    const paymentSnap = await paymentRef.get();
    if (!paymentSnap.exists) {
      throw new HttpsError('not-found', 'Payment record not found.');
    }
    const payment = paymentSnap.data()!;
    if (payment.clientId !== request.auth.uid) {
      throw new HttpsError('permission-denied', 'Unauthorized payment verification.');
    }
    if (payment.gatewayOrderId !== razorpayOrderId) {
      throw new HttpsError('permission-denied', 'Order ID mismatch.');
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

    const result = await finalizeFlexiblePayment(db, {
      paymentDocId,
      razorpayPaymentId: String(razorpayPaymentId),
      razorpaySignature: String(razorpaySignature),
      paymentMethod: typeof paymentMethod === 'string' ? paymentMethod : null,
    });

    return { success: true, ...result };
  });
}

export function createRazorpayBookingWebhookHandler(db: admin.firestore.Firestore) {
  return onRequest(
    { secrets: [RAZORPAY_WEBHOOK_SECRET] },
    async (req, res) => {
      if (req.method !== 'POST') {
        res.status(405).send('Method not allowed');
        return;
      }

      const signature = String(req.headers['x-razorpay-signature'] || '');
      if (!signature) {
        res.status(400).send('Missing x-razorpay-signature header');
        return;
      }

      const rawBody = (req as unknown as { rawBody?: Buffer }).rawBody;
      const payloadBuffer = rawBody ?? Buffer.from(JSON.stringify(req.body || {}), 'utf8');
      const expectedSignature = crypto
        .createHmac('sha256', RAZORPAY_WEBHOOK_SECRET.value())
        .update(payloadBuffer)
        .digest('hex');

      if (!timingSafeHexEqual(expectedSignature, signature)) {
        res.status(403).send('Invalid webhook signature');
        return;
      }

      const event = String(req.body?.event || '');
      const eventId = String(
        req.headers['x-razorpay-event-id'] ||
          `${event}_${req.body?.payload?.payment?.entity?.id || req.body?.payload?.refund?.entity?.id || Date.now()}`
      );

      // Idempotency guard per webhook event id
      const eventRef = db.collection('platform_settings').doc(`wh_evt_${eventId.replace(/[^a-zA-Z0-9_-]/g, '_')}`);
      const existingEvent = await eventRef.get();
      if (existingEvent.exists) {
        res.status(200).json({ status: 'duplicate_ignored' });
        return;
      }

      const payload = req.body?.payload || {};

      if (event === 'payment.captured' || event === 'order.paid') {
        const paymentEntity = payload.payment?.entity;
        const orderEntity = payload.order?.entity;
        const orderId = orderEntity?.id || paymentEntity?.order_id;
        const paymentId = paymentEntity?.id;
        if (orderId && paymentId) {
          const snap = await db
            .collection('payments')
            .where('gatewayOrderId', '==', orderId)
            .limit(1)
            .get();
          if (!snap.empty) {
            await finalizeFlexiblePayment(db, {
              paymentDocId: snap.docs[0].id,
              razorpayPaymentId: String(paymentId),
              razorpaySignature: signature,
              paymentMethod: paymentEntity?.method || null,
              webhookEventId: eventId,
            });
          }
        }
      } else if (event === 'payment.failed') {
        const paymentEntity = payload.payment?.entity;
        const orderId = paymentEntity?.order_id;
        if (orderId) {
          const snap = await db
            .collection('payments')
            .where('gatewayOrderId', '==', orderId)
            .limit(1)
            .get();
          if (!snap.empty) {
            const pDoc = snap.docs[0];
            const pd = pDoc.data();
            if (pd.status !== 'CAPTURED') {
              await pDoc.ref.update({
                status: 'FAILED',
                errorCode: paymentEntity?.error_code || 'PAYMENT_FAILED',
                errorMessage: paymentEntity?.error_description || 'Payment failed.',
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
              });
              await writeNotificationAsync(db, {
                userId: pd.clientId,
                title: 'Payment Failed — Retry Soon',
                body: `Your payment of ₹${pd.amount} failed. Your slot hold stays active until the payment window expires.`,
                type: 'PAYMENT_FAILED',
                data: { bookingId: pd.bookingId, paymentDocId: pDoc.id },
              });
            }
          }
        }
      } else if (event === 'refund.processed' || event === 'refund.failed') {
        const refundEntity = payload.refund?.entity;
        const gatewayRefundId = refundEntity?.id;
        if (gatewayRefundId) {
          const rSnap = await db
            .collection('refunds')
            .where('gatewayRefundId', '==', gatewayRefundId)
            .limit(1)
            .get();
          if (!rSnap.empty) {
            const rDoc = rSnap.docs[0];
            const rd = rDoc.data();
            const newStatus = event === 'refund.processed' ? 'PROCESSED' : 'FAILED';
            await rDoc.ref.update({
              status: newStatus,
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            await writeNotificationAsync(db, {
              userId: rd.clientId,
              title: newStatus === 'PROCESSED' ? 'Refund Processed' : 'Refund Delayed',
              body:
                newStatus === 'PROCESSED'
                  ? `₹${rd.amount} has been refunded to your original payment method.`
                  : `We hit a snag processing your ₹${rd.amount} refund. Support has been notified.`,
              type: newStatus === 'PROCESSED' ? 'REFUND_PROCESSED' : 'REFUND_FAILED',
              data: { bookingId: rd.bookingId, refundId: rDoc.id },
            });
          }
        }
      }

      await eventRef.set({
        eventId,
        event,
        processedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      res.status(200).json({ status: 'ok' });
    }
  );
}

export function createCancelFlexibleBookingSessionHandler(db: admin.firestore.Firestore) {
  return onCall(
    { secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET] },
    async (request) => {
      if (!request.auth) {
        throw new HttpsError('unauthenticated', 'Please sign in.');
      }
      await assertNotSuspended(db, request.auth.uid, request.auth.token);

      const callerId = request.auth.uid;
      const { bookingId, sessionId, reason } = request.data || {};
      if (!bookingId || typeof bookingId !== 'string') {
        throw new HttpsError('invalid-argument', 'bookingId is required.');
      }

      const config = await getBookingConfig(db);
      const nowMs = Date.now();
      const cleanReason = typeof reason === 'string' ? reason.trim() : '';

      const bookingRef = db.collection('bookings').doc(bookingId);
      const bookingSnap = await bookingRef.get();
      if (!bookingSnap.exists) {
        throw new HttpsError('not-found', 'Booking not found.');
      }
      const booking = bookingSnap.data()!;
      const isClient = booking.clientId === callerId;
      const isTrainer = booking.trainerId === callerId;
      if (!isClient && !isTrainer) {
        throw new HttpsError('permission-denied', 'Unauthorized to cancel this booking.');
      }

      // Case A: Cancelling an unpaid booking (PENDING or ACCEPTED_AWAITING_PAYMENT)
      if (booking.status === 'PENDING' || booking.status === 'ACCEPTED_AWAITING_PAYMENT') {
        await db.runTransaction(async (tx) => {
          const reqSnap = await tx.get(
            db.collection('booking_requests').where('bookingId', '==', bookingId)
          );
          const sesSnap = await tx.get(bookingRef.collection('sessions'));
          const lockSnap = await tx.get(
            db.collection('slot_locks').where('bookingId', '==', bookingId)
          );

          tx.update(bookingRef, {
            status: 'CANCELLED',
            cancelledBy: isTrainer ? 'TRAINER' : 'CLIENT',
            cancellationReason: cleanReason || (isTrainer ? 'Cancelled by trainer' : 'Cancelled by client'),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });

          for (const rDoc of reqSnap.docs) {
            if (rDoc.data().status === 'PENDING' || rDoc.data().status === 'ACCEPTED') {
              tx.update(rDoc.ref, {
                status: 'CANCELLED',
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
              });
            }
          }
          for (const sDoc of sesSnap.docs) {
            tx.update(sDoc.ref, {
              status: 'CANCELLED',
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
          }
          for (const lDoc of lockSnap.docs) {
            tx.delete(lDoc.ref);
          }

          // Record trainer post-accept cancellation if trainer cancels after accepting
          if (isTrainer && booking.status === 'ACCEPTED_AWAITING_PAYMENT') {
            tx.set(
              db.collection('trainer_profiles').doc(booking.trainerId),
              {
                postAcceptCancellationCount: admin.firestore.FieldValue.increment(1),
                recentCancellations: admin.firestore.FieldValue.arrayUnion({
                  bookingId,
                  reason: cleanReason || 'Cancelled after accepting',
                  cancelledAt: new Date().toISOString(),
                }),
              },
              { merge: true }
            );
          }

          if (isTrainer && booking.clientId) {
            writeNotification(
              db,
              {
                userId: booking.clientId,
                title: 'Booking Cancelled by Trainer',
                body: `${booking.trainerName || 'Your trainer'} cancelled your booking at ${booking.gymName}. You were not charged.`,
                type: 'BOOKING_CANCELLED',
                data: { bookingId },
              },
              tx
            );
          } else if (isClient && booking.trainerId) {
            writeNotification(
              db,
              {
                userId: booking.trainerId,
                title: 'Booking Cancelled by Client',
                body: `${booking.clientName} cancelled the booking at ${booking.gymName}. Your slots are now free.`,
                type: 'BOOKING_CANCELLED',
                data: { bookingId },
              },
              tx
            );
          }
        });

        return { success: true, bookingId, refundAmount: 0, status: 'CANCELLED' };
      }

      // Case B: Cancelling an individual CONFIRMED session
      if (!sessionId || typeof sessionId !== 'string') {
        throw new HttpsError(
          'invalid-argument',
          'sessionId is required to cancel a confirmed session.'
        );
      }

      const sessionRef = bookingRef.collection('sessions').doc(sessionId);
      const sessionSnap = await sessionRef.get();
      if (!sessionSnap.exists) {
        throw new HttpsError('not-found', 'Session not found.');
      }
      const session = sessionSnap.data()!;
      if (session.status !== 'CONFIRMED') {
        throw new HttpsError(
          'failed-precondition',
          `Cannot cancel session in status: ${session.status}`
        );
      }

      const sessionStart = buildSessionStartDate(session.date, session.startTime);
      const hoursUntil = (sessionStart.getTime() - nowMs) / (60 * 60 * 1000);
      const unitPrice = Number(session.unitPrice || booking.pricePerSession || 0);
      const eligibleForFullRefund =
        isTrainer || hoursUntil > config.cancellationFullRefundHours;
      const refundAmount = eligibleForFullRefund ? unitPrice : 0;

      // Perform Razorpay refund BEFORE updating Firestore state if applicable
      let gatewayRefundId: string | null = null;
      let refundStatus: 'NONE' | 'INITIATED' | 'PROCESSED' | 'FAILED' = 'NONE';
      if (refundAmount > 0 && booking.paymentId) {
        try {
          const razorpay = getRazorpayClient();
          const r = await razorpay.payments.refund(booking.paymentId, {
            amount: Math.round(refundAmount * 100),
            notes: {
              bookingId,
              sessionId,
              cancelledBy: isTrainer ? 'TRAINER' : 'CLIENT',
              reason: cleanReason,
            },
          });
          gatewayRefundId = r.id;
          refundStatus = r.status === 'processed' ? 'PROCESSED' : 'INITIATED';
        } catch (err) {
          refundStatus = 'FAILED';
          // Still record refund doc so admin/support can complete manually
          gatewayRefundId = null;
          console.error('Razorpay refund error:', err);
        }
      }

      await db.runTransaction(async (tx) => {
        const allSesSnap = await tx.get(bookingRef.collection('sessions'));
        const lockRef = db
          .collection('slot_locks')
          .doc(slotLockDocId(booking.trainerId, session.date, session.startTime));

        tx.update(sessionRef, {
          status: 'CANCELLED',
          cancelledBy: isTrainer ? 'TRAINER' : 'CLIENT',
          cancellationReason: cleanReason || null,
          refundAmount,
          refundStatus,
          cancelledAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });

        tx.delete(lockRef);

        if (refundAmount > 0) {
          const refundRef = db.collection('refunds').doc();
          tx.set(refundRef, {
            id: refundRef.id,
            bookingId,
            sessionId,
            paymentId: booking.paymentId || null,
            paymentDocId: booking.paymentDocId || null,
            gatewayRefundId,
            clientId: booking.clientId,
            trainerId: booking.trainerId,
            amount: refundAmount,
            currency: booking.currency || config.currency,
            policyHours: config.cancellationFullRefundHours,
            cancelledBy: isTrainer ? 'TRAINER' : 'CLIENT',
            status: refundStatus,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        }

        if (isTrainer) {
          tx.set(
            db.collection('trainer_profiles').doc(booking.trainerId),
            {
              postAcceptCancellationCount: admin.firestore.FieldValue.increment(1),
              recentCancellations: admin.firestore.FieldValue.arrayUnion({
                bookingId,
                sessionId,
                sessionDate: session.date,
                reason: cleanReason || 'Cancelled by trainer',
                cancelledAt: new Date().toISOString(),
              }),
            },
            { merge: true }
          );
        }

        // Update parent booking status if all sessions are terminal
        const otherStatuses = allSesSnap.docs
          .filter((d) => d.id !== sessionId)
          .map((d) => String(d.data().status));
        const allTerminal = otherStatuses.every((st) => st === 'CANCELLED' || st === 'COMPLETED');
        const anyCompleted = otherStatuses.some((st) => st === 'COMPLETED');
        const bookingUpdate: Record<string, unknown> = {
          cancelledSessionsCount: admin.firestore.FieldValue.increment(1),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        };
        if (allTerminal) {
          bookingUpdate.status = anyCompleted ? 'COMPLETED' : 'CANCELLED';
        }
        tx.update(bookingRef, bookingUpdate);

        // Notify counterparty
        const notifyUserId = isTrainer ? booking.clientId : booking.trainerId;
        const refundNote =
          refundAmount > 0
            ? ` Refund of ₹${refundAmount} (${refundStatus.toLowerCase()}).`
            : isClient
              ? ' No refund applies within 24 hours of session start.'
              : '';
        writeNotification(
          db,
          {
            userId: notifyUserId,
            title: 'Session Cancelled',
            body: `Session on ${session.date} at ${session.startTime} (${booking.gymName}) was cancelled.${refundNote}`,
            type: 'BOOKING_CANCELLED',
            data: { bookingId, sessionId, refundAmount },
          },
          tx
        );
      });

      return {
        success: true,
        bookingId,
        sessionId,
        refundAmount,
        refundStatus,
        eligibleForFullRefund,
      };
    }
  );
}
