import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { onDocumentUpdated } from 'firebase-functions/v2/firestore';
import * as admin from 'firebase-admin';
import { writeNotification, writeNotificationAsync } from '../booking/config';
import { slotLockDocId } from '../booking/availability';
import { assertNotSuspended, requireAdmin } from './authClaims';

export type TrainerStatus =
  | 'DRAFT'
  | 'PENDING_REVIEW'
  | 'PENDING' // legacy alias treated identically to PENDING_REVIEW
  | 'APPROVED'
  | 'REJECTED'
  | 'CHANGES_REQUESTED'
  | 'SUSPENDED';

interface OnboardingConfig {
  requireReReviewForCertOrId: boolean;
}

async function getOnboardingConfig(
  db: admin.firestore.Firestore
): Promise<OnboardingConfig> {
  try {
    const snap = await db.collection('platform_settings').doc('onboarding_config').get();
    if (!snap.exists) return { requireReReviewForCertOrId: true };
    const d = snap.data() || {};
    return {
      requireReReviewForCertOrId:
        typeof d.requireReReviewForCertOrId === 'boolean'
          ? d.requireReReviewForCertOrId
          : true,
    };
  } catch {
    return { requireReReviewForCertOrId: true };
  }
}

function normalizeStatus(raw: unknown): TrainerStatus {
  const s = String(raw || 'DRAFT').trim().toUpperCase();
  if (s === 'PENDING') return 'PENDING_REVIEW';
  if (
    s === 'DRAFT' ||
    s === 'PENDING_REVIEW' ||
    s === 'APPROVED' ||
    s === 'REJECTED' ||
    s === 'CHANGES_REQUESTED' ||
    s === 'SUSPENDED'
  ) {
    return s;
  }
  return 'DRAFT';
}

function writeAuditLog(
  db: admin.firestore.Firestore,
  tx: admin.firestore.Transaction,
  params: {
    adminUid: string;
    action: string;
    targetType: string;
    targetId: string;
    previousStatus: string;
    newStatus: string;
    reason?: string | null;
    metadata?: Record<string, unknown>;
  }
): void {
  const ref = db.collection('admin_audit_logs').doc();
  tx.set(ref, {
    id: ref.id,
    adminUid: params.adminUid,
    action: params.action,
    targetType: params.targetType,
    targetId: params.targetId,
    previousStatus: params.previousStatus,
    newStatus: params.newStatus,
    reason: params.reason || null,
    metadata: params.metadata || {},
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
}

async function notifyAllAdmins(
  db: admin.firestore.Firestore,
  params: {
    title: string;
    body: string;
    type: string;
    data: Record<string, string | number | boolean | null>;
  }
): Promise<void> {
  const adminsSnap = await db.collection('users').where('role', '==', 'ADMIN').get();
  await Promise.all(
    adminsSnap.docs.map((doc) =>
      writeNotificationAsync(db, {
        userId: doc.id,
        ...params,
      })
    )
  );
}

/**
 * Handles side effects when a trainer is suspended, deactivated, or deleted:
 * 1. Auto-expires/cancels trainer's PENDING booking requests & releases soft holds.
 * 2. Flags upcoming CONFIRMED bookings for admin review (NEVER silently deletes them!)
 *    and notifies affected clients offering re-matching or a full refund.
 */
export async function handleTrainerDeactivation(
  db: admin.firestore.Firestore,
  params: {
    trainerId: string;
    reason: string;
    triggerAction: 'SUSPENDED' | 'DEACTIVATED' | 'ACCOUNT_DELETED';
  }
): Promise<{ cancelledRequests: number; flaggedBookings: number }> {
  const { trainerId, reason, triggerAction } = params;
  let cancelledRequests = 0;
  let flaggedBookings = 0;

  // 1. Cancel/expire all PENDING booking requests for this trainer & release soft-holds
  const pendingReqSnap = await db
    .collection('booking_requests')
    .where('trainerId', '==', trainerId)
    .where('status', '==', 'PENDING')
    .get();

  const touchedBookingIds = new Set<string>();
  if (!pendingReqSnap.empty) {
    const batch = db.batch();
    for (const rDoc of pendingReqSnap.docs) {
      const rd = rDoc.data();
      batch.update(rDoc.ref, {
        status: 'EXPIRED',
        declineReason: `Trainer ${triggerAction.toLowerCase()}: ${reason}`,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      touchedBookingIds.add(String(rd.bookingId || ''));
      cancelledRequests++;

      const dates = Array.isArray(rd.dates) ? rd.dates : [];
      for (const s of dates) {
        if (s?.date && s?.startTime) {
          batch.delete(
            db.collection('slot_locks').doc(slotLockDocId(trainerId, s.date, s.startTime))
          );
        }
      }
    }
    await batch.commit();

    // Update parent direct/exhausted bookings and notify clients
    for (const bookingId of touchedBookingIds) {
      if (!bookingId) continue;
      const bRef = db.collection('bookings').doc(bookingId);
      const bSnap = await bRef.get();
      if (!bSnap.exists || bSnap.data()?.status !== 'PENDING') continue;

      const remaining = await db
        .collection('booking_requests')
        .where('bookingId', '==', bookingId)
        .where('status', '==', 'PENDING')
        .limit(1)
        .get();

      if (!remaining.empty) continue;

      await bRef.update({
        status: 'EXPIRED',
        cancellationReason: `Trainer unavailable (${triggerAction.toLowerCase()})`,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      const sesSnap = await bRef.collection('sessions').get();
      const sBatch = db.batch();
      for (const sDoc of sesSnap.docs) {
        sBatch.update(sDoc.ref, {
          status: 'EXPIRED',
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
      await sBatch.commit();

      const b = bSnap.data()!;
      await writeNotificationAsync(db, {
        userId: String(b.clientId),
        title: 'Trainer Unavailable — Request Cancelled',
        body: `Your pending request at ${b.gymName || 'your gym'} was cancelled because the trainer is no longer available. You were not charged — please choose another trainer.`,
        type: 'BOOKING_EXPIRED',
        data: { bookingId, reason: triggerAction },
      });
    }
  }

  // 2. Flag upcoming CONFIRMED (and ACCEPTED_AWAITING_PAYMENT) bookings — never delete them!
  const confirmedSnap = await db
    .collection('bookings')
    .where('trainerId', '==', trainerId)
    .where('status', 'in', ['CONFIRMED', 'ACCEPTED_AWAITING_PAYMENT'])
    .get();

  if (!confirmedSnap.empty) {
    const batch = db.batch();
    const notifiedClients: Array<{ clientId: string; bookingId: string; gymName: string }> = [];

    for (const bDoc of confirmedSnap.docs) {
      const b = bDoc.data();
      if (b.flaggedForAdmin === true && b.flagReason === reason) continue;

      batch.update(bDoc.ref, {
        flaggedForAdmin: true,
        flagReason: `Trainer ${triggerAction}: ${reason}`,
        flaggedAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      flaggedBookings++;

      notifiedClients.push({
        clientId: String(b.clientId),
        bookingId: bDoc.id,
        gymName: String(b.gymName || 'your gym'),
      });
    }

    await batch.commit();

    for (const item of notifiedClients) {
      await writeNotificationAsync(db, {
        userId: item.clientId,
        title: 'Action Needed: Trainer Unavailable',
        body: `Your trainer for upcoming sessions at ${item.gymName} is currently unavailable. Open your booking to request a full refund or get re-matched.`,
        type: 'BOOKING_CANCELLED',
        data: {
          bookingId: item.bookingId,
          trainerDeactivated: true,
          offerRematchOrRefund: true,
        },
      });
    }
  }

  return { cancelledRequests, flaggedBookings };
}

/**
 * Allows a trainer to save onboarding fields as DRAFT (or update live non-sensitive
 * fields after approval). NEVER lets the trainer touch verificationStatus, isActive,
 * ratingAvg, totalReviews, or admin notes.
 */
export function createSaveTrainerDraftHandler(db: admin.firestore.Firestore) {
  return onCall(async (request) => {
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Please sign in as a trainer.');
    }
    await assertNotSuspended(db, request.auth.uid, request.auth.token);

    const uid = request.auth.uid;
    const data = request.data || {};
    const profileRef = db.collection('trainer_profiles').doc(uid);
    const privateRef = db.collection('trainer_private').doc(uid);

    const existingSnap = await profileRef.get();
    const existing = existingSnap.exists ? existingSnap.data() || {} : {};
    const currentStatus = existingSnap.exists
      ? normalizeStatus(existing.verificationStatus)
      : 'DRAFT';

    // Public safe fields (go live immediately even when APPROVED)
    const publicUpdate: Record<string, unknown> = {
      uid,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };

    if (!existingSnap.exists) {
      publicUpdate.verificationStatus = 'DRAFT';
      publicUpdate.isActive = false;
      publicUpdate.ratingAvg = 5.0;
      publicUpdate.totalReviews = 0;
      publicUpdate.submissionVersion = 0;
      publicUpdate.createdAt = admin.firestore.FieldValue.serverTimestamp();
    }

    if (typeof data.displayName === 'string' && data.displayName.trim()) {
      publicUpdate.displayName = data.displayName.trim();
      publicUpdate.fullName = data.displayName.trim();
    }
    if (typeof data.photoUrl === 'string' && data.photoUrl.trim()) {
      publicUpdate.photoUrl = data.photoUrl.trim();
    }
    if (typeof data.bio === 'string') {
      publicUpdate.bio = data.bio.trim();
    }
    if (Array.isArray(data.specialties)) {
      publicUpdate.specialties = data.specialties.map((s: unknown) => String(s).trim()).filter(Boolean);
    }
    if (data.experienceYears != null && Number.isFinite(Number(data.experienceYears))) {
      publicUpdate.experienceYears = Math.max(0, Number(data.experienceYears));
    }
    if (typeof data.cityId === 'string') {
      publicUpdate.cityId = data.cityId.trim();
    }
    if (Array.isArray(data.serviceAreas)) {
      publicUpdate.serviceAreas = data.serviceAreas.map((s: unknown) => String(s).trim()).filter(Boolean);
    }
    if (data.hourlyRate != null && Number.isFinite(Number(data.hourlyRate))) {
      publicUpdate.hourlyRate = Math.max(100, Math.round(Number(data.hourlyRate)));
    }
    if (Array.isArray(data.workingDays)) {
      publicUpdate.workingDays = data.workingDays.map((s: unknown) => String(s).trim()).filter(Boolean);
    }
    if (typeof data.workingHours === 'string') {
      publicUpdate.workingHours = data.workingHours.trim();
    }
    if (typeof data.gender === 'string' && (data.gender === 'MALE' || data.gender === 'FEMALE')) {
      publicUpdate.gender = data.gender;
    }
    if (typeof data.trainsGenderPreference === 'string') {
      const pref = data.trainsGenderPreference.trim().toUpperCase();
      if (pref === 'MEN' || pref === 'WOMEN' || pref === 'ANYONE') {
        publicUpdate.trainsGenderPreference = pref;
      }
    }

    // Private fields (stored strictly in `trainer_private/{uid}`)
    const privateUpdate: Record<string, unknown> = {
      uid,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    if (typeof data.phoneNumber === 'string') {
      privateUpdate.phoneNumber = data.phoneNumber.trim();
    }
    if (data.bankDetails && typeof data.bankDetails === 'object') {
      privateUpdate.bankDetails = data.bankDetails;
    }

    const docChanges: Record<string, unknown> = {};
    if (typeof data.idProofPath === 'string' && data.idProofPath.trim()) {
      docChanges.idProofPath = data.idProofPath.trim();
    }
    if (Array.isArray(data.certificationPaths)) {
      docChanges.certificationPaths = data.certificationPaths
        .map((p: unknown) => String(p).trim())
        .filter(Boolean);
    }

    const config = await getOnboardingConfig(db);

    // If trainer is ALREADY APPROVED and changes certs/ID -> queue in `pendingChanges`
    // while keeping the approved trainer live & visible!
    if (
      currentStatus === 'APPROVED' &&
      Object.keys(docChanges).length > 0 &&
      config.requireReReviewForCertOrId
    ) {
      privateUpdate.pendingChanges = {
        ...docChanges,
        submittedAt: new Date().toISOString(),
      };
      publicUpdate.hasPendingChanges = true;
    } else if (Object.keys(docChanges).length > 0) {
      Object.assign(privateUpdate, docChanges);
    }

    const batch = db.batch();
    batch.set(profileRef, publicUpdate, { merge: true });
    batch.set(privateRef, privateUpdate, { merge: true });
    await batch.commit();

    return {
      success: true,
      status: currentStatus,
      queuedForReReview: Boolean(publicUpdate.hasPendingChanges),
    };
  });
}

/**
 * Validates and submits (or resubmits) a trainer application for Super Admin review.
 * - Creates an immutable versioned snapshot in `trainer_profiles/{uid}/submissions/v{n}`.
 * - Moves DRAFT / REJECTED / CHANGES_REQUESTED -> PENDING_REVIEW.
 * - If APPROVED and docs changed -> keeps trainer live, stores `pendingChanges`, notifies admins.
 */
export function createSubmitApplicationHandler(db: admin.firestore.Firestore) {
  return onCall(async (request) => {
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Please sign in as a trainer.');
    }
    await assertNotSuspended(db, request.auth.uid, request.auth.token);

    const uid = request.auth.uid;
    const config = await getOnboardingConfig(db);

    const userSnap = await db.collection('users').doc(uid).get();
    const userData = userSnap.exists ? userSnap.data() || {} : {};
    if (userData.role && userData.role !== 'TRAINER') {
      throw new HttpsError('permission-denied', 'Only trainer accounts can submit applications.');
    }

    const txResult = await db.runTransaction(async (tx) => {
      const profileRef = db.collection('trainer_profiles').doc(uid);
      const privateRef = db.collection('trainer_private').doc(uid);

      const [profileSnap, privateSnap] = await Promise.all([
        tx.get(profileRef),
        tx.get(privateRef),
      ]);

      const p = profileSnap.exists ? profileSnap.data() || {} : {};
      const priv = privateSnap.exists ? privateSnap.data() || {} : {};
      const currentStatus = profileSnap.exists
        ? normalizeStatus(p.verificationStatus)
        : 'DRAFT';

      if (currentStatus === 'SUSPENDED') {
        throw new HttpsError(
          'failed-precondition',
          'Suspended accounts cannot resubmit. Contact support.'
        );
      }

      // Check completeness across public + private fields
      const missing: string[] = [];
      const name = String(p.displayName || p.fullName || userData.displayName || '').trim();
      const photo = String(p.photoUrl || userData.photoUrl || '').trim();
      const phone = String(priv.phoneNumber || p.mobileNumber || userData.phoneNumber || '').trim();
      const city = String(p.cityId || '').trim();
      const bio = String(p.bio || '').trim();
      const specialties = Array.isArray(p.specialties) ? p.specialties : [];
      const experienceYears = Number(p.experienceYears ?? 0);
      const hourlyRate = Number(p.hourlyRate ?? 0);
      const idProofPath = String(
        priv.pendingChanges?.idProofPath || priv.idProofPath || ''
      ).trim();
      const certPaths: string[] = Array.isArray(priv.pendingChanges?.certificationPaths)
        ? priv.pendingChanges.certificationPaths
        : Array.isArray(priv.certificationPaths)
          ? priv.certificationPaths
          : Array.isArray(p.certificationDocuments)
            ? p.certificationDocuments
            : [];
      const workingDays = Array.isArray(p.workingDays) ? p.workingDays : [];

      if (name.length < 2) missing.push('Name');
      if (!photo) missing.push('Profile photo');
      if (phone.length < 8) missing.push('Phone number');
      if (!city) missing.push('City / Area');
      if (bio.length < 15) missing.push('Bio (min 15 chars)');
      if (specialties.length === 0) missing.push('Specialties');
      if (!Number.isFinite(experienceYears) || experienceYears < 0) missing.push('Years of experience');
      if (!Number.isFinite(hourlyRate) || hourlyRate < 100) missing.push('Price per session');
      if (!idProofPath) missing.push('ID proof upload');
      if (certPaths.length === 0) missing.push('Certification upload');
      if (workingDays.length === 0) missing.push('Weekly availability');
      const pref = String(p.trainsGenderPreference || '').trim().toUpperCase();
      if (!['MEN', 'WOMEN', 'ANYONE'].includes(pref) && currentStatus === 'DRAFT') {
        missing.push('Who you train (Men / Women / Anyone)');
      }

      if (missing.length > 0) {
        throw new HttpsError(
          'failed-precondition',
          `Please complete all required fields before submitting: ${missing.join(', ')}.`
        );
      }

      const nextVersion = Number(p.submissionVersion || 0) + 1;
      const submissionRef = profileRef.collection('submissions').doc(`v${nextVersion}`);

      const isResubmission =
        currentStatus === 'REJECTED' || currentStatus === 'CHANGES_REQUESTED';
      const isApprovedDocUpdate = currentStatus === 'APPROVED';

      tx.set(submissionRef, {
        version: nextVersion,
        trainerId: uid,
        previousStatus: currentStatus,
        type: isApprovedDocUpdate
          ? 'DOC_UPDATE'
          : isResubmission
            ? 'RESUBMISSION'
            : 'INITIAL',
        publicSnapshot: {
          displayName: name,
          photoUrl: photo,
          cityId: city,
          bio,
          specialties,
          experienceYears,
          hourlyRate,
          workingDays,
          workingHours: p.workingHours || '',
        },
        privateSnapshot: {
          phoneNumber: phone,
          idProofPath,
          certificationPaths: certPaths,
          bankDetails: priv.bankDetails || null,
        },
        submittedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      if (isApprovedDocUpdate && config.requireReReviewForCertOrId) {
        // Keep trainer APPROVED and live while admin reviews updated docs
        tx.set(
          profileRef,
          {
            hasPendingChanges: true,
            submissionVersion: nextVersion,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
        tx.set(
          privateRef,
          {
            uid,
            pendingChanges: {
              idProofPath,
              certificationPaths: certPaths,
              submissionVersion: nextVersion,
              submittedAt: new Date().toISOString(),
            },
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
      } else {
        tx.set(
          profileRef,
          {
            uid,
            displayName: name,
            fullName: name,
            photoUrl: photo,
            verificationStatus: 'PENDING_REVIEW',
            isActive: false,
            isProfileCompleted: true,
            submissionVersion: nextVersion,
            hasPendingChanges: false,
            submittedAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
        tx.set(
          privateRef,
          {
            uid,
            phoneNumber: phone,
            idProofPath,
            certificationPaths: certPaths,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
      }

      return {
        version: nextVersion,
        name,
        status: isApprovedDocUpdate ? 'APPROVED' : 'PENDING_REVIEW',
        isResubmission,
        isApprovedDocUpdate,
      };
    });

    await notifyAllAdmins(db, {
      title: txResult.isApprovedDocUpdate
        ? 'Trainer Document Update'
        : txResult.isResubmission
          ? 'Trainer Resubmitted Application'
          : 'New Trainer Application',
      body: `${txResult.name} submitted v${txResult.version} for review.`,
      type: 'NEW_TRAINER_APPLICATION',
      data: {
        trainerId: uid,
        version: txResult.version,
        isResubmission: txResult.isResubmission,
      },
    });

    return {
      success: true,
      trainerId: uid,
      ...txResult,
    };
  });
}

/**
 * Transactional Admin action to Approve, Reject, or Request Changes on a trainer application.
 * Rejects concurrent conflicting actions from a second admin with a clear message.
 */
export function createAdminReviewTrainerHandler(db: admin.firestore.Firestore) {
  return onCall(async (request) => {
    const adminUid = await requireAdmin(db, request.auth);
    const { trainerId, action, reason, expectedStatus, reviewPendingChanges } =
      request.data || {};

    const cleanAction = String(action || '').toUpperCase();
    if (!trainerId || typeof trainerId !== 'string') {
      throw new HttpsError('invalid-argument', 'trainerId is required.');
    }
    if (!['APPROVE', 'REJECT', 'REQUEST_CHANGES'].includes(cleanAction)) {
      throw new HttpsError(
        'invalid-argument',
        'action must be APPROVE, REJECT, or REQUEST_CHANGES.'
      );
    }

    const cleanReason = typeof reason === 'string' ? reason.trim() : '';
    if ((cleanAction === 'REJECT' || cleanAction === 'REQUEST_CHANGES') && !cleanReason) {
      throw new HttpsError(
        'invalid-argument',
        cleanAction === 'REJECT'
          ? 'A rejection reason is required.'
          : 'Notes are required when requesting changes.'
      );
    }

    const result = await db.runTransaction(async (tx) => {
      const profileRef = db.collection('trainer_profiles').doc(trainerId);
      const privateRef = db.collection('trainer_private').doc(trainerId);
      const userRef = db.collection('users').doc(trainerId);

      const [profileSnap, privateSnap, userSnap] = await Promise.all([
        tx.get(profileRef),
        tx.get(privateRef),
        tx.get(userRef),
      ]);

      if (!profileSnap.exists) {
        throw new HttpsError('not-found', 'Trainer profile not found.');
      }

      const p = profileSnap.data() || {};
      const priv = privateSnap.exists ? privateSnap.data() || {} : {};
      const u = userSnap.exists ? userSnap.data() || {} : {};
      const currentStatus = normalizeStatus(p.verificationStatus);

      // Optimistic concurrency guard: reject second admin if status already changed
      if (expectedStatus) {
        const expected = normalizeStatus(expectedStatus);
        if (currentStatus !== expected) {
          throw new HttpsError(
            'failed-precondition',
            `This application was already updated by another admin (current status: ${currentStatus}). Please refresh.`
          );
        }
      }

      // Case: Reviewing queued doc changes on an already APPROVED trainer
      if (reviewPendingChanges === true && currentStatus === 'APPROVED') {
        if (!priv.pendingChanges) {
          throw new HttpsError(
            'failed-precondition',
            'No pending document changes remain on this profile.'
          );
        }
        if (cleanAction === 'APPROVE') {
          tx.set(
            privateRef,
            {
              idProofPath: priv.pendingChanges.idProofPath || priv.idProofPath || null,
              certificationPaths:
                priv.pendingChanges.certificationPaths || priv.certificationPaths || [],
              pendingChanges: admin.firestore.FieldValue.delete(),
              adminReviewNotes: cleanReason || 'Updated documents approved.',
              approvedBy: adminUid,
              approvedAt: admin.firestore.FieldValue.serverTimestamp(),
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
          tx.update(profileRef, {
            hasPendingChanges: false,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        } else {
          tx.set(
            privateRef,
            {
              pendingChanges: admin.firestore.FieldValue.delete(),
              changesRequestedNotes: cleanReason,
              adminReviewNotes: cleanReason,
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
          tx.update(profileRef, {
            hasPendingChanges: false,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        }

        writeAuditLog(db, tx, {
          adminUid,
          action: `PENDING_CHANGES_${cleanAction}`,
          targetType: 'TRAINER',
          targetId: trainerId,
          previousStatus: currentStatus,
          newStatus: currentStatus,
          reason: cleanReason || null,
        });

        writeNotification(
          db,
          {
            userId: trainerId,
            title:
              cleanAction === 'APPROVE'
                ? 'Document Update Approved'
                : 'Document Update Needs Changes',
            body:
              cleanAction === 'APPROVE'
                ? 'Your updated certification/ID documents have been verified.'
                : `Your document update was not accepted: ${cleanReason}`,
            type:
              cleanAction === 'APPROVE'
                ? 'TRAINER_APPROVED'
                : 'TRAINER_CHANGES_REQUESTED',
            data: { trainerId, reason: cleanReason },
          },
          tx
        );

        return { previousStatus: currentStatus, newStatus: currentStatus };
      }

      if (currentStatus !== 'PENDING_REVIEW') {
        throw new HttpsError(
          'failed-precondition',
          `Cannot review application in ${currentStatus} status (another admin may have already acted).`
        );
      }

      const newStatus: TrainerStatus =
        cleanAction === 'APPROVE'
          ? 'APPROVED'
          : cleanAction === 'REJECT'
            ? 'REJECTED'
            : 'CHANGES_REQUESTED';

      const profileUpdate: Record<string, unknown> = {
        verificationStatus: newStatus,
        isActive: newStatus === 'APPROVED',
        hasPendingChanges: false,
        approvedAt:
          newStatus === 'APPROVED' ? admin.firestore.FieldValue.serverTimestamp() : null,
        approvedBy: newStatus === 'APPROVED' ? adminUid : null,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      };
      if (newStatus === 'APPROVED') {
        profileUpdate.isApproved = true;
        profileUpdate.isProfileCompleted = true;
        const resolvedName =
          (typeof p.fullName === 'string' && p.fullName.trim()) ||
          (typeof p.displayName === 'string' && p.displayName.trim()) ||
          (typeof u.fullName === 'string' && u.fullName.trim()) ||
          (typeof u.displayName === 'string' && u.displayName.trim()) ||
          '';
        if (!p.fullName && resolvedName) profileUpdate.fullName = resolvedName;
        if (!p.displayName && resolvedName) profileUpdate.displayName = resolvedName;
        if (!p.gender && typeof u.gender === 'string' && u.gender.trim()) {
          profileUpdate.gender = u.gender;
        }
        if (!p.trainsGenderPreference && !p.gender && !u.gender) {
          profileUpdate.trainsGenderPreference = 'ANYONE';
        }
        if (!Array.isArray(p.specialties) || p.specialties.length === 0) {
          profileUpdate.specialties = ['Strength & Conditioning'];
        }
        if (!Array.isArray(p.workingDays) || p.workingDays.length === 0) {
          profileUpdate.workingDays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'];
        }
        if (typeof p.workingHours !== 'string' || !p.workingHours.trim()) {
          profileUpdate.workingHours = '06:00 AM - 09:00 PM';
        }
      }
      tx.update(profileRef, profileUpdate);

      tx.set(
        userRef,
        {
          role: 'TRAINER',
          verificationStatus: newStatus,
          isApproved: newStatus === 'APPROVED',
          status: newStatus === 'APPROVED' ? 'ACTIVE' : newStatus,
          adminReviewNotes: cleanReason || null,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          ...(newStatus === 'APPROVED'
            ? {
                onboarded: true,
                isOnboarded: true,
                approvedAt: admin.firestore.FieldValue.serverTimestamp(),
              }
            : {}),
        },
        { merge: true }
      );

      const privateUpdate: Record<string, unknown> = {
        uid: trainerId,
        adminReviewNotes: cleanReason || null,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      };
      if (newStatus === 'APPROVED') {
        privateUpdate.approvedBy = adminUid;
        privateUpdate.approvedAt = admin.firestore.FieldValue.serverTimestamp();
        privateUpdate.rejectionReason = null;
        privateUpdate.changesRequestedNotes = null;
      } else if (newStatus === 'REJECTED') {
        privateUpdate.rejectionReason = cleanReason;
      } else {
        privateUpdate.changesRequestedNotes = cleanReason;
      }
      tx.set(privateRef, privateUpdate, { merge: true });

      writeAuditLog(db, tx, {
        adminUid,
        action: cleanAction,
        targetType: 'TRAINER',
        targetId: trainerId,
        previousStatus: currentStatus,
        newStatus,
        reason: cleanReason || null,
      });

      const notifType =
        newStatus === 'APPROVED'
          ? 'TRAINER_APPROVED'
          : newStatus === 'REJECTED'
            ? 'TRAINER_REJECTED'
            : 'TRAINER_CHANGES_REQUESTED';
      const notifTitle =
        newStatus === 'APPROVED'
          ? 'Application Approved!'
          : newStatus === 'REJECTED'
            ? 'Application Not Approved'
            : 'Changes Requested';
      const notifBody =
        newStatus === 'APPROVED'
          ? 'Welcome to TRAIN Z! Your profile is live and ready to receive client bookings.'
          : newStatus === 'REJECTED'
            ? `Your application was declined: ${cleanReason}. You can update your profile and reapply.`
            : `Admin requested updates before approval: ${cleanReason}`;

      writeNotification(
        db,
        {
          userId: trainerId,
          title: notifTitle,
          body: notifBody,
          type: notifType,
          data: { trainerId, status: newStatus, reason: cleanReason },
        },
        tx
      );

      return { previousStatus: currentStatus, newStatus };
    });

    return { success: true, trainerId, ...result };
  });
}

/**
 * Transactional Admin action to Suspend or Reactivate an approved trainer.
 * On suspend: auto-cancels pending requests & flags upcoming confirmed bookings for admin.
 */
export function createAdminSetTrainerSuspensionHandler(db: admin.firestore.Firestore) {
  return onCall(async (request) => {
    const adminUid = await requireAdmin(db, request.auth);
    const { trainerId, action, reason } = request.data || {};
    const cleanAction = String(action || '').toUpperCase();
    const cleanReason = typeof reason === 'string' ? reason.trim() : '';

    if (!trainerId || typeof trainerId !== 'string') {
      throw new HttpsError('invalid-argument', 'trainerId is required.');
    }
    if (cleanAction !== 'SUSPEND' && cleanAction !== 'REACTIVATE') {
      throw new HttpsError('invalid-argument', 'action must be SUSPEND or REACTIVATE.');
    }
    if (!cleanReason) {
      throw new HttpsError('invalid-argument', 'A reason is required for this action.');
    }

    const result = await db.runTransaction(async (tx) => {
      const profileRef = db.collection('trainer_profiles').doc(trainerId);
      const privateRef = db.collection('trainer_private').doc(trainerId);

      const profileSnap = await tx.get(profileRef);
      if (!profileSnap.exists) {
        throw new HttpsError('not-found', 'Trainer profile not found.');
      }

      const currentStatus = normalizeStatus(profileSnap.data()?.verificationStatus);
      if (cleanAction === 'SUSPEND' && currentStatus !== 'APPROVED') {
        throw new HttpsError(
          'failed-precondition',
          `Only APPROVED trainers can be suspended (current status: ${currentStatus}).`
        );
      }
      if (cleanAction === 'REACTIVATE' && currentStatus !== 'SUSPENDED') {
        throw new HttpsError(
          'failed-precondition',
          `Only SUSPENDED trainers can be reactivated (current status: ${currentStatus}).`
        );
      }

      const newStatus: TrainerStatus =
        cleanAction === 'SUSPEND' ? 'SUSPENDED' : 'APPROVED';

      tx.update(profileRef, {
        verificationStatus: newStatus,
        isActive: newStatus === 'APPROVED',
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      tx.set(
        privateRef,
        {
          uid: trainerId,
          suspensionReason: newStatus === 'SUSPENDED' ? cleanReason : null,
          adminReviewNotes: cleanReason,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );

      writeAuditLog(db, tx, {
        adminUid,
        action: cleanAction,
        targetType: 'TRAINER',
        targetId: trainerId,
        previousStatus: currentStatus,
        newStatus,
        reason: cleanReason,
      });

      writeNotification(
        db,
        {
          userId: trainerId,
          title:
            newStatus === 'SUSPENDED'
              ? 'Account Suspended'
              : 'Account Reactivated',
          body:
            newStatus === 'SUSPENDED'
              ? `Your trainer account was suspended: ${cleanReason}`
              : 'Your trainer account has been reactivated and is visible to clients again.',
          type:
            newStatus === 'SUSPENDED'
              ? 'TRAINER_SUSPENDED'
              : 'TRAINER_REACTIVATED',
          data: { trainerId, reason: cleanReason },
        },
        tx
      );

      return { previousStatus: currentStatus, newStatus };
    });

    let sideEffects = { cancelledRequests: 0, flaggedBookings: 0 };
    if (cleanAction === 'SUSPEND') {
      sideEffects = await handleTrainerDeactivation(db, {
        trainerId,
        reason: cleanReason,
        triggerAction: 'SUSPENDED',
      });
    }

    return {
      success: true,
      trainerId,
      ...result,
      ...sideEffects,
    };
  });
}

/**
 * Firestore trigger: catches trainer deactivation / account deletion even when
 * triggered outside `adminSetTrainerSuspension` (e.g. `requestTrainerAccountDeletion`).
 */
export function createOnTrainerDeactivatedTrigger(db: admin.firestore.Firestore) {
  return onDocumentUpdated('trainer_profiles/{trainerId}', async (event) => {
    const before = event.data?.before?.data();
    const after = event.data?.after?.data();
    if (!before || !after) return;

    const wasActive = before.isActive === true && before.verificationStatus === 'APPROVED';
    const isNowInactive = after.isActive === false || after.verificationStatus === 'SUSPENDED';

    if (wasActive && isNowInactive) {
      // Avoid double-work if `adminSetTrainerSuspension` already ran for SUSPENDED
      if (after.verificationStatus === 'SUSPENDED') return;
      await handleTrainerDeactivation(db, {
        trainerId: event.params.trainerId,
        reason: 'Trainer profile became inactive or deleted',
        triggerAction: 'DEACTIVATED',
      });
    }
  });
}
