import {
  collection,
  doc,
  getDoc,
  setDoc,
  deleteDoc,
  getDocs,
  onSnapshot,
  orderBy,
  query,
  writeBatch,
  Unsubscribe
} from 'firebase/firestore';
import { getDownloadURL, ref } from 'firebase/storage';
import { httpsCallable } from 'firebase/functions';
import {
  signInWithEmailAndPassword,
  createUserWithEmailAndPassword,
  GoogleAuthProvider,
  signInWithPopup,
  signOut as fbSignOut,
  onAuthStateChanged,
  User as FirebaseUser
} from 'firebase/auth';
import { db, auth, storage, functions, isFirebaseConfigured } from './firebase';
import { Trainer, Client, MembershipPlan, Transaction, AdminUser, Booking, AdminAuditLog } from '@/types';

export const COLLECTIONS = {
  TRAINERS: 'trainers',
  CLIENTS: 'clients',
  PLANS: 'plans',
  TRANSACTIONS: 'transactions',
  BOOKINGS: 'bookings',
  ADMINS: 'admins'
};

// ================= AUTH SERVICES =================
export const loginWithFirebase = async (email: string, pass: string) => {
  if (!auth || !isFirebaseConfigured()) {
    throw new Error('Firebase Auth is not configured. Please check your Firebase settings.');
  }
  return await signInWithEmailAndPassword(auth, email, pass);
};

export const loginWithGooglePopup = async () => {
  if (!auth || !isFirebaseConfigured()) {
    throw new Error('Firebase Auth is not configured. Please check your Firebase settings.');
  }
  const provider = new GoogleAuthProvider();
  provider.setCustomParameters({ prompt: 'select_account' });
  return await signInWithPopup(auth, provider);
};

export const verifyCurrentUserIsAdmin = async (
  user: FirebaseUser,
  forceRefresh = false
): Promise<boolean> => {
  try {
    const tokenResult = await user.getIdTokenResult(forceRefresh);
    const claims = tokenResult.claims;
    return claims.role === 'ADMIN' || claims.admin === true;
  } catch (err) {
    console.warn('Could not read ID token claims:', err);
    return false;
  }
};

export const registerSuperAdminWithFirebase = async (email: string, pass: string, name: string) => {
  if (!auth || !isFirebaseConfigured()) {
    throw new Error('Firebase Auth is not configured. Please check your Firebase settings.');
  }
  const credential = await createUserWithEmailAndPassword(auth, email, pass);
  const user = credential.user;

  // Store display profile only if permitted; ADMIN role must be granted via Firebase Console or set-super-admin.ts
  if (db) {
    try {
      const adminRef = doc(db, COLLECTIONS.ADMINS, user.uid);
      await setDoc(adminRef, {
        id: user.uid,
        name: name || 'Master Super Admin',
        email: user.email,
        role: 'superadmin',
        createdAt: new Date().toISOString(),
        lastLogin: new Date().toISOString(),
      }, { merge: true });
    } catch {
      // Expected for newly created accounts before ADMIN role/claim is assigned
    }
  }

  return credential;
};

export const logoutWithFirebase = async () => {
  if (!auth || !isFirebaseConfigured()) return;
  return await fbSignOut(auth);
};

export const subscribeToAuth = (callback: (user: FirebaseUser | null) => void): Unsubscribe | null => {
  if (!auth || !isFirebaseConfigured()) return null;
  return onAuthStateChanged(auth, callback);
};

// ================= FIRESTORE CRUD =================

// Trainers Table (Synced across Web `trainers` and Mobile `users` + `trainer_profiles`)
const cleanUndefined = (obj: Record<string, unknown>) => {
  Object.keys(obj).forEach((k) => {
    if (obj[k] === undefined) delete obj[k];
  });
  return obj;
};

export const saveTrainerToFirestore = async (trainer: Trainer) => {
  if (!db || !isFirebaseConfigured()) return;
  const isoNow = new Date().toISOString();
  const data = cleanUndefined({
    ...trainer,
    updatedAt: isoNow,
  });

  const userPayload = cleanUndefined({
    uid: trainer.id,
    role: 'TRAINER',
    displayName: trainer.name,
    name: trainer.name,
    email: trainer.email || undefined,
    phoneNumber: trainer.phone && trainer.phone !== 'N/A' ? trainer.phone : undefined,
    photoUrl: trainer.avatar || undefined,
    gender: trainer.gender || undefined,
    status: trainer.status === 'Suspended' ? 'SUSPENDED' : 'ACTIVE',
    commissionRate: Number(trainer.commissionRate) || 70,
    activeClientsCount: Number(trainer.activeClientsCount) || 0,
    monthlyEarnings: Number(trainer.monthlyEarnings) || 0,
    pendingPayout: Number(trainer.pendingPayout) || 0,
    updatedAt: isoNow,
  });

  const specialties =
    Array.isArray(trainer.specialties) && trainer.specialties.length > 0
      ? trainer.specialties
      : trainer.specialization
        ? [trainer.specialization]
        : undefined;

  const profilePayload = cleanUndefined({
    uid: trainer.id,
    fullName: trainer.name,
    phoneNumber: trainer.phone && trainer.phone !== 'N/A' ? trainer.phone : undefined,
    photoUrl: trainer.avatar || undefined,
    bio: trainer.bio || undefined,
    specialties,
    experienceYears: trainer.experienceYears,
    category: trainer.category || undefined,
    gender: trainer.gender || undefined,
    trainsGenderPreference: trainer.trainsGenderPreference || undefined,
    dateOfBirth: trainer.dateOfBirth || undefined,
    hourlyRate: trainer.hourlyRate,
    languages: trainer.languages,
    clientTypes: trainer.clientTypes,
    trainingGoals: trainer.trainingGoals,
    trainingMethods: trainer.trainingMethods,
    trainingApproach: trainer.trainingApproach,
    professionalExperience: trainer.professionalExperience,
    trainsAtHome: trainer.trainsAtHome,
    trainsAtGym: trainer.trainsAtGym,
    otherTrainingLocations: trainer.otherTrainingLocations,
    serviceAreas: trainer.serviceAreas,
    workingDays: trainer.workingDays,
    workingHours: trainer.workingHours,
    primaryGymName: trainer.primaryGymName,
    primaryGymAddress: trainer.primaryGymAddress,
    activeLocationName: trainer.activeLocationName,
    activeLocationAddress: trainer.activeLocationAddress,
    travelRadiusKm: trainer.travelRadiusKm,
    cityId: trainer.cityId,
    updatedAt: isoNow,
  });

  await Promise.all([
    setDoc(doc(db, COLLECTIONS.TRAINERS, trainer.id), data, { merge: true }),
    setDoc(doc(db, 'users', trainer.id), userPayload, { merge: true }),
    setDoc(doc(db, 'trainer_profiles', trainer.id), profilePayload, { merge: true }),
  ]);
};

export const deleteTrainerFromFirestore = async (id: string) => {
  if (!db || !isFirebaseConfigured()) return;
  await Promise.allSettled([
    deleteDoc(doc(db, COLLECTIONS.TRAINERS, id)),
    deleteDoc(doc(db, 'trainer_profiles', id)),
    deleteDoc(doc(db, 'users', id)),
  ]);
};

export const subscribeToTrainers = (callback: (trainers: Trainer[]) => void): Unsubscribe | null => {
  if (!db || !isFirebaseConfigured()) return null;
  const colRef = collection(db, COLLECTIONS.TRAINERS);
  return onSnapshot(colRef, (snapshot) => {
    const trainersList: Trainer[] = [];
    snapshot.forEach((doc) => {
      const d = doc.data();
      trainersList.push({
        id: d.id || doc.id,
        name: d.name || d.displayName || 'Unnamed Coach',
        email: d.email || '',
        phone: d.phone || d.phoneNumber || 'N/A',
        specialization: d.specialization || 'Strength & Conditioning',
        bio: d.bio || 'Certified Trainer at Train Z',
        rating: Number(d.rating) || 5.0,
        activeClientsCount: Number(d.activeClientsCount) || 0,
        commissionRate: Number(d.commissionRate) || 70,
        monthlyEarnings: Number(d.monthlyEarnings) || 0,
        pendingPayout: Number(d.pendingPayout) || 0,
        status: (d.status as Trainer['status']) || (d.isApproved === false ? 'Pending Approval' : 'Active'),
        avatar: d.avatar || d.photoURL || 'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=200&auto=format&fit=crop&q=80',
        joinedDate: d.joinedDate || new Date().toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }),
        appliedDate: d.appliedDate || d.createdAt || d.joinedDate || new Date().toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }),
        experience: d.experience || 'Certified Coach',
        certifications: Array.isArray(d.certifications) ? d.certifications : (d.certification ? [d.certification] : ['NASM Certified']),
        approvedAt: d.approvedAt || '',
        rejectionReason: d.rejectionReason || '',
      } as Trainer);
    });
    callback(trainersList);
  }, (err) => {
    console.error('Firestore trainers listener error:', err);
  });
};

const isFunctionsUnavailable = (err: unknown): boolean => {
  const code = String((err as { code?: string })?.code || '').toLowerCase();
  const msg = String((err as { message?: string })?.message || '').toLowerCase();
  return (
    code.includes('internal') ||
    code.includes('not-found') ||
    code.includes('unavailable') ||
    code.includes('unimplemented') ||
    msg.includes('internal') ||
    msg.includes('failed to fetch') ||
    msg.includes('cors')
  );
};

const triggerTrainerStatusPush = (
  trainerId: string,
  status: 'APPROVED' | 'REJECTED' | 'CHANGES_REQUESTED' | 'SUSPENDED' | 'REACTIVATED',
  reason: string
) => {
  if (typeof window === 'undefined' || !auth?.currentUser) return;
  const apiBase =
    (process.env.NEXT_PUBLIC_NOTIFY_API_BASE_URL || 'https://trainz-otp.vercel.app').replace(/\/+$/, '');
  void (async () => {
    try {
      const idToken = await auth.currentUser?.getIdToken();
      if (!idToken) return;
      await fetch(`${apiBase}/api/notify-booking`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Accept: 'application/json',
          Authorization: `Bearer ${idToken}`,
        },
        body: JSON.stringify({
          type: 'TRAINER_STATUS',
          trainerId,
          status,
          reason,
        }),
      });
    } catch {
      // Non-blocking: Firestore status update already succeeded
    }
  })();
};

const writeAdminTrainerStatusDirect = async (
  id: string,
  verificationStatus: 'APPROVED' | 'REJECTED' | 'CHANGES_REQUESTED' | 'SUSPENDED',
  notes: string,
  commissionRate?: number,
  notifyStatus?: 'APPROVED' | 'REJECTED' | 'CHANGES_REQUESTED' | 'SUSPENDED' | 'REACTIVATED'
) => {
  if (!db) throw new Error('Firestore not initialized.');
  const isoNow = new Date().toISOString();
  const isApproved = verificationStatus === 'APPROVED';
  const statusMap = {
    APPROVED: 'Active',
    REJECTED: 'Rejected',
    CHANGES_REQUESTED: 'Changes Requested',
    SUSPENDED: 'Suspended',
  } as const;

  const profilePayload: Record<string, unknown> = {
    verificationStatus,
    isActive: isApproved,
    isApproved,
    isProfileCompleted: isApproved ? true : undefined,
    adminReviewNotes: notes,
    updatedAt: isoNow,
  };
  if (isApproved) {
    profilePayload.approvedAt = isoNow;
    const [profileSnap, userSnap] = await Promise.all([
      getDoc(doc(db, 'trainer_profiles', id)),
      getDoc(doc(db, 'users', id)),
    ]);
    const p = profileSnap.exists() ? (profileSnap.data() as Record<string, unknown>) : {};
    const u = userSnap.exists() ? (userSnap.data() as Record<string, unknown>) : {};

    const resolvedName =
      (typeof p.fullName === 'string' && p.fullName.trim()) ||
      (typeof p.displayName === 'string' && p.displayName.trim()) ||
      (typeof u.fullName === 'string' && u.fullName.trim()) ||
      (typeof u.displayName === 'string' && u.displayName.trim()) ||
      '';
    if (!p.fullName && resolvedName) profilePayload.fullName = resolvedName;
    if (!p.displayName && resolvedName) profilePayload.displayName = resolvedName;
    if (!p.gender && typeof u.gender === 'string' && u.gender.trim()) {
      profilePayload.gender = u.gender;
    }
    if (!p.trainsGenderPreference && !p.gender && !u.gender) {
      profilePayload.trainsGenderPreference = 'ANYONE';
    }
    if (!Array.isArray(p.specialties) || p.specialties.length === 0) {
      profilePayload.specialties = ['Strength & Conditioning'];
    }
    if (!Array.isArray(p.workingDays) || p.workingDays.length === 0) {
      profilePayload.workingDays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'];
    }
    if (typeof p.workingHours !== 'string' || !p.workingHours.trim()) {
      profilePayload.workingHours = '06:00 AM - 09:00 PM';
    }
  }
  if (verificationStatus === 'REJECTED') profilePayload.rejectionReason = notes;
  if (verificationStatus === 'CHANGES_REQUESTED') profilePayload.changesRequestedNotes = notes;
  if (verificationStatus === 'SUSPENDED') profilePayload.suspensionReason = notes;
  Object.keys(profilePayload).forEach(
    (k) => profilePayload[k] === undefined && delete profilePayload[k]
  );

  const userPayload: Record<string, unknown> = {
    role: 'TRAINER',
    verificationStatus,
    isApproved,
    onboarded: isApproved,
    isOnboarded: isApproved,
    status: isApproved ? 'ACTIVE' : verificationStatus,
    adminReviewNotes: notes,
    updatedAt: isoNow,
  };
  if (commissionRate != null) userPayload.commissionRate = Number(commissionRate) || 70;
  if (isApproved) userPayload.approvedAt = isoNow;
  if (verificationStatus === 'REJECTED') userPayload.rejectionReason = notes;

  await Promise.all([
    setDoc(doc(db, 'trainer_profiles', id), profilePayload, { merge: true }),
    setDoc(doc(db, 'users', id), userPayload, { merge: true }),
    setDoc(
      doc(db, COLLECTIONS.TRAINERS, id),
      {
        ...userPayload,
        status: statusMap[verificationStatus],
      },
      { merge: true }
    ),
  ]);

  triggerTrainerStatusPush(id, notifyStatus || verificationStatus, notes);
};

export const approveTrainerInFirestore = async (
  id: string,
  commissionRate: number = 70,
  expectedStatus?: string,
  reviewPendingChanges: boolean = false
) => {
  if (!isFirebaseConfigured()) throw new Error('Firebase not configured.');
  if (functions) {
    try {
      const fn = httpsCallable(functions, 'adminReviewTrainer');
      await fn({
        trainerId: id,
        action: 'APPROVE',
        reason: `Approved (commission ${Number(commissionRate) || 70}%)`,
        expectedStatus,
        reviewPendingChanges,
      });
      return;
    } catch (err) {
      if (!isFunctionsUnavailable(err)) throw err;
    }
  }
  // Temporary Spark-plan fallback (admin-only Firestore rules apply) until Cloud Functions are deployed on Blaze
  await writeAdminTrainerStatusDirect(
    id,
    'APPROVED',
    `Approved (commission ${Number(commissionRate) || 70}%)`,
    commissionRate
  );
};

export const rejectTrainerInFirestore = async (
  id: string,
  reason: string = 'Application declined',
  expectedStatus?: string
) => {
  if (!isFirebaseConfigured()) throw new Error('Firebase not configured.');
  if (functions) {
    try {
      const fn = httpsCallable(functions, 'adminReviewTrainer');
      await fn({
        trainerId: id,
        action: 'REJECT',
        reason,
        expectedStatus,
      });
      return;
    } catch (err) {
      if (!isFunctionsUnavailable(err)) throw err;
    }
  }
  await writeAdminTrainerStatusDirect(id, 'REJECTED', reason);
};

export const requestTrainerChangesInFirestore = async (
  id: string,
  notes: string,
  expectedStatus?: string,
  reviewPendingChanges: boolean = false
) => {
  if (!isFirebaseConfigured()) throw new Error('Firebase not configured.');
  if (functions) {
    try {
      const fn = httpsCallable(functions, 'adminReviewTrainer');
      await fn({
        trainerId: id,
        action: 'REQUEST_CHANGES',
        reason: notes,
        expectedStatus,
        reviewPendingChanges,
      });
      return;
    } catch (err) {
      if (!isFunctionsUnavailable(err)) throw err;
    }
  }
  await writeAdminTrainerStatusDirect(id, 'CHANGES_REQUESTED', notes);
};

export const setTrainerSuspensionInFirestore = async (
  id: string,
  action: 'SUSPEND' | 'REACTIVATE',
  reason: string
) => {
  if (!isFirebaseConfigured()) throw new Error('Firebase not configured.');
  if (functions) {
    try {
      const fn = httpsCallable(functions, 'adminSetTrainerSuspension');
      const res = await fn({ trainerId: id, action, reason });
      return res.data as { cancelledRequests?: number; flaggedBookings?: number };
    } catch (err) {
      if (!isFunctionsUnavailable(err)) throw err;
    }
  }
  await writeAdminTrainerStatusDirect(
    id,
    action === 'SUSPEND' ? 'SUSPENDED' : 'APPROVED',
    reason,
    undefined,
    action === 'SUSPEND' ? 'SUSPENDED' : 'REACTIVATED'
  );
  return { cancelledRequests: 0, flaggedBookings: 0 };
};

export const getSecureDocumentUrl = async (path: string): Promise<string> => {
  if (path.startsWith('http://') || path.startsWith('https://')) return path;
  if (!storage) throw new Error('Firebase Storage not initialized.');
  return getDownloadURL(ref(storage, path));
};

export const subscribeToTrainerPrivate = (
  trainerId: string,
  cb: (data: Record<string, unknown> | null) => void
): Unsubscribe => {
  if (!db || !isFirebaseConfigured()) return () => { };
  return onSnapshot(
    doc(db, 'trainer_private', trainerId),
    (snap) => cb(snap.exists() ? (snap.data() as Record<string, unknown>) : null),
    () => cb(null)
  );
};

export interface ClientSavedAddress {
  id: string;
  label: string;
  flatNo: string;
  building: string;
  area: string;
  city: string;
  pincode: string;
  landmark?: string;
  isDefault: boolean;
}

export const subscribeToClientAddresses = (
  clientId: string,
  cb: (addresses: ClientSavedAddress[]) => void
): Unsubscribe => {
  if (!db || !isFirebaseConfigured() || !clientId) return () => { };
  return onSnapshot(
    doc(db, 'users', clientId, 'settings', 'addresses'),
    (snap) => {
      if (!snap.exists()) {
        cb([]);
        return;
      }
      const data = snap.data() as Record<string, unknown>;
      const rawItems = data.items as Record<string, Record<string, unknown>> | undefined;
      const defaultId = String(data.defaultAddressId || '');
      if (!rawItems || typeof rawItems !== 'object') {
        cb([]);
        return;
      }
      const list: ClientSavedAddress[] = Object.entries(rawItems).map(([id, v]) => ({
        id,
        label: String(v?.label || 'Address'),
        flatNo: String(v?.flatNo || ''),
        building: String(v?.building || ''),
        area: String(v?.area || ''),
        city: String(v?.city || ''),
        pincode: String(v?.pincode || ''),
        landmark: v?.landmark ? String(v.landmark) : undefined,
        isDefault: defaultId ? id === defaultId : Boolean(v?.isDefault),
      }));
      list.sort((a, b) => Number(b.isDefault) - Number(a.isDefault));
      cb(list);
    },
    () => cb([])
  );
};

export const subscribeToTrainerSubmissions = (
  trainerId: string,
  cb: (items: Array<Record<string, unknown>>) => void
): Unsubscribe => {
  if (!db || !isFirebaseConfigured()) return () => { };
  const q = query(
    collection(db, 'trainer_profiles', trainerId, 'submissions'),
    orderBy('version', 'desc')
  );
  return onSnapshot(
    q,
    (snap) => cb(snap.docs.map((d) => ({ id: d.id, ...(d.data() as Record<string, unknown>) }))),
    () => cb([])
  );
};

export const subscribeToAdminAuditLogs = (
  cb: (logs: AdminAuditLog[]) => void
): Unsubscribe => {
  if (!db || !isFirebaseConfigured()) return () => { };
  const q = query(collection(db, 'admin_audit_logs'), orderBy('createdAt', 'desc'));
  return onSnapshot(
    q,
    (snap) => {
      cb(
        snap.docs.map((d) => {
          const data = d.data();
          return {
            id: d.id,
            adminUid: String(data.adminUid || ''),
            action: String(data.action || ''),
            targetType: String(data.targetType || ''),
            targetId: String(data.targetId || ''),
            previousStatus: String(data.previousStatus || ''),
            newStatus: String(data.newStatus || ''),
            reason: (data.reason as string | null) ?? null,
            createdAt: formatFirestoreTimestamp(data.createdAt),
          };
        })
      );
    },
    () => cb([])
  );
};

// Clients Table (Synced across Web `clients` and Mobile `users` + `client_profiles`)
export const saveClientToFirestore = async (client: Client) => {
  if (!db || !isFirebaseConfigured()) return;
  const isoNow = new Date().toISOString();
  const data = cleanUndefined({
    ...client,
    updatedAt: isoNow,
  });

  const userPayload = cleanUndefined({
    uid: client.id,
    role: 'CLIENT',
    displayName: client.name,
    name: client.name,
    email: client.email || undefined,
    phoneNumber: client.phone && client.phone !== 'N/A' ? client.phone : undefined,
    photoUrl: client.avatar || undefined,
    gender: client.gender || undefined,
    age: client.age,
    assignedTrainerId: client.assignedTrainerId || '',
    assignedTrainerName: client.assignedTrainerName || '',
    planId: client.planId || '',
    planName: client.planName || '',
    planAmount: Number(client.planAmount) || 0,
    billingCycle: client.billingCycle || 'Monthly',
    status: client.status === 'Expired' ? 'SUSPENDED' : 'ACTIVE',
    currentWeight: Number(client.currentWeight) || 0,
    targetWeight: Number(client.targetWeight) || 0,
    goal: client.fitnessGoal || undefined,
    updatedAt: isoNow,
  });

  const fitnessGoals =
    Array.isArray(client.fitnessGoals) && client.fitnessGoals.length > 0
      ? client.fitnessGoals
      : client.fitnessGoal
        ? client.fitnessGoal.split(',').map((s) => s.trim()).filter(Boolean)
        : undefined;

  const clientProfilePayload = cleanUndefined({
    uid: client.id,
    age: client.age,
    gymName: client.gymName,
    gymAddress: client.gymAddress,
    preferredWorkoutTime: client.preferredWorkoutTime,
    fitnessGoals,
    fitnessLevel: client.fitnessLevel,
    preferredTrainingTypes: client.preferredTrainingTypes,
    fitnessInterests: client.fitnessInterests,
    preferredCityId: client.preferredCityId,
    preferredTrainingLocation: client.preferredTrainingLocation,
    privateAddress: client.privateAddress,
    emergencyContact: client.emergencyContact,
    activePackageId: client.activePackageId || client.planId || undefined,
    updatedAt: isoNow,
  });

  await Promise.all([
    setDoc(doc(db, COLLECTIONS.CLIENTS, client.id), data, { merge: true }),
    setDoc(doc(db, 'users', client.id), userPayload, { merge: true }),
    setDoc(doc(db, 'client_profiles', client.id), clientProfilePayload, { merge: true }),
  ]);
};

export const deleteClientFromFirestore = async (id: string) => {
  if (!db || !isFirebaseConfigured()) return;
  await Promise.allSettled([
    deleteDoc(doc(db, COLLECTIONS.CLIENTS, id)),
    deleteDoc(doc(db, 'client_profiles', id)),
    deleteDoc(doc(db, 'users', id)),
  ]);
};

export const subscribeToClients = (callback: (clients: Client[]) => void): Unsubscribe | null => {
  if (!db || !isFirebaseConfigured()) return null;
  const colRef = collection(db, COLLECTIONS.CLIENTS);
  return onSnapshot(colRef, (snapshot) => {
    const clientsList: Client[] = [];
    snapshot.forEach((doc) => {
      const d = doc.data();
      clientsList.push({
        id: d.id || doc.id,
        name: d.name || d.displayName || 'New Member',
        email: d.email || '',
        phone: d.phone || d.phoneNumber || 'N/A',
        avatar: d.avatar || d.photoURL || 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200&auto=format&fit=crop&q=80',
        assignedTrainerId: d.assignedTrainerId || '',
        assignedTrainerName: d.assignedTrainerName || 'Unassigned',
        planId: d.planId || '',
        planName: d.planName || 'General Access',
        planAmount: Number(d.planAmount) || 50,
        billingCycle: d.billingCycle || 'Monthly',
        status: d.status || 'Active',
        startDate: d.startDate || new Date().toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }),
        renewDate: d.renewDate || 'In 30 days',
        fitnessGoal: d.fitnessGoal || 'General Fitness',
        currentWeight: Number(d.currentWeight) || 70,
        targetWeight: Number(d.targetWeight) || 65,
      } as Client);
    });
    callback(clientsList);
  }, (err) => {
    console.error('Firestore clients listener error:', err);
  });
};

// Plans Table (Synced across Web `plans` and Mobile `training_plans`)
function mapValidityToCycle(days?: number, cycle?: string): MembershipPlan['billingCycle'] {
  if (cycle === 'Monthly' || cycle === 'Quarterly' || cycle === 'Yearly') return cycle;
  if (typeof days === 'number') {
    if (days >= 180) return 'Yearly';
    if (days >= 60) return 'Quarterly';
  }
  return 'Monthly';
}

function mapCycleToValidityDays(cycle?: string): number {
  if (cycle === 'Yearly') return 365;
  if (cycle === 'Quarterly') return 90;
  return 30;
}

export const savePlanToFirestore = async (plan: MembershipPlan) => {
  if (!db || !isFirebaseConfigured()) return;
  const isoNow = new Date().toISOString();
  const data = {
    ...plan,
    updatedAt: isoNow,
  };
  const mobilePlanData = {
    id: plan.id,
    title: plan.name,
    name: plan.name,
    price: Number(plan.price) || 0,
    sessionsCount: plan.billingCycle === 'Yearly' ? 150 : plan.billingCycle === 'Quarterly' ? 78 : 26,
    validityDays: mapCycleToValidityDays(plan.billingCycle),
    sessionDurationMinutes: 60,
    description: plan.description || '',
    features: Array.isArray(plan.features) ? plan.features : [],
    popular: Boolean(plan.isPopular),
    isPopular: Boolean(plan.isPopular),
    isActive: plan.status !== 'Archived',
    isApproved: true,
    approvalStatus: 'APPROVED',
    isDeleted: false,
    updatedAt: isoNow,
  };

  await Promise.allSettled([
    setDoc(doc(db, COLLECTIONS.PLANS, plan.id), data, { merge: true }),
    setDoc(doc(db, 'training_plans', plan.id), mobilePlanData, { merge: true }),
  ]);
};

export const deletePlanFromFirestore = async (id: string) => {
  if (!db || !isFirebaseConfigured()) return;
  await Promise.allSettled([
    deleteDoc(doc(db, COLLECTIONS.PLANS, id)),
    setDoc(doc(db, 'training_plans', id), { isDeleted: true, isActive: false, updatedAt: new Date().toISOString() }, { merge: true }),
  ]);
};

export const subscribeToPlans = (callback: (plans: MembershipPlan[]) => void): Unsubscribe | null => {
  if (!db || !isFirebaseConfigured()) return null;
  let webPlans = new Map<string, MembershipPlan>();
  let mobilePlans = new Map<string, MembershipPlan>();

  const emitMerged = () => {
    const merged = new Map<string, MembershipPlan>();
    webPlans.forEach((p, id) => merged.set(id, p));
    mobilePlans.forEach((p, id) => merged.set(id, { ...(merged.get(id) || {}), ...p }));
    callback(Array.from(merged.values()));
  };

  const unsubWeb = onSnapshot(collection(db, COLLECTIONS.PLANS), (snapshot) => {
    webPlans = new Map();
    snapshot.forEach((docSnap) => {
      const d = docSnap.data();
      webPlans.set(docSnap.id, {
        id: d.id || docSnap.id,
        name: d.name || d.title || 'Training Plan',
        price: Number(d.price) || 0,
        billingCycle: mapValidityToCycle(d.validityDays, d.billingCycle),
        description: d.description || '',
        features: Array.isArray(d.features) ? d.features : (d.sessionsCount ? [`${d.sessionsCount} Guided Sessions`, `${d.validityDays || 30} Days Validity`] : []),
        activeClientsCount: Number(d.activeClientsCount) || 0,
        status: d.status === 'Archived' || d.isActive === false ? 'Archived' : 'Active',
        isPopular: Boolean(d.isPopular ?? d.popular),
      });
    });
    emitMerged();
  }, (err) => {
    console.error('Firestore plans listener error:', err);
  });

  const unsubMobile = onSnapshot(collection(db, 'training_plans'), (snapshot) => {
    mobilePlans = new Map();
    snapshot.forEach((docSnap) => {
      const d = docSnap.data();
      if (d.isDeleted === true) return;
      mobilePlans.set(docSnap.id, {
        id: d.id || docSnap.id,
        name: d.title || d.name || 'Training Plan',
        price: Number(d.price) || 0,
        billingCycle: mapValidityToCycle(d.validityDays, d.billingCycle),
        description: d.description || '',
        features: Array.isArray(d.features) && d.features.length > 0
          ? d.features
          : [
            `${d.sessionsCount || 1} Guided Session${(d.sessionsCount || 1) > 1 ? 's' : ''}`,
            `${d.validityDays || 30} Days Validity`,
            `${d.sessionDurationMinutes || 60} min / session`,
          ],
        activeClientsCount: Number(d.activeClientsCount) || 0,
        status: d.isActive === false ? 'Archived' : 'Active',
        isPopular: Boolean(d.popular ?? d.isPopular),
      });
    });
    emitMerged();
  }, (err) => {
    console.error('Firestore training_plans listener error:', err);
  });

  return () => {
    unsubWeb();
    unsubMobile();
  };
};

// Transactions Table (Synced across Web `transactions` and Mobile `payments`)
export const saveTransactionToFirestore = async (transaction: Transaction) => {
  if (!db || !isFirebaseConfigured()) return;
  const docRef = doc(db, COLLECTIONS.TRANSACTIONS, transaction.id);
  const data = {
    ...transaction,
    createdAt: new Date().toISOString(),
  };
  await setDoc(docRef, data, { merge: true });
};

export const subscribeToTransactions = (callback: (txns: Transaction[]) => void): Unsubscribe | null => {
  if (!db || !isFirebaseConfigured()) return null;
  let webTxns = new Map<string, Transaction>();
  let mobilePayments = new Map<string, Transaction>();

  const emitMerged = () => {
    const merged = new Map<string, Transaction>();
    mobilePayments.forEach((t, id) => merged.set(id, t));
    webTxns.forEach((t, id) => merged.set(id, t));
    callback(Array.from(merged.values()));
  };

  const unsubWeb = onSnapshot(collection(db, COLLECTIONS.TRANSACTIONS), (snapshot) => {
    webTxns = new Map();
    snapshot.forEach((docSnap) => {
      webTxns.set(docSnap.id, docSnap.data() as Transaction);
    });
    emitMerged();
  }, (err) => {
    console.error('Firestore transactions listener error:', err);
  });

  const unsubPayments = onSnapshot(collection(db, 'payments'), (snapshot) => {
    mobilePayments = new Map();
    snapshot.forEach((docSnap) => {
      const d = docSnap.data();
      const rawStatus = (d.status || '').toString().toUpperCase();
      const status: Transaction['status'] =
        rawStatus === 'SUCCESS' || rawStatus === 'COMPLETED' || rawStatus === 'PAID'
          ? 'Completed'
          : rawStatus === 'FAILED'
            ? 'Failed'
            : 'Pending';
      mobilePayments.set(docSnap.id, {
        id: d.id || docSnap.id,
        invoiceNumber: d.razorpayPaymentId || d.transactionId || `INV-${docSnap.id.slice(0, 8).toUpperCase()}`,
        date: formatFirestoreTimestamp(d.createdAt || d.paidAt || d.updatedAt),
        amount: Number(d.amount) || 0,
        type: 'Personal Training',
        category: 'inflow',
        status,
        clientId: d.clientId || '',
        clientName: d.clientName || 'Mobile App Client',
        trainerId: d.trainerId || '',
        trainerName: d.trainerName || '',
        paymentMethod: (d.paymentMethod || 'UPI') as Transaction['paymentMethod'],
        description: d.packageName || d.description || 'Mobile App Package Payment',
        notes: d.razorpayPaymentId ? `Razorpay ID: ${d.razorpayPaymentId}` : undefined,
      });
    });
    emitMerged();
  }, (err) => {
    console.error('Firestore payments listener error:', err);
  });

  return () => {
    unsubWeb();
    unsubPayments();
  };
};

// Bookings Table (Synced between Web Admin & Mobile `bookings` collection)
function mapBookingStatusToWeb(rawStatus: unknown): Booking['status'] {
  const s = (rawStatus || '').toString().trim().toUpperCase();
  if (s === 'COMPLETED' || s === 'CLOSED') return 'Closed';
  if (s.startsWith('CANCELLED') || s === 'REJECTED' || s === 'EXPIRED') return 'Cancelled';
  return 'Active';
}

function mapBookingStatusToMobile(webStatus: Booking['status']): string {
  if (webStatus === 'Closed') return 'COMPLETED';
  if (webStatus === 'Cancelled') return 'CANCELLED_ADMIN';
  return 'CONFIRMED';
}

export const saveBookingToFirestore = async (booking: Booking) => {
  if (!db || !isFirebaseConfigured()) return;
  const mobileStatus = mapBookingStatusToMobile(booking.status);
  const statusUpdate = {
    status: mobileStatus,
    webStatus: booking.status,
    updatedAt: new Date().toISOString(),
  };

  for (const col of ['fixed_broadcasts', 'direct_requests']) {
    const ref = doc(db, col, booking.id);
    const snap = await getDoc(ref);
    if (snap.exists()) {
      await setDoc(ref, statusUpdate, { merge: true });
      return;
    }
  }

  const docRef = doc(db, COLLECTIONS.BOOKINGS, booking.id);
  const data = {
    ...booking,
    ...statusUpdate,
  };
  await setDoc(docRef, data, { merge: true });
};

export const deleteBookingFromFirestore = async (id: string) => {
  if (!db || !isFirebaseConfigured()) return;
  await Promise.allSettled([
    deleteDoc(doc(db, COLLECTIONS.BOOKINGS, id)),
    deleteDoc(doc(db, 'fixed_broadcasts', id)),
    deleteDoc(doc(db, 'direct_requests', id)),
  ]);
};

function mapFirestoreBookingDoc(docId: string, d: Record<string, unknown>, isBroadcastDoc: boolean): Booking {
  const createdAtMs = toEpochMs(d.createdAt || d.reservedAt || d.updatedAt || d.sessionDate);
  const updatedAtMs = toEpochMs(d.updatedAt || d.createdAt || d.sessionDate);
  const dateVal = formatFirestoreTimestamp(d.sessionDate || d.date || d.createdAt);
  const rawTime = typeof d.time === 'string' ? d.time : '';
  const rawStart = String(d.startTime || rawTime.split('-')[0]?.trim() || '10:00 AM');
  const rawEnd = String(d.endTime || rawTime.split('-')[1]?.trim() || '11:00 AM');
  const startTime = formatTime12h(rawStart);
  const endTime = formatTime12h(rawEnd);
  const priceVal = Number(d.planPrice ?? d.packagePrice ?? d.amount ?? d.price) || 0;
  const wl = (d.workoutLocation && typeof d.workoutLocation === 'object')
    ? (d.workoutLocation as Record<string, unknown>)
    : undefined;
  const wlFull = wl ? String(wl.fullAddress || '').trim() : '';
  const wlAreaCity = wl
    ? [wl.area, wl.city].map((v) => String(v || '').trim()).filter(Boolean).join(', ')
    : '';
  const resolvedLocation = String(
    d.exactAddress ||
      wlFull ||
      wlAreaCity ||
      d.locationReference ||
      d.meetingLocation ||
      d.location ||
      'Client Workout Location'
  );
  const rawStatus = String(d.status || d.webStatus || 'CONFIRMED').trim().toUpperCase();
  const paymentStatus = String(d.paymentStatus || (rawStatus === 'CONFIRMED' || rawStatus === 'COMPLETED' ? 'COMPLETED' : 'PENDING')).trim().toUpperCase();

  return {
    id: String(d.id || docId),
    clientId: String(d.clientId || ''),
    clientName: String(d.clientName || (isBroadcastDoc ? 'Broadcast Client' : 'Unnamed Client')),
    clientAvatar: String(d.clientAvatar || d.clientPhotoUrl || 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200'),
    clientEmail: String(d.clientEmail || ''),
    clientPhone: optStr(d.clientPhone),
    trainerId: String(d.trainerId || ''),
    trainerName: String(d.trainerName || 'Unassigned Coach'),
    trainerAvatar: String(d.trainerAvatar || d.trainerPhotoUrl || 'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=200'),
    planId: String(d.planId || d.packageId || ''),
    planName: String(d.planName || d.packageName || d.plan || 'Personal Training Session'),
    planPrice: priceVal,
    amount: priceVal,
    sessionsCount: Number(d.sessionsCount ?? d.totalSessions) > 0 ? Number(d.sessionsCount ?? d.totalSessions) : undefined,
    validityDays: Number(d.validityDays ?? d.totalPackageDays) > 0 ? Number(d.validityDays ?? d.totalPackageDays) : undefined,
    fitnessGoal: optStr(d.fitnessGoal),
    sessionType: String(d.sessionType || d.workoutType || '1-on-1 Personal Training'),
    date: dateVal,
    startTime,
    endTime,
    time: `${startTime} – ${endTime}`,
    status: mapBookingStatusToWeb(d.webStatus || d.status),
    rawStatus,
    paymentStatus,
    duration: String(d.duration || '60 mins'),
    location: resolvedLocation,
    notes: String(d.notes || ''),
    createdAt: formatFirestoreTimestamp(d.createdAt || d.reservedAt || d.updatedAt),
    updatedAt: formatFirestoreTimestamp(d.updatedAt || d.createdAt),
    createdAtMs,
    updatedAtMs,
    createdTimeLabel: formatFirestoreDateTime(d.createdAt || d.reservedAt || d.updatedAt || d.sessionDate),
  };
}

export const subscribeToBookings = (callback: (bookings: Booking[]) => void): Unsubscribe | null => {
  if (!db || !isFirebaseConfigured()) return null;
  let primaryBookings: Record<string, Booking> = {};
  let broadcastBookings: Record<string, Booking> = {};
  let directBookings: Record<string, Booking> = {};

  const emitMerged = () => {
    const mergedById: Record<string, Booking> = {
      ...directBookings,
      ...broadcastBookings,
      ...primaryBookings,
    };
    const list = Object.values(mergedById);
    // Fixed newest-first order: newest bookings on top, older below
    list.sort((a, b) => {
      const aTime = a.createdAtMs || a.updatedAtMs || 0;
      const bTime = b.createdAtMs || b.updatedAtMs || 0;
      if (bTime !== aTime) return bTime - aTime;
      return b.id.localeCompare(a.id);
    });
    callback(list);
  };

  const unsubPrimary = onSnapshot(
    collection(db, COLLECTIONS.BOOKINGS),
    (snapshot) => {
      const next: Record<string, Booking> = {};
      snapshot.forEach((docSnap) => {
        const mapped = mapFirestoreBookingDoc(docSnap.id, docSnap.data() as Record<string, unknown>, false);
        next[mapped.id] = mapped;
      });
      primaryBookings = next;
      emitMerged();
    },
    (err) => {
      console.error('Firestore bookings listener error:', err);
    }
  );

  const unsubBroadcasts = onSnapshot(
    collection(db, 'fixed_broadcasts'),
    (snapshot) => {
      const next: Record<string, Booking> = {};
      snapshot.forEach((docSnap) => {
        const mapped = mapFirestoreBookingDoc(docSnap.id, docSnap.data() as Record<string, unknown>, true);
        next[mapped.id] = mapped;
      });
      broadcastBookings = next;
      emitMerged();
    },
    (err) => {
      console.warn('Firestore fixed_broadcasts listener notice:', err);
    }
  );

  const unsubDirect = onSnapshot(
    collection(db, 'direct_requests'),
    (snapshot) => {
      const next: Record<string, Booking> = {};
      snapshot.forEach((docSnap) => {
        const mapped = mapFirestoreBookingDoc(docSnap.id, docSnap.data() as Record<string, unknown>, false);
        next[mapped.id] = mapped;
      });
      directBookings = next;
      emitMerged();
    },
    (err) => {
      console.warn('Firestore direct_requests listener notice:', err);
    }
  );

  return () => {
    unsubPrimary();
    unsubBroadcasts();
    unsubDirect();
  };
};

function toEpochMs(ts: unknown): number {
  if (!ts) return 0;
  if (typeof ts === 'number' && Number.isFinite(ts)) return ts;
  if (ts instanceof Date) return Number.isNaN(ts.getTime()) ? 0 : ts.getTime();
  if (typeof ts === 'string') {
    const ms = Date.parse(ts);
    return Number.isNaN(ms) ? 0 : ms;
  }
  if (typeof ts === 'object' && ts !== null) {
    if ('toMillis' in ts && typeof (ts as { toMillis: () => number }).toMillis === 'function') {
      try {
        return (ts as { toMillis: () => number }).toMillis();
      } catch {
        return 0;
      }
    }
    if ('seconds' in ts) {
      const s = Number((ts as { seconds: unknown }).seconds) || 0;
      const ns = Number((ts as { nanoseconds?: unknown }).nanoseconds) || 0;
      return s * 1000 + Math.floor(ns / 1e6);
    }
  }
  return 0;
}

function formatFirestoreTimestamp(ts: unknown): string {
  const ms = toEpochMs(ts);
  if (ms > 0) {
    return new Date(ms).toLocaleDateString('en-IN', {
      day: 'numeric',
      month: 'short',
      year: 'numeric',
    });
  }
  if (typeof ts === 'string' && ts.trim()) return ts.trim();
  return '—';
}

function formatFirestoreDateTime(ts: unknown): string {
  const ms = toEpochMs(ts);
  if (ms <= 0) return '—';
  const d = new Date(ms);
  const datePart = d.toLocaleDateString('en-IN', {
    day: 'numeric',
    month: 'short',
    year: 'numeric',
  });
  const timePart = d.toLocaleTimeString('en-IN', {
    hour: '2-digit',
    minute: '2-digit',
    hour12: true,
  });
  return `${datePart} · ${timePart}`;
}

function formatTime12h(raw: string): string {
  const trimmed = raw.trim();
  if (!trimmed) return '—';
  if (/am|pm/i.test(trimmed)) return trimmed;
  const m = trimmed.match(/^(\d{1,2})(?::(\d{2}))?$/);
  if (!m) return trimmed;
  const h = Number(m[1]);
  const min = Number(m[2] ?? '0');
  if (!Number.isFinite(h) || h < 0 || h > 23) return trimmed;
  const period = h >= 12 ? 'PM' : 'AM';
  const h12 = h === 0 ? 12 : h > 12 ? h - 12 : h;
  return `${h12}:${String(min).padStart(2, '0')} ${period}`;
}

function computeAgeFromDob(dobVal: unknown): number | undefined {
  const ms = toEpochMs(dobVal);
  if (ms <= 0) return undefined;
  const dob = new Date(ms);
  const today = new Date();
  let years = today.getFullYear() - dob.getFullYear();
  if (
    today.getMonth() < dob.getMonth() ||
    (today.getMonth() === dob.getMonth() && today.getDate() < dob.getDate())
  ) {
    years--;
  }
  return years >= 12 && years <= 100 ? years : undefined;
}

const toStringArray = (val: unknown): string[] =>
  Array.isArray(val) ? val.map((item) => String(item).trim()).filter(Boolean) : [];

const strVal = (val: unknown): string => (typeof val === 'string' ? val : val != null ? String(val) : '');
const optStr = (val: unknown): string | undefined => {
  const s = strVal(val).trim();
  return s ? s : undefined;
};

const mapLiveTrainer = (
  docId: string,
  d: Record<string, unknown>,
  tp: Record<string, unknown>
): Trainer => {
  const createdTs = d.createdAt || tp.createdAt || tp.submittedAt || d.lastLoginAt || d.updatedAt;
  const submittedTs = tp.submittedAt || tp.createdAt || d.createdAt || d.updatedAt;
  const updatedTs = tp.updatedAt || d.updatedAt || d.lastLoginAt || d.createdAt;
  const createdAtMs = toEpochMs(createdTs);
  const submittedAtMs = toEpochMs(submittedTs);
  const updatedAtMs = toEpochMs(updatedTs);
  const dateStr = formatFirestoreTimestamp(createdTs);
  const appliedStr = formatFirestoreTimestamp(submittedTs);
  const joinedTimeLabel = formatFirestoreDateTime(submittedTs || createdTs);
  const avatarUrl =
    optStr(tp.photoUrl) ||
    optStr(d.photoUrl) ||
    optStr(d.photoURL) ||
    optStr(d.avatar) ||
    'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=200&auto=format&fit=crop&q=80';
  const emailStr = optStr(d.email) || optStr(tp.email) || '';
  const userName =
    optStr(tp.fullName) ||
    optStr(tp.trainerName) ||
    optStr(d.displayName) ||
    optStr(d.name) ||
    emailStr.split('@')[0] ||
    'New Coach';

  const rawVerStatus = strVal(tp.verificationStatus || d.verificationStatus).toUpperCase();
  const isApproved = rawVerStatus === 'APPROVED' || (rawVerStatus === '' && d.isApproved === true);
  const isSuspended = rawVerStatus === 'SUSPENDED';
  const isChangesRequested = rawVerStatus === 'CHANGES_REQUESTED';
  const isRejected = rawVerStatus === 'REJECTED' || d.status === 'REJECTED' || d.status === 'Rejected';

  // Coaches require Super Admin approval before becoming Active
  let status: Trainer['status'] = 'Pending Approval';
  if (isSuspended) {
    status = 'Suspended';
  } else if (isApproved) {
    status = 'Active';
  } else if (isChangesRequested) {
    status = 'Changes Requested';
  } else if (isRejected) {
    status = 'Rejected';
  } else if (d.status === 'On Leave' || d.status === 'ON_LEAVE') {
    status = 'On Leave';
  } else if (d.status === 'Inactive' || d.status === 'INACTIVE') {
    status = 'Inactive';
  }

  const specs = toStringArray(tp.specialties).length > 0
    ? toStringArray(tp.specialties)
    : toStringArray(d.specialties);

  const certs = toStringArray(tp.certifications).length > 0
    ? toStringArray(tp.certifications)
    : toStringArray(tp.certificationDocuments).length > 0
      ? toStringArray(tp.certificationDocuments)
      : toStringArray(d.certifications).length > 0
        ? toStringArray(d.certifications)
        : ['Certified Fitness Trainer'];

  const rawExp = tp.experienceYears ?? d.experienceYears ?? d.experience;
  const parsedExpNum = typeof rawExp === 'number' ? rawExp : Number(rawExp);
  const experienceYears = Number.isFinite(parsedExpNum) && parsedExpNum > 0 ? parsedExpNum : undefined;
  const expString =
    experienceYears !== undefined
      ? `${experienceYears} ${experienceYears === 1 ? 'Year' : 'Years'} Experience`
      : typeof rawExp === 'string' && rawExp.trim()
        ? rawExp
        : 'Certified Coach';

  return {
    id: docId,
    name: userName,
    email: emailStr,
    phone: optStr(tp.phoneNumber) || optStr(tp.mobileNumber) || optStr(d.phoneNumber) || optStr(d.phone) || 'N/A',
    specialization:
      specs[0] ||
      optStr(d.specialization) ||
      optStr(tp.profileTitle) ||
      optStr(d.profileTitle) ||
      'Personal Training',
    specialties: specs,
    bio: optStr(tp.bio) || optStr(d.bio) || 'Trainer enrolled via Train Z Mobile App',
    rating: Number(tp.ratingAvg ?? d.rating) || 5.0,
    totalReviews: Number(tp.totalReviews ?? d.totalReviews) || 0,
    activeClientsCount: Number(d.activeClientsCount) || 0,
    commissionRate: Number(d.commissionRate) || 70,
    monthlyEarnings: Number(d.monthlyEarnings) || 0,
    pendingPayout: Number(d.pendingPayout) || 0,
    status,
    verificationStatus: rawVerStatus || (isApproved ? 'APPROVED' : 'PENDING_REVIEW'),
    hasPendingChanges: Boolean(tp.hasPendingChanges),
    submissionVersion: Number(tp.submissionVersion) || 0,
    avatar: avatarUrl,
    joinedDate: dateStr,
    appliedDate: appliedStr,
    joinedTimeLabel,
    createdAtMs,
    submittedAtMs,
    updatedAtMs,
    experience: expString,
    experienceYears,
    certifications: certs,
    approvedAt: d.approvedAt || tp.approvedAt ? formatFirestoreTimestamp(d.approvedAt || tp.approvedAt) : '',
    rejectionReason: optStr(d.rejectionReason) || optStr(tp.adminReviewNotes) || '',
    changesRequestedNotes: optStr(tp.changesRequestedNotes) || '',
    suspensionReason: optStr(tp.suspensionReason) || '',
    // Synced Flutter TrainerProfileModel & UserModel fields
    category: optStr(tp.category),
    gender: optStr(tp.gender) || optStr(d.gender),
    trainsGenderPreference: optStr(tp.trainsGenderPreference),
    dateOfBirth: optStr(tp.dateOfBirth) || optStr(d.dateOfBirth),
    hourlyRate: Number(tp.hourlyRate) > 0 ? Number(tp.hourlyRate) : undefined,
    languages: toStringArray(tp.languages),
    clientTypes: toStringArray(tp.clientTypes),
    trainingGoals: toStringArray(tp.trainingGoals),
    trainingMethods: toStringArray(tp.trainingMethods),
    trainingApproach: optStr(tp.trainingApproach),
    professionalExperience: optStr(tp.professionalExperience),
    trainsAtHome: typeof tp.trainsAtHome === 'boolean' ? tp.trainsAtHome : undefined,
    trainsAtGym: typeof tp.trainsAtGym === 'boolean' ? tp.trainsAtGym : undefined,
    otherTrainingLocations: toStringArray(tp.otherTrainingLocations),
    serviceAreas: toStringArray(tp.serviceAreas),
    workingDays: toStringArray(tp.workingDays),
    workingHours: optStr(tp.workingHours),
    primaryGymName: optStr(tp.primaryGymName),
    primaryGymAddress: optStr(tp.primaryGymAddress),
    activeLocationName: optStr(tp.activeLocationName),
    activeLocationAddress: optStr(tp.activeLocationAddress),
    travelRadiusKm: typeof tp.travelRadiusKm === 'number' ? tp.travelRadiusKm : undefined,
    profileCompletionScore: typeof tp.profileCompletionScore === 'number' ? tp.profileCompletionScore : undefined,
    isProfileCompleted: typeof tp.isProfileCompleted === 'boolean' ? tp.isProfileCompleted : undefined,
    submittedAt: tp.submittedAt ? formatFirestoreTimestamp(tp.submittedAt) : undefined,
    isActive: typeof tp.isActive === 'boolean' ? tp.isActive : undefined,
    cityId: optStr(tp.cityId),
  };
};

// ================= LIVE REAL-TIME MOBILE APP SYNC =================
// Listens directly to /users, /trainer_profiles, and /client_profiles where mobile app writes Google/ID/Pass logins
export const subscribeToLiveUsers = (
  callback: (data: { trainers: Trainer[]; clients: Client[] }) => void,
  onError?: (err: unknown) => void
): Unsubscribe | null => {
  if (!db || !isFirebaseConfigured()) return null;
  try {
    let latestUsers = new Map<string, Record<string, unknown>>();
    let latestProfiles = new Map<string, Record<string, unknown>>();
    let latestClientProfiles = new Map<string, Record<string, unknown>>();

    const rebuildAndEmit = () => {
      const trainersList: Trainer[] = [];
      const clientsList: Client[] = [];
      const processedUids = new Set<string>();

      // 1. Process all documents in /users
      latestUsers.forEach((d, docId) => {
        processedUids.add(docId);
        const tp = latestProfiles.get(docId) || {};
        const cp = latestClientProfiles.get(docId) || {};
        const rawRole = strVal(d.role || tp.category).trim().toUpperCase();
        if (rawRole === 'ADMIN' || rawRole === 'SUPERADMIN') return;

        const isTrainer =
          rawRole === 'TRAINER' ||
          rawRole === 'COACH' ||
          rawRole === 'ADVANCED_TRAINER' ||
          d.isTrainer === true ||
          d.userType === 'trainer' ||
          latestProfiles.has(docId) ||
          (Array.isArray(d.specialties) && d.specialties.length > 0) ||
          (Array.isArray(tp.specialties) && tp.specialties.length > 0) ||
          Boolean(d.profileTitle) ||
          Boolean(tp.profileTitle);

        if (isTrainer) {
          trainersList.push(mapLiveTrainer(docId, d, tp));
        } else {
          // User is a Client (merge /users + /client_profiles)
          const createdTs = d.createdAt || cp.createdAt || d.lastLoginAt || d.updatedAt;
          const updatedTs = d.updatedAt || cp.updatedAt || d.lastLoginAt || d.createdAt;
          const createdAtMs = toEpochMs(createdTs);
          const updatedAtMs = toEpochMs(updatedTs);
          const dateStr = formatFirestoreTimestamp(createdTs);
          const joinedTimeLabel = formatFirestoreDateTime(createdTs);
          const avatarUrl =
            optStr(d.photoUrl) ||
            optStr(d.photoURL) ||
            optStr(d.avatar) ||
            'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200&auto=format&fit=crop&q=80';
          const emailStr = optStr(d.email) || '';
          const userName = optStr(d.displayName) || optStr(d.name) || emailStr.split('@')[0] || 'New Member';
          const fitnessGoals = toStringArray(cp.fitnessGoals);
          const cpGoal = fitnessGoals.length > 0 ? fitnessGoals.join(', ') : undefined;
          const resolvedAge =
            Number(d.age ?? cp.age) > 0
              ? Number(d.age ?? cp.age)
              : computeAgeFromDob(cp.dateOfBirth ?? d.dateOfBirth);
          const isOnboarded = Boolean(d.onboarded ?? d.isOnboarded) ||
            (Boolean(resolvedAge) && Boolean(optStr(d.gender)) && Boolean(optStr(cp.preferredWorkoutTime)));
          const billingCycleRaw = optStr(d.billingCycle);
          const billingCycle: Client['billingCycle'] =
            billingCycleRaw === 'Quarterly' || billingCycleRaw === 'Yearly' ? billingCycleRaw : 'Monthly';

          clientsList.push({
            id: docId,
            name: userName,
            email: emailStr,
            phone: optStr(d.phoneNumber) || optStr(d.phone) || 'N/A',
            avatar: avatarUrl,
            assignedTrainerId: optStr(d.assignedTrainerId) || '',
            assignedTrainerName: optStr(d.assignedTrainerName) || 'Unassigned',
            planId: optStr(d.planId) || optStr(cp.activePackageId) || '',
            planName:
              optStr(d.planName) ||
              (optStr(cp.activePackageId)
                ? 'Active Package'
                : (isOnboarded ? 'Profile Complete' : 'Setup Incomplete')),
            planAmount: Number(d.planAmount) || 0,
            billingCycle,
            status: d.status === 'ACTIVE' || d.status === 'Active' || isOnboarded ? 'Active' : 'Pending Payment',
            startDate: dateStr,
            joinedTimeLabel,
            createdAtMs,
            updatedAtMs,
            renewDate: optStr(d.renewDate) || 'Active',
            fitnessGoal: cpGoal || optStr(d.goal) || optStr(cp.fitnessLevel) || optStr(d.fitnessLevel) || '',
            currentWeight: Number(d.currentWeight) || 0,
            targetWeight: Number(d.targetWeight) || 0,
            // Synced Flutter ClientProfileModel & UserModel fields
            age: resolvedAge,
            gender: optStr(d.gender),
            dateOfBirth: cp.dateOfBirth ? formatFirestoreTimestamp(cp.dateOfBirth) : undefined,
            preferredWorkoutTime: optStr(cp.preferredWorkoutTime),
            fitnessGoals,
            fitnessLevel: optStr(cp.fitnessLevel) || optStr(d.fitnessLevel),
            preferredTrainingTypes: toStringArray(cp.preferredTrainingTypes),
            fitnessInterests: toStringArray(cp.fitnessInterests),
            preferredCityId: optStr(cp.preferredCityId),
            preferredTrainingLocation: optStr(cp.preferredTrainingLocation),
            privateAddress: optStr(cp.privateAddress),
            emergencyContact: optStr(cp.emergencyContact),
            activePackageId: optStr(cp.activePackageId),
            favoriteTrainerIds: toStringArray(cp.favoriteTrainerIds),
            isOnboarded,
            isEmailVerified: Boolean(d.isEmailVerified),
            createdAt: d.createdAt ? formatFirestoreTimestamp(d.createdAt) : undefined,
            updatedAt: d.updatedAt ? formatFirestoreTimestamp(d.updatedAt) : undefined,
          });
        }
      });

      // 2. Also include any trainer_profiles that might have been created without a matching /users doc
      latestProfiles.forEach((tp, docId) => {
        if (!processedUids.has(docId)) {
          trainersList.push(mapLiveTrainer(docId, {}, tp));
        }
      });

      // Fixed newest-first order: newest signups & applications on top, older below
      trainersList.sort((a, b) => {
        const aTime = a.submittedAtMs || a.createdAtMs || a.updatedAtMs || 0;
        const bTime = b.submittedAtMs || b.createdAtMs || b.updatedAtMs || 0;
        if (bTime !== aTime) return bTime - aTime;
        return a.name.toLowerCase().localeCompare(b.name.toLowerCase());
      });

      // Fixed newest-first order: newest clients on top, older below
      clientsList.sort((a, b) => {
        const aTime = a.createdAtMs || a.updatedAtMs || 0;
        const bTime = b.createdAtMs || b.updatedAtMs || 0;
        if (bTime !== aTime) return bTime - aTime;
        return a.name.toLowerCase().localeCompare(b.name.toLowerCase());
      });

      callback({ trainers: trainersList, clients: clientsList });
    };

    const unsubUsers = onSnapshot(collection(db, 'users'), (snap) => {
      latestUsers = new Map();
      snap.forEach((doc) => latestUsers.set(doc.id, doc.data()));
      rebuildAndEmit();
    }, (err) => {
      console.error('Firestore users real-time stream error:', err);
      onError?.(err);
    });

    const unsubProfiles = onSnapshot(collection(db, 'trainer_profiles'), (snap) => {
      latestProfiles = new Map();
      snap.forEach((doc) => latestProfiles.set(doc.id, doc.data()));
      rebuildAndEmit();
    }, (err) => {
      console.error('Firestore trainer_profiles stream error:', err);
      onError?.(err);
    });

    const unsubClientProfiles = onSnapshot(collection(db, 'client_profiles'), (snap) => {
      latestClientProfiles = new Map();
      snap.forEach((doc) => latestClientProfiles.set(doc.id, doc.data()));
      rebuildAndEmit();
    }, (err) => {
      console.error('Firestore client_profiles stream error:', err);
      onError?.(err);
    });

    return () => {
      unsubUsers();
      unsubProfiles();
      unsubClientProfiles();
    };
  } catch (e) {
    console.error('Error starting live users listener:', e);
    return null;
  }
};

// Backwards compatibility alias
export const subscribeToUsersCollection = (
  onTrainerFound: (trainer: Trainer) => void,
  onClientFound: (client: Client) => void
): Unsubscribe | null => {
  return subscribeToLiveUsers(({ trainers, clients }) => {
    trainers.forEach(onTrainerFound);
    clients.forEach(onClientFound);
  });
};
