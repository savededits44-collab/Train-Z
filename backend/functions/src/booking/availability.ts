import * as admin from 'firebase-admin';
import { RequestedSessionSlot } from './config';

export interface TimeWindow {
  start: string;
  end: string;
}

export interface DayAvailability {
  dayOfWeek: number; // 1 = Mon .. 7 = Sun
  isEnabled: boolean;
  windows: TimeWindow[];
}

export function parseTimeToMinutes(timeStr: string): number {
  const clean = (timeStr || '').trim().toUpperCase();
  if (!clean) return -1;

  // 12-hour format: "07:00 AM", "06:30 PM"
  const match12 = clean.match(/^(\d{1,2}):(\d{2})\s*(AM|PM)$/);
  if (match12) {
    let hour = parseInt(match12[1], 10);
    const min = parseInt(match12[2], 10);
    const meridiem = match12[3];
    if (hour < 1 || hour > 12 || min < 0 || min > 59) return -1;
    if (meridiem === 'AM' && hour === 12) hour = 0;
    if (meridiem === 'PM' && hour !== 12) hour += 12;
    return hour * 60 + min;
  }

  // 24-hour format: "07:00", "18:30"
  const match24 = clean.match(/^(\d{1,2}):(\d{2})$/);
  if (match24) {
    const hour = parseInt(match24[1], 10);
    const min = parseInt(match24[2], 10);
    if (hour < 0 || hour > 23 || min < 0 || min > 59) return -1;
    return hour * 60 + min;
  }

  return -1;
}

export function formatMinutesTo24h(minutes: number): string {
  const normalized = ((minutes % 1440) + 1440) % 1440;
  const h = Math.floor(normalized / 60);
  const m = normalized % 60;
  return `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}`;
}

export function slotLockDocId(
  trainerId: string,
  dateKey: string,
  startTime: string
): string {
  const mins = parseTimeToMinutes(startTime);
  const safeTimeKey =
    mins >= 0
      ? formatMinutesTo24h(mins).replace(':', '')
      : (startTime || '').replace(/[^a-zA-Z0-9]/g, '');
  return `${trainerId}_${dateKey}_${safeTimeKey}`;
}

export function buildSessionStartDate(
  dateKey: string,
  startTime: string,
  utcOffsetMinutes = 330 // IST (Asia/Kolkata) default
): Date {
  const [y, m, d] = dateKey.split('-').map((n) => parseInt(n, 10));
  const mins = Math.max(0, parseTimeToMinutes(startTime));
  const utcMs =
    Date.UTC(y, m - 1, d, 0, 0, 0, 0) + (mins - utcOffsetMinutes) * 60 * 1000;
  return new Date(utcMs);
}

/** ISO day of week: 1 = Monday .. 7 = Sunday for YYYY-MM-DD */
export function isoDayOfWeek(dateKey: string): number {
  const [y, m, d] = dateKey.split('-').map((n) => parseInt(n, 10));
  const dt = new Date(Date.UTC(y, m - 1, d));
  const jsDay = dt.getUTCDay(); // 0 = Sun .. 6 = Sat
  return jsDay === 0 ? 7 : jsDay;
}

const DEFAULT_WEEKLY_WINDOWS: TimeWindow[] = [
  { start: '06:00', end: '11:00' },
  { start: '16:00', end: '20:00' },
];

export function normalizeSlot(slot: RequestedSessionSlot): RequestedSessionSlot | null {
  if (!slot || typeof slot.date !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(slot.date.trim())) {
    return null;
  }
  const startMin = parseTimeToMinutes(slot.startTime);
  const endMin = parseTimeToMinutes(slot.endTime);
  if (startMin < 0 || endMin <= startMin || endMin - startMin < 60) {
    return null;
  }
  return {
    date: slot.date.trim(),
    startTime: formatMinutesTo24h(startMin),
    endTime: formatMinutesTo24h(endMin),
  };
}

function fitsWithinWindows(
  startMin: number,
  endMin: number,
  windows: TimeWindow[]
): boolean {
  for (const w of windows) {
    const wStart = parseTimeToMinutes(w.start);
    const wEnd = parseTimeToMinutes(w.end);
    if (wStart >= 0 && wEnd > wStart && startMin >= wStart && endMin <= wEnd) {
      return true;
    }
  }
  return false;
}

export async function isTrainerScheduleOpenForDate(
  db: admin.firestore.Firestore,
  trainerId: string,
  slot: RequestedSessionSlot,
  weeklyCache?: Map<string, DayAvailability[] | null>,
  overrideCache?: Map<string, admin.firestore.DocumentData | null>
): Promise<boolean> {
  const startMin = parseTimeToMinutes(slot.startTime);
  const endMin = parseTimeToMinutes(slot.endTime);
  if (startMin < 0 || endMin <= startMin) return false;

  // 1. Check date-specific override (leave/holiday/custom hours)
  const overrideKey = `${trainerId}_override_${slot.date}`;
  let overrideData: admin.firestore.DocumentData | null | undefined;
  if (overrideCache && overrideCache.has(overrideKey)) {
    overrideData = overrideCache.get(overrideKey);
  } else {
    const ovSnap = await db.collection('trainer_availability').doc(overrideKey).get();
    overrideData = ovSnap.exists ? ovSnap.data() || null : null;
    overrideCache?.set(overrideKey, overrideData);
  }

  if (overrideData) {
    if (overrideData.isBlocked === true) return false;
    const windows = Array.isArray(overrideData.windows) ? (overrideData.windows as TimeWindow[]) : [];
    if (windows.length > 0) {
      return fitsWithinWindows(startMin, endMin, windows);
    }
  }

  // 2. Check weekly schedule
  let days: DayAvailability[] | null | undefined;
  if (weeklyCache && weeklyCache.has(trainerId)) {
    days = weeklyCache.get(trainerId);
  } else {
    const wSnap = await db.collection('trainer_availability').doc(`${trainerId}_weekly`).get();
    days = wSnap.exists && Array.isArray(wSnap.data()?.days)
      ? (wSnap.data()!.days as DayAvailability[])
      : null;
    weeklyCache?.set(trainerId, days);
  }

  const dow = isoDayOfWeek(slot.date);
  if (!days || days.length === 0) {
    // Baseline default: Mon-Sat 06:00-11:00, 16:00-20:00; Sunday off
    if (dow === 7) return false;
    return fitsWithinWindows(startMin, endMin, DEFAULT_WEEKLY_WINDOWS);
  }

  const dayEntry = days.find((d) => Number(d.dayOfWeek) === dow);
  if (!dayEntry || !dayEntry.isEnabled) return false;
  return fitsWithinWindows(startMin, endMin, Array.isArray(dayEntry.windows) ? dayEntry.windows : []);
}

export function isLockBlocking(
  lockData: admin.firestore.DocumentData | undefined,
  nowMs: number,
  ignoreBookingId?: string
): boolean {
  if (!lockData) return false;
  if (ignoreBookingId && lockData.bookingId === ignoreBookingId) return false;
  const status = String(lockData.status || '').toUpperCase();
  if (status === 'CONFIRMED') return true;
  if (status === 'SOFT_HELD' || status === 'RESERVED') {
    const expiresAt = lockData.expiresAt;
    if (!expiresAt) return true;
    const expMs = typeof expiresAt.toMillis === 'function' ? expiresAt.toMillis() : Date.parse(String(expiresAt));
    return Number.isFinite(expMs) && expMs > nowMs;
  }
  return false;
}

export async function areAllSlotsLockFree(
  db: admin.firestore.Firestore,
  trainerId: string,
  slots: RequestedSessionSlot[],
  nowMs: number,
  ignoreBookingId?: string
): Promise<boolean> {
  if (slots.length === 0) return false;
  const refs = slots.map((s) =>
    db.collection('slot_locks').doc(slotLockDocId(trainerId, s.date, s.startTime))
  );
  const snaps = await db.getAll(...refs);
  return snaps.every((snap) => !snap.exists || !isLockBlocking(snap.data(), nowMs, ignoreBookingId));
}
