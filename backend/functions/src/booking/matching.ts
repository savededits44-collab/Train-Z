import { onCall, HttpsError } from 'firebase-functions/v2/https';
import * as admin from 'firebase-admin';
import {
  calculateHaversineDistanceKm,
  RequestedSessionSlot,
  trainerAcceptsClientGender,
} from './config';
import { assertNotSuspended } from '../onboarding/authClaims';
import {
  areAllSlotsLockFree,
  DayAvailability,
  isTrainerScheduleOpenForDate,
  normalizeSlot,
} from './availability';

export interface MatchedTrainerDTO {
  trainerId: string;
  displayName: string;
  photoUrl: string | null;
  specialties: string[];
  experienceYears: number;
  ratingAvg: number;
  totalReviews: number;
  pricePerSession: number;
  totalPrice: number;
  sessionsCount: number;
  bio: string | null;
  cityId: string | null;
  distanceKm: number | null;
  rankingScore: number;
}

function goalMatchesTrainer(goal: string, trainerData: admin.firestore.DocumentData): boolean {
  const cleanGoal = goal.trim().toLowerCase();
  if (!cleanGoal || cleanGoal === 'all' || cleanGoal === 'general fitness') return true;

  const tokens = cleanGoal
    .split(/[\s,&/]+/)
    .map((t) => t.trim())
    .filter((t) => t.length >= 3);

  const pool = [
    ...(Array.isArray(trainerData.specialties) ? trainerData.specialties : []),
    ...(Array.isArray(trainerData.trainingGoals) ? trainerData.trainingGoals : []),
    ...(Array.isArray(trainerData.trainingMethods) ? trainerData.trainingMethods : []),
  ]
    .map((item) => String(item || '').toLowerCase())
    .join(' | ');

  if (!pool) return true;
  if (pool.includes(cleanGoal)) return true;
  return tokens.some((tok) => pool.includes(tok));
}

function computeRankingScore(params: {
  ratingAvg: number;
  totalReviews: number;
  experienceYears: number;
  pricePerSession: number;
  minBudget: number;
  maxBudget: number;
  postAcceptCancellations: number;
}): number {
  const ratingScore = Math.min(5, Math.max(0, params.ratingAvg)) / 5; // 0..1
  const reviewConfidence = Math.min(1, params.totalReviews / 25); // 0..1
  const expScore = Math.min(1, params.experienceYears / 10); // 0..1

  const mid = (params.minBudget + params.maxBudget) / 2;
  const halfRange = Math.max(1, (params.maxBudget - params.minBudget) / 2);
  const priceFit =
    params.maxBudget > params.minBudget
      ? Math.max(0, 1 - Math.abs(params.pricePerSession - mid) / (halfRange * 1.5))
      : 1;

  // Penalize trainers with post-accept cancellations gently so reliable trainers rank higher
  const cancelPenalty = Math.min(0.35, params.postAcceptCancellations * 0.05);

  const score =
    ratingScore * 0.48 +
    priceFit * 0.22 +
    reviewConfidence * 0.15 +
    expScore * 0.15 -
    cancelPenalty;

  return Math.round(score * 1000) / 1000;
}

/**
 * Shared matching logic used by both `searchMatchingTrainers` and
 * `createFlexibleBookingRequest` (QUICK_MATCH & decline suggestions).
 * Never filters trainers by gym — any trainer can train at any gym.
 */
export async function findMatchingTrainers(
  db: admin.firestore.Firestore,
  params: {
    clientGender: string | null;
    goal: string;
    slots: RequestedSessionSlot[];
    minBudget: number;
    maxBudget: number;
    cityId?: string | null;
    gymLat?: number | null;
    gymLng?: number | null;
    excludeTrainerIds?: string[];
  }
): Promise<MatchedTrainerDTO[]> {
  const nowMs = Date.now();
  const excluded = new Set(params.excludeTrainerIds || []);
  const sessionsCount = params.slots.length;

  const profilesSnap = await db
    .collection('trainer_profiles')
    .where('verificationStatus', '==', 'APPROVED')
    .where('isActive', '==', true)
    .get();

  if (profilesSnap.empty) return [];

  const weeklyCache = new Map<string, DayAvailability[] | null>();
  const overrideCache = new Map<string, admin.firestore.DocumentData | null>();
  const matches: MatchedTrainerDTO[] = [];

  for (const doc of profilesSnap.docs) {
    const trainerId = doc.id;
    if (excluded.has(trainerId)) continue;

    const p = doc.data() || {};

    // Optional city/area filter ONLY when both client request and trainer profile specify one
    if (
      params.cityId &&
      params.cityId.trim().length > 0 &&
      typeof p.cityId === 'string' &&
      p.cityId.trim().length > 0 &&
      p.cityId.trim() !== params.cityId.trim()
    ) {
      continue;
    }

    const pricePerSession = Number(p.hourlyRate || 500);
    if (pricePerSession < params.minBudget || pricePerSession > params.maxBudget) {
      continue;
    }

    if (!goalMatchesTrainer(params.goal, p)) {
      continue;
    }

    // Step 2 Gender Rule: trainer chooses MEN, WOMEN, or ANYONE; legacy trainers stay same-gender only.
    const userSnap = await db.collection('users').doc(trainerId).get();
    const u = userSnap.exists ? userSnap.data() || {} : {};
    const trainerGender = u.gender || p.gender || null;
    if (
      !trainerAcceptsClientGender({
        trainerPreference: p.trainsGenderPreference,
        trainerGender,
        clientGender: params.clientGender,
      })
    ) {
      continue;
    }

    // Must be free on ALL selected date + slot combinations
    let allOpen = true;
    for (const slot of params.slots) {
      const open = await isTrainerScheduleOpenForDate(
        db,
        trainerId,
        slot,
        weeklyCache,
        overrideCache
      );
      if (!open) {
        allOpen = false;
        break;
      }
    }
    if (!allOpen) continue;

    const locksFree = await areAllSlotsLockFree(db, trainerId, params.slots, nowMs);
    if (!locksFree) continue;

    // Informational distance only — NEVER used to filter out trainers
    let distanceKm: number | null = null;
    const tLat = Number(p.activeLat ?? p.primaryGymLat);
    const tLng = Number(p.activeLng ?? p.primaryGymLng);
    if (
      params.gymLat != null &&
      params.gymLng != null &&
      Number.isFinite(tLat) &&
      Number.isFinite(tLng) &&
      tLat !== 0 &&
      tLng !== 0 &&
      Number(params.gymLat) !== 0 &&
      Number(params.gymLng) !== 0
    ) {
      distanceKm =
        Math.round(
          calculateHaversineDistanceKm(tLat, tLng, Number(params.gymLat), Number(params.gymLng)) * 10
        ) / 10;
    }

    const ratingAvg = Number(p.ratingAvg ?? 5.0);
    const totalReviews = Number(p.totalReviews ?? 0);
    const experienceYears = Number(p.experienceYears ?? 0);
    const postAcceptCancellations = Number(p.postAcceptCancellationCount ?? 0);

    matches.push({
      trainerId,
      displayName: String(u.displayName || p.fullName || 'Personal Trainer'),
      photoUrl: (u.photoUrl || p.photoUrl || null) as string | null,
      specialties: Array.isArray(p.specialties) ? p.specialties.map(String) : [],
      experienceYears,
      ratingAvg,
      totalReviews,
      pricePerSession,
      totalPrice: pricePerSession * sessionsCount,
      sessionsCount,
      bio: (p.bio || null) as string | null,
      cityId: (p.cityId || null) as string | null,
      distanceKm,
      rankingScore: computeRankingScore({
        ratingAvg,
        totalReviews,
        experienceYears,
        pricePerSession,
        minBudget: params.minBudget,
        maxBudget: params.maxBudget,
        postAcceptCancellations,
      }),
    });
  }

  matches.sort((a, b) => b.rankingScore - a.rankingScore);
  return matches;
}

export function createSearchMatchingTrainersHandler(db: admin.firestore.Firestore) {
  return onCall(async (request) => {
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Please sign in to search trainers.');
    }
    await assertNotSuspended(db, request.auth.uid, request.auth.token);

    const { goal, dates, minBudget, maxBudget, cityId, gymLat, gymLng } =
      request.data || {};

    if (!Array.isArray(dates) || dates.length === 0) {
      throw new HttpsError('invalid-argument', 'Select at least one training date.');
    }
    if (dates.length > 30) {
      throw new HttpsError('invalid-argument', 'Maximum 30 dates per booking request.');
    }

    const normalized: RequestedSessionSlot[] = [];
    const seenDates = new Set<string>();
    for (const d of dates) {
      const s = normalizeSlot(d);
      if (!s) {
        throw new HttpsError('invalid-argument', 'One or more selected date/time slots are invalid.');
      }
      if (seenDates.has(s.date)) {
        throw new HttpsError('invalid-argument', `Duplicate date selected: ${s.date}`);
      }
      seenDates.add(s.date);
      normalized.push(s);
    }

    const clientSnap = await db.collection('users').doc(request.auth.uid).get();
    const clientGender = clientSnap.exists ? (clientSnap.data()?.gender || null) : null;

    const minB = Number.isFinite(Number(minBudget)) ? Math.max(0, Number(minBudget)) : 0;
    const maxB = Number.isFinite(Number(maxBudget)) && Number(maxBudget) > 0 ? Number(maxBudget) : 100000;
    if (maxB < minB) {
      throw new HttpsError('invalid-argument', 'Maximum budget must be at least the minimum budget.');
    }

    const trainers = await findMatchingTrainers(db, {
      clientGender,
      goal: typeof goal === 'string' ? goal : '',
      slots: normalized,
      minBudget: minB,
      maxBudget: maxB,
      cityId: typeof cityId === 'string' ? cityId : null,
      gymLat: gymLat != null ? Number(gymLat) : null,
      gymLng: gymLng != null ? Number(gymLng) : null,
    });

    return {
      success: true,
      count: trainers.length,
      trainers,
    };
  });
}
