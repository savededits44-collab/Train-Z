import { onCall, HttpsError } from 'firebase-functions/v2/https';
import * as admin from 'firebase-admin';
import {
  calculateHaversineDistanceKm,
  computeFeeSplit,
  getBookingConfig,
  isProhibitedTrainingLocation,
  RequestedSessionSlot,
  trainerAcceptsClientGender,
  writeNotification,
  writeNotificationAsync,
} from './config';
import {
  buildSessionStartDate,
  isLockBlocking,
  isTrainerScheduleOpenForDate,
  normalizeSlot,
  slotLockDocId,
} from './availability';
import { findMatchingTrainers } from './matching';
import { assertNotSuspended } from '../onboarding/authClaims';

export function createFlexibleBookingRequestHandler(db: admin.firestore.Firestore) {
  return onCall(async (request) => {
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Please sign in to create a booking request.');
    }
    await assertNotSuspended(db, request.auth.uid, request.auth.token);

    const clientId = request.auth.uid;
    const {
      mode, // 'DIRECT' | 'QUICK_MATCH'
      trainerId, // required for DIRECT
      trainerIds, // optional subset for QUICK_MATCH
      goal,
      gymId,
      gymName,
      gymArea,
      gymAddress,
      gymLat,
      gymLng,
      cityId,
      dates,
      minBudget,
      maxBudget,
      notes,
    } = request.data || {};

    const bookingMode = String(mode || '').toUpperCase();
    if (bookingMode !== 'DIRECT' && bookingMode !== 'QUICK_MATCH') {
      throw new HttpsError('invalid-argument', 'Booking mode must be DIRECT or QUICK_MATCH.');
    }

    const cleanGoal = typeof goal === 'string' ? goal.trim() : '';
    const cleanGymName = typeof gymName === 'string' ? gymName.trim() : '';
    const cleanGymArea = typeof gymArea === 'string' ? gymArea.trim() : '';
    const cleanGymAddress = typeof gymAddress === 'string' ? gymAddress.trim() : '';

    if (!cleanGoal) {
      throw new HttpsError('invalid-argument', 'Please select a fitness goal.');
    }
    if (!cleanGymName || cleanGymName.length < 2) {
      throw new HttpsError('invalid-argument', 'Please select or enter a gym name.');
    }
    if (isProhibitedTrainingLocation(cleanGymName) || isProhibitedTrainingLocation(cleanGymAddress)) {
      throw new HttpsError(
        'invalid-argument',
        'All TRAIN Z sessions must take place at a commercial gym.'
      );
    }

    if (!Array.isArray(dates) || dates.length === 0) {
      throw new HttpsError('invalid-argument', 'Select at least one training date.');
    }
    if (dates.length > 30) {
      throw new HttpsError('invalid-argument', 'Maximum 30 dates per booking request.');
    }

    const nowMs = Date.now();
    const slots: RequestedSessionSlot[] = [];
    const seenDates = new Set<string>();
    for (const raw of dates) {
      const s = normalizeSlot(raw);
      if (!s) {
        throw new HttpsError('invalid-argument', 'Invalid date or time slot.');
      }
      if (seenDates.has(s.date)) {
        throw new HttpsError('invalid-argument', `Duplicate date selected: ${s.date}`);
      }
      const startDt = buildSessionStartDate(s.date, s.startTime);
      if (startDt.getTime() < nowMs - 5 * 60 * 1000) {
        throw new HttpsError('invalid-argument', `Selected slot on ${s.date} is in the past.`);
      }
      seenDates.add(s.date);
      slots.push(s);
    }
    slots.sort((a, b) => a.date.localeCompare(b.date) || a.startTime.localeCompare(b.startTime));

    const config = await getBookingConfig(db);

    const clientUserSnap = await db.collection('users').doc(clientId).get();
    if (!clientUserSnap.exists) {
      throw new HttpsError('not-found', 'Client profile not found.');
    }
    const clientData = clientUserSnap.data() || {};
    const clientName = String(clientData.displayName || 'Athlete');
    const clientPhotoUrl = (clientData.photoUrl || null) as string | null;
    const clientPhone = String(clientData.phoneNumber || '');
    const clientGender = (clientData.gender || null) as string | null;

    interface Candidate {
      trainerId: string;
      trainerName: string;
      trainerPhotoUrl: string | null;
      trainerGender: string | null;
      pricePerSession: number;
      distanceKm: number | null;
      rankingScore: number;
    }

    let candidates: Candidate[] = [];

    if (bookingMode === 'DIRECT') {
      if (!trainerId || typeof trainerId !== 'string') {
        throw new HttpsError('invalid-argument', 'trainerId is required for direct requests.');
      }
      const [tpSnap, tuSnap] = await Promise.all([
        db.collection('trainer_profiles').doc(trainerId).get(),
        db.collection('users').doc(trainerId).get(),
      ]);
      if (!tpSnap.exists) {
        throw new HttpsError('not-found', 'Trainer not found.');
      }
      const tp = tpSnap.data() || {};
      const tu = tuSnap.exists ? tuSnap.data() || {} : {};
      if (tp.verificationStatus !== 'APPROVED' || tp.isActive !== true) {
        throw new HttpsError('failed-precondition', 'This trainer is currently unavailable.');
      }
      const trainerGender = (tu.gender || tp.gender || null) as string | null;
      if (
        !trainerAcceptsClientGender({
          trainerPreference: tp.trainsGenderPreference,
          trainerGender,
          clientGender,
        })
      ) {
        throw new HttpsError(
          'permission-denied',
          'This trainer does not currently accept bookings for your selected gender.'
        );
      }

      // Check schedule/leave overrides (never blocks by gym/travel radius!)
      for (const s of slots) {
        const open = await isTrainerScheduleOpenForDate(db, trainerId, s);
        if (!open) {
          throw new HttpsError(
            'failed-precondition',
            `Trainer is unavailable on ${s.date} (${s.startTime}–${s.endTime}).`
          );
        }
      }

      let distanceKm: number | null = null;
      const tLat = Number(tp.activeLat ?? tp.primaryGymLat);
      const tLng = Number(tp.activeLng ?? tp.primaryGymLng);
      if (
        gymLat != null &&
        gymLng != null &&
        Number.isFinite(tLat) &&
        Number.isFinite(tLng) &&
        tLat !== 0 &&
        tLng !== 0 &&
        Number(gymLat) !== 0 &&
        Number(gymLng) !== 0
      ) {
        distanceKm =
          Math.round(
            calculateHaversineDistanceKm(tLat, tLng, Number(gymLat), Number(gymLng)) * 10
          ) / 10;
      }

      candidates = [
        {
          trainerId,
          trainerName: String(tu.displayName || tp.fullName || 'Personal Trainer'),
          trainerPhotoUrl: (tu.photoUrl || tp.photoUrl || null) as string | null,
          trainerGender,
          pricePerSession: Number(tp.hourlyRate || 500),
          distanceKm,
          rankingScore: 1,
        },
      ];
    } else {
      const minB = Number.isFinite(Number(minBudget)) ? Math.max(0, Number(minBudget)) : 0;
      const maxB =
        Number.isFinite(Number(maxBudget)) && Number(maxBudget) > 0 ? Number(maxBudget) : 100000;

      const matched = await findMatchingTrainers(db, {
        clientGender,
        goal: cleanGoal,
        slots,
        minBudget: minB,
        maxBudget: maxB,
        cityId: typeof cityId === 'string' ? cityId : null,
        gymLat: gymLat != null ? Number(gymLat) : null,
        gymLng: gymLng != null ? Number(gymLng) : null,
      });

      const requestedIds = Array.isArray(trainerIds)
        ? new Set(trainerIds.filter((x): x is string => typeof x === 'string'))
        : null;

      const filtered = requestedIds && requestedIds.size > 0
        ? matched.filter((m) => requestedIds.has(m.trainerId))
        : matched;

      const top = filtered.slice(0, config.quickMatchCount);
      if (top.length === 0) {
        throw new HttpsError(
          'failed-precondition',
          'No matching trainers are available on all selected dates right now.'
        );
      }

      candidates = top.map((m) => ({
        trainerId: m.trainerId,
        trainerName: m.displayName,
        trainerPhotoUrl: m.photoUrl,
        trainerGender: clientGender,
        pricePerSession: m.pricePerSession,
        distanceKm: m.distanceKm,
        rankingScore: m.rankingScore,
      }));
    }

    const requestExpiresAt = new Date(nowMs + config.requestExpiryMinutes * 60 * 1000);
    const requestExpiresTs = admin.firestore.Timestamp.fromDate(requestExpiresAt);
    const bookingRef = db.collection('bookings').doc();
    const bookingId = bookingRef.id;

    const txResult = await db.runTransaction(async (tx) => {
      // Phase 1: READ all slot_locks for all candidate trainers before any writes
      const allLockReads: Array<{
        candidate: Candidate;
        slot: RequestedSessionSlot;
        lockId: string;
        lockRef: admin.firestore.DocumentReference;
        snap: admin.firestore.DocumentSnapshot;
      }> = [];

      const uniqueRefs: admin.firestore.DocumentReference[] = [];
      for (const candidate of candidates) {
        for (const slot of slots) {
          const lockId = slotLockDocId(candidate.trainerId, slot.date, slot.startTime);
          uniqueRefs.push(db.collection('slot_locks').doc(lockId));
        }
      }

      const lockSnaps = uniqueRefs.length > 0 ? await tx.getAll(...uniqueRefs) : [];
      let idx = 0;
      for (const candidate of candidates) {
        for (const slot of slots) {
          const lockId = slotLockDocId(candidate.trainerId, slot.date, slot.startTime);
          allLockReads.push({
            candidate,
            slot,
            lockId,
            lockRef: uniqueRefs[idx],
            snap: lockSnaps[idx],
          });
          idx++;
        }
      }

      // Filter candidates whose slots are ALL conflict-free right now
      const availableCandidates: Candidate[] = [];
      const locksByTrainer = new Map<string, typeof allLockReads>();
      for (const entry of allLockReads) {
        const list = locksByTrainer.get(entry.candidate.trainerId) || [];
        list.push(entry);
        locksByTrainer.set(entry.candidate.trainerId, list);
      }

      for (const candidate of candidates) {
        const entries = locksByTrainer.get(candidate.trainerId) || [];
        const blocked = entries.some((e) => e.snap.exists && isLockBlocking(e.snap.data(), nowMs));
        if (!blocked) {
          availableCandidates.push(candidate);
        }
      }

      if (availableCandidates.length === 0) {
        throw new HttpsError(
          'already-exists',
          bookingMode === 'DIRECT'
            ? 'One or more selected slots are already held or booked for this trainer.'
            : 'Those slots were just claimed by another client. Please refresh and try again.'
        );
      }

      // Phase 2: WRITES
      const firstSlot = slots[0];
      const sessionsCount = slots.length;
      const estimatedUnit =
        bookingMode === 'DIRECT'
          ? availableCandidates[0].pricePerSession
          : Math.min(...availableCandidates.map((c) => c.pricePerSession));
      const estimatedTotal = estimatedUnit * sessionsCount;
      const estimatedMaxTotal =
        Math.max(...availableCandidates.map((c) => c.pricePerSession)) * sessionsCount;

      const meetingLocation = cleanGymAddress
        ? `${cleanGymName} (${cleanGymAddress})`
        : cleanGymArea
          ? `${cleanGymName}, ${cleanGymArea}`
          : cleanGymName;

      tx.set(bookingRef, {
        id: bookingId,
        flowType: 'FLEXIBLE_MULTI_DATE',
        bookingMode,
        status: 'PENDING',
        paymentStatus: 'UNPAID',
        clientId,
        clientName,
        clientPhone,
        clientPhotoUrl,
        clientGender,
        trainerId: bookingMode === 'DIRECT' ? availableCandidates[0].trainerId : '',
        trainerName: bookingMode === 'DIRECT' ? availableCandidates[0].trainerName : null,
        trainerPhotoUrl: bookingMode === 'DIRECT' ? availableCandidates[0].trainerPhotoUrl : null,
        trainerGender: bookingMode === 'DIRECT' ? availableCandidates[0].trainerGender : clientGender,
        notifiedTrainerIds: availableCandidates.map((c) => c.trainerId),
        goal: cleanGoal,
        workoutType: cleanGoal,
        gymId: gymId || null,
        gymName: cleanGymName,
        gymArea: cleanGymArea || null,
        gymAddress: cleanGymAddress,
        gymLat: gymLat != null ? Number(gymLat) : null,
        gymLng: gymLng != null ? Number(gymLng) : null,
        cityId: cityId || null,
        meetingLocation,
        locationReference: meetingLocation,
        notes: typeof notes === 'string' ? notes.trim() : '',
        // Summary fields for compatibility with existing booking list queries
        sessionDate: admin.firestore.Timestamp.fromDate(
          buildSessionStartDate(firstSlot.date, firstSlot.startTime)
        ),
        startTime: firstSlot.startTime,
        endTime: firstSlot.endTime,
        requestedSlots: slots,
        sessionsCount,
        totalSessions: sessionsCount,
        completedSessionsCount: 0,
        cancelledSessionsCount: 0,
        pricePerSession: bookingMode === 'DIRECT' ? availableCandidates[0].pricePerSession : null,
        totalPrice: bookingMode === 'DIRECT' ? estimatedTotal : null,
        estimatedMinTotal: estimatedTotal,
        estimatedMaxTotal,
        packagePrice: bookingMode === 'DIRECT' ? estimatedTotal : estimatedTotal,
        currency: config.currency,
        requestExpiresAt: requestExpiresTs,
        paymentDueAt: null,
        paymentReminderSent: false,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      // Create one session doc per selected date under bookings/{bookingId}/sessions/{sessionId}
      slots.forEach((slot, i) => {
        const sessionId = `session_${String(i + 1).padStart(2, '0')}_${slot.date.replace(/-/g, '')}`;
        const sessionRef = bookingRef.collection('sessions').doc(sessionId);
        tx.set(sessionRef, {
          id: sessionId,
          bookingId,
          clientId,
          trainerId: bookingMode === 'DIRECT' ? availableCandidates[0].trainerId : '',
          date: slot.date,
          startTime: slot.startTime,
          endTime: slot.endTime,
          sessionDate: admin.firestore.Timestamp.fromDate(
            buildSessionStartDate(slot.date, slot.startTime)
          ),
          status: 'PENDING',
          paymentStatus: 'UNPAID',
          unitPrice: bookingMode === 'DIRECT' ? availableCandidates[0].pricePerSession : null,
          gymName: cleanGymName,
          gymArea: cleanGymArea || null,
          gymAddress: cleanGymAddress,
          reminderSent: false,
          reviewSubmitted: false,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      });

      // Create one booking_request per notified trainer + soft-hold their slots
      const createdRequestIds: string[] = [];
      for (const candidate of availableCandidates) {
        const reqRef = db.collection('booking_requests').doc();
        createdRequestIds.push(reqRef.id);
        const gross = candidate.pricePerSession * sessionsCount;
        const { platformFeeAmount, trainerPayoutAmount } = computeFeeSplit(
          gross,
          config.platformFeePercent
        );

        tx.set(reqRef, {
          id: reqRef.id,
          bookingId,
          bookingMode,
          trainerId: candidate.trainerId,
          trainerName: candidate.trainerName,
          clientId,
          clientName,
          clientPhotoUrl,
          clientGender,
          goal: cleanGoal,
          gymName: cleanGymName,
          gymArea: cleanGymArea || null,
          gymAddress: cleanGymAddress,
          distanceKm: candidate.distanceKm,
          dates: slots,
          sessionsCount,
          pricePerSession: candidate.pricePerSession,
          totalPrice: gross,
          platformFeeAmount,
          trainerEarnings: trainerPayoutAmount,
          currency: config.currency,
          notes: typeof notes === 'string' ? notes.trim() : '',
          status: 'PENDING',
          expiresAt: requestExpiresTs,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });

        const entries = locksByTrainer.get(candidate.trainerId) || [];
        for (const entry of entries) {
          tx.set(entry.lockRef, {
            id: entry.lockId,
            bookingId,
            requestId: reqRef.id,
            trainerId: candidate.trainerId,
            clientId,
            date: entry.slot.date,
            startTime: entry.slot.startTime,
            endTime: entry.slot.endTime,
            status: 'SOFT_HELD',
            expiresAt: requestExpiresTs,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        }

        const datePreview =
          sessionsCount === 1
            ? `${firstSlot.date} at ${firstSlot.startTime}`
            : `${sessionsCount} dates (${firstSlot.date} – ${slots[sessionsCount - 1].date})`;

        writeNotification(
          db,
          {
            userId: candidate.trainerId,
            title:
              bookingMode === 'QUICK_MATCH'
                ? 'Quick-Match Request — Act Fast'
                : 'New Booking Request',
            body: `${clientName} wants ${cleanGoal} at ${cleanGymName} (${datePreview}). Earn ₹${trainerPayoutAmount}.`,
            type: 'NEW_BOOKING_REQUEST',
            data: {
              bookingId,
              requestId: reqRef.id,
              bookingMode,
              gymName: cleanGymName,
              goal: cleanGoal,
              expiresAt: requestExpiresAt.toISOString(),
            },
          },
          tx
        );
      }

      return {
        bookingId,
        requestIds: createdRequestIds,
        notifiedCount: availableCandidates.length,
        requestExpiresAt: requestExpiresAt.toISOString(),
        datePreview:
          sessionsCount === 1
            ? `${firstSlot.date} at ${firstSlot.startTime}`
            : `${sessionsCount} dates (${firstSlot.date} – ${slots[sessionsCount - 1].date})`,
        notifiedTargets: availableCandidates.map((c, idx) => ({
          trainerId: c.trainerId,
          requestId: createdRequestIds[idx],
          trainerPayoutAmount: computeFeeSplit(
            c.pricePerSession * sessionsCount,
            config.platformFeePercent
          ).trainerPayoutAmount,
        })),
      };
    });

    // Best-effort FCM push notification to the chosen / quick-match trainer(s)
    try {
      const targetRefs = txResult.notifiedTargets.map((t) =>
        db.collection('users').doc(t.trainerId)
      );
      if (targetRefs.length > 0) {
        const userSnaps = await db.getAll(...targetRefs);
        const datePreview = txResult.datePreview;

        await Promise.all(
          txResult.notifiedTargets.map(async (target, idx) => {
            const uData = userSnaps[idx]?.exists ? userSnaps[idx].data() || {} : {};
            const tokenSet = new Set<string>();
            if (Array.isArray(uData.fcmTokens)) {
              for (const tok of uData.fcmTokens) {
                if (typeof tok === 'string' && tok.trim()) tokenSet.add(tok.trim());
              }
            }
            if (typeof uData.fcmToken === 'string' && uData.fcmToken.trim()) {
              tokenSet.add(uData.fcmToken.trim());
            }
            const tokens = Array.from(tokenSet);
            if (tokens.length === 0) return;

            await admin.messaging().sendEachForMulticast({
              tokens,
              notification: {
                title:
                  bookingMode === 'QUICK_MATCH'
                    ? 'Quick-Match Request — Act Fast'
                    : 'New Booking Request',
                body: `${clientName} wants ${cleanGoal} (${datePreview}). Earn ₹${target.trainerPayoutAmount}.`,
              },
              data: {
                type: 'NEW_BOOKING_REQUEST',
                bookingId: txResult.bookingId,
                requestId: target.requestId,
                bookingMode,
                gymName: cleanGymName,
                goal: cleanGoal,
                expiresAt: txResult.requestExpiresAt,
              },
              android: {
                priority: 'high',
              },
              apns: {
                payload: {
                  aps: {
                    sound: 'default',
                  },
                },
              },
            });
          })
        );
      }
    } catch (pushErr) {
      console.error('Direct booking request FCM push notice:', pushErr);
    }

    return {
      success: true,
      bookingId: txResult.bookingId,
      requestIds: txResult.requestIds,
      notifiedCount: txResult.notifiedCount,
      requestExpiresAt: txResult.requestExpiresAt,
      status: 'PENDING',
      bookingMode,
    };
  });
}

export function createRespondToBookingRequestHandler(db: admin.firestore.Firestore) {
  return onCall(async (request) => {
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Please sign in as a trainer.');
    }
    await assertNotSuspended(db, request.auth.uid, request.auth.token);

    const trainerId = request.auth.uid;
    const { requestId, action, reason } = request.data || {};
    const cleanAction = String(action || '').toUpperCase();

    if (!requestId || typeof requestId !== 'string') {
      throw new HttpsError('invalid-argument', 'requestId is required.');
    }
    if (cleanAction !== 'ACCEPT' && cleanAction !== 'DECLINE') {
      throw new HttpsError('invalid-argument', 'action must be ACCEPT or DECLINE.');
    }

    const config = await getBookingConfig(db);
    const nowMs = Date.now();

    const outcome = await db.runTransaction(async (tx) => {
      // Phase 1: READ request, booking, sibling requests, sessions, and all slot_locks
      const reqRef = db.collection('booking_requests').doc(requestId);
      const reqSnap = await tx.get(reqRef);
      if (!reqSnap.exists) {
        throw new HttpsError('not-found', 'Booking request not found.');
      }
      const reqData = reqSnap.data()!;
      if (reqData.trainerId !== trainerId) {
        throw new HttpsError('permission-denied', 'This request is not addressed to you.');
      }
      if (reqData.status !== 'PENDING') {
        throw new HttpsError(
          'failed-precondition',
          `This request is no longer pending (status: ${reqData.status}).`
        );
      }

      const expMs = reqData.expiresAt?.toMillis ? reqData.expiresAt.toMillis() : 0;
      if (expMs > 0 && expMs <= nowMs) {
        throw new HttpsError('deadline-exceeded', 'This booking request has expired.');
      }

      const bookingRef = db.collection('bookings').doc(reqData.bookingId);
      const bookingSnap = await tx.get(bookingRef);
      if (!bookingSnap.exists) {
        throw new HttpsError('not-found', 'Parent booking not found.');
      }
      const booking = bookingSnap.data()!;

      const siblingQuery = db
        .collection('booking_requests')
        .where('bookingId', '==', reqData.bookingId);
      const siblingSnap = await tx.get(siblingQuery);

      const sessionsSnap = await tx.get(bookingRef.collection('sessions'));

      const slots: RequestedSessionSlot[] = Array.isArray(reqData.dates) ? reqData.dates : [];
      const winningLockRefs = slots.map((s) =>
        db.collection('slot_locks').doc(slotLockDocId(trainerId, s.date, s.startTime))
      );
      const siblingLockRefs: Array<{
        ref: admin.firestore.DocumentReference;
        bookingId: string;
      }> = [];

      for (const sDoc of siblingSnap.docs) {
        if (sDoc.id === requestId) continue;
        const sd = sDoc.data();
        const sSlots: RequestedSessionSlot[] = Array.isArray(sd.dates) ? sd.dates : slots;
        for (const sl of sSlots) {
          siblingLockRefs.push({
            ref: db.collection('slot_locks').doc(slotLockDocId(sd.trainerId, sl.date, sl.startTime)),
            bookingId: reqData.bookingId,
          });
        }
      }

      const winningLockSnaps =
        winningLockRefs.length > 0 ? await tx.getAll(...winningLockRefs) : [];
      const siblingLockSnaps =
        siblingLockRefs.length > 0
          ? await tx.getAll(...siblingLockRefs.map((x) => x.ref))
          : [];

      // Phase 2: VALIDATE & WRITE
      if (cleanAction === 'ACCEPT') {
        if (booking.status !== 'PENDING') {
          // Another trainer already accepted this quick-match request (or client cancelled)
          tx.update(reqRef, {
            status: 'CANCELLED_OTHER_ACCEPTED',
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          winningLockSnaps.forEach((lSnap, i) => {
            if (lSnap.exists && lSnap.data()?.bookingId === reqData.bookingId) {
              tx.delete(winningLockRefs[i]);
            }
          });
          throw new HttpsError(
            'already-exists',
            'Another trainer has already accepted this booking request.'
          );
        }

        // Verify none of the winning trainer's slots are confirmed/held by another booking
        for (const lSnap of winningLockSnaps) {
          if (lSnap.exists && isLockBlocking(lSnap.data(), nowMs, reqData.bookingId)) {
            throw new HttpsError(
              'already-exists',
              'One of these time slots was just booked by another client.'
            );
          }
        }

        const paymentDueAt = new Date(nowMs + config.paymentWindowMinutes * 60 * 1000);
        const paymentDueTs = admin.firestore.Timestamp.fromDate(paymentDueAt);
        const { platformFeeAmount, trainerPayoutAmount } = computeFeeSplit(
          Number(reqData.totalPrice || 0),
          config.platformFeePercent
        );

        // Extend winning trainer's soft-holds for the 30-min payment window
        slots.forEach((s, i) => {
          tx.set(winningLockRefs[i], {
            id: winningLockRefs[i].id,
            bookingId: reqData.bookingId,
            requestId,
            trainerId,
            clientId: reqData.clientId,
            date: s.date,
            startTime: s.startTime,
            endTime: s.endTime,
            status: 'SOFT_HELD',
            expiresAt: paymentDueTs,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        });

        tx.update(reqRef, {
          status: 'ACCEPTED',
          respondedAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });

        // Auto-cancel all competing sibling requests (Quick-Match loser cleanup)
        const cancelledTrainerIds: string[] = [];
        for (const sDoc of siblingSnap.docs) {
          if (sDoc.id === requestId) continue;
          const sd = sDoc.data();
          if (sd.status === 'PENDING') {
            tx.update(sDoc.ref, {
              status: 'CANCELLED_OTHER_ACCEPTED',
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            cancelledTrainerIds.push(sd.trainerId);
          }
        }

        // Release losing trainers' soft-held slots immediately
        siblingLockSnaps.forEach((lSnap, i) => {
          if (lSnap.exists && lSnap.data()?.bookingId === reqData.bookingId) {
            tx.delete(siblingLockRefs[i].ref);
          }
        });

        // Transition parent booking to ACCEPTED_AWAITING_PAYMENT
        tx.update(bookingRef, {
          status: 'ACCEPTED_AWAITING_PAYMENT',
          paymentStatus: 'UNPAID',
          trainerId,
          trainerName: reqData.trainerName || 'Trainer',
          acceptedRequestId: requestId,
          pricePerSession: reqData.pricePerSession,
          totalPrice: reqData.totalPrice,
          packagePrice: reqData.totalPrice,
          platformFeeAmount,
          trainerPayoutAmount,
          acceptedAt: admin.firestore.FieldValue.serverTimestamp(),
          paymentDueAt: paymentDueTs,
          paymentReminderSent: false,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });

        // Update every session doc with winning trainer & unit price
        for (const sesDoc of sessionsSnap.docs) {
          tx.update(sesDoc.ref, {
            trainerId,
            unitPrice: reqData.pricePerSession,
            status: 'ACCEPTED_AWAITING_PAYMENT',
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        }

        // Notify client to pay within 30 minutes
        writeNotification(
          db,
          {
            userId: reqData.clientId,
            title: 'Trainer Accepted — Complete Payment',
            body: `${reqData.trainerName || 'Your trainer'} accepted your request at ${reqData.gymName}. Pay ₹${reqData.totalPrice} within ${config.paymentWindowMinutes} minutes to confirm.`,
            type: 'BOOKING_ACCEPTED',
            data: {
              bookingId: reqData.bookingId,
              trainerId,
              paymentDueAt: paymentDueAt.toISOString(),
              amount: reqData.totalPrice,
            },
          },
          tx
        );

        // Notify losing quick-match trainers that the request was claimed
        for (const otherId of cancelledTrainerIds) {
          writeNotification(
            db,
            {
              userId: otherId,
              title: 'Quick-Match Request Taken',
              body: `Another trainer accepted the quick-match request at ${reqData.gymName}. Your slot hold has been released.`,
              type: 'BOOKING_REQUEST_CLOSED',
              data: { bookingId: reqData.bookingId },
            },
            tx
          );
        }

        return {
          outcome: 'ACCEPTED' as const,
          bookingId: reqData.bookingId,
          paymentDueAt: paymentDueAt.toISOString(),
          paymentWindowMinutes: config.paymentWindowMinutes,
          needSuggestions: false,
          clientId: reqData.clientId,
          clientGender: reqData.clientGender,
          goal: reqData.goal,
          slots,
          cityId: booking.cityId || null,
          gymLat: booking.gymLat ?? null,
          gymLng: booking.gymLng ?? null,
          notifiedTrainerIds: Array.isArray(booking.notifiedTrainerIds)
            ? (booking.notifiedTrainerIds as string[])
            : [trainerId],
        };
      }

      // DECLINE
      const cleanReason = typeof reason === 'string' ? reason.trim() : '';
      tx.update(reqRef, {
        status: 'DECLINED',
        declineReason: cleanReason || null,
        respondedAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      // Release declining trainer's soft-holds immediately
      winningLockSnaps.forEach((lSnap, i) => {
        if (lSnap.exists && lSnap.data()?.bookingId === reqData.bookingId) {
          tx.delete(winningLockRefs[i]);
        }
      });

      const remainingPending = siblingSnap.docs.filter(
        (d) => d.id !== requestId && d.data().status === 'PENDING'
      );

      const allDeclinedOrDirect =
        booking.bookingMode === 'DIRECT' || remainingPending.length === 0;

      if (allDeclinedOrDirect && booking.status === 'PENDING') {
        tx.update(bookingRef, {
          status: 'DECLINED',
          cancellationReason: cleanReason || 'Declined by trainer',
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        for (const sesDoc of sessionsSnap.docs) {
          tx.update(sesDoc.ref, {
            status: 'DECLINED',
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        }
      }

      return {
        outcome: 'DECLINED' as const,
        bookingId: reqData.bookingId,
        needSuggestions: allDeclinedOrDirect,
        clientId: reqData.clientId,
        clientGender: reqData.clientGender,
        goal: reqData.goal,
        slots,
        cityId: booking.cityId || null,
        gymLat: booking.gymLat ?? null,
        gymLng: booking.gymLng ?? null,
        trainerName: reqData.trainerName || 'The trainer',
        gymName: reqData.gymName || 'the gym',
        notifiedTrainerIds: Array.isArray(booking.notifiedTrainerIds)
          ? (booking.notifiedTrainerIds as string[])
          : [trainerId],
      };
    });

    // After transaction commit: if direct decline (or all quick-match trainers declined),
    // suggest up to 3 alternative matching trainers and notify client.
    if (outcome.outcome === 'DECLINED' && outcome.needSuggestions) {
      let suggestedIds: string[] = [];
      let suggestedSummary = '';
      try {
        const alts = await findMatchingTrainers(db, {
          clientGender: outcome.clientGender || null,
          goal: outcome.goal || '',
          slots: outcome.slots,
          minBudget: 0,
          maxBudget: 100000,
          cityId: outcome.cityId,
          gymLat: outcome.gymLat,
          gymLng: outcome.gymLng,
          excludeTrainerIds: outcome.notifiedTrainerIds,
        });
        const top3 = alts.slice(0, 3);
        suggestedIds = top3.map((t) => t.trainerId);
        if (top3.length > 0) {
          suggestedSummary = ` Available alternatives: ${top3.map((t) => t.displayName).join(', ')}.`;
        }
      } catch {
        // Non-blocking suggestion lookup
      }

      await writeNotificationAsync(db, {
        userId: outcome.clientId,
        title: 'Booking Request Declined',
        body: `${outcome.trainerName} couldn't accept your session at ${outcome.gymName}. You were not charged.${suggestedSummary}`,
        type: 'BOOKING_DECLINED',
        data: {
          bookingId: outcome.bookingId,
          suggestedTrainerIds: suggestedIds.join(','),
        },
      });
    }

    return {
      success: true,
      bookingId: outcome.bookingId,
      status: outcome.outcome,
      paymentDueAt: outcome.outcome === 'ACCEPTED' ? outcome.paymentDueAt : null,
    };
  });
}
