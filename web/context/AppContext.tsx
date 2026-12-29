'use client';

import React, { createContext, useContext, useState, useEffect, useCallback, useRef } from 'react';
import { 
  AdminUser, 
  AdminAuditLog,
  Trainer, 
  TrainerStatus,
  Client, 
  Transaction, 
  MembershipPlan,
  PaymentMethod,
  PaymentStatus,
  Booking,
  BookingStatus
} from '@/types';
import { auth, isFirebaseConfigured, firebaseConfig } from '@/lib/firebase';
import { 
  saveTrainerToFirestore, 
  deleteTrainerFromFirestore, 
  saveClientToFirestore, 
  deleteClientFromFirestore, 
  savePlanToFirestore, 
  deletePlanFromFirestore, 
  subscribeToPlans,
  saveTransactionToFirestore, 
  subscribeToTransactions,
  saveBookingToFirestore,
  deleteBookingFromFirestore,
  subscribeToBookings,
  approveTrainerInFirestore,
  rejectTrainerInFirestore,
  requestTrainerChangesInFirestore,
  setTrainerSuspensionInFirestore,
  subscribeToAdminAuditLogs,
  subscribeToLiveUsers,
  loginWithFirebase,
  loginWithGooglePopup,
  registerSuperAdminWithFirebase,
  logoutWithFirebase,
  subscribeToAuth,
  verifyCurrentUserIsAdmin
} from '@/lib/firebaseServices';

interface AppContextType {
  admin: AdminUser | null;
  isAuthenticated: boolean;
  authChecking: boolean;
  authError: string | null;
  login: (id: string, pass: string) => Promise<{ success: boolean; message?: string }>;
  loginWithGoogle: () => Promise<{ success: boolean; message?: string }>;
  refreshAdminSession: () => Promise<{ success: boolean; message?: string }>;
  registerAdmin: (name: string, email: string, pass: string) => Promise<{ success: boolean; message?: string }>;
  logout: () => void;
  
  // Firebase Status
  isFirebaseActive: boolean;
  firebaseProjectId: string;
  syncStatus: 'live' | 'auth_required' | 'permission_denied' | 'offline';
  syncError: string | null;

  // Trainers
  trainers: Trainer[];
  addTrainer: (trainerData: {
    name: string;
    email: string;
    phone: string;
    specialization: string;
    bio: string;
    commissionRate: number;
    avatar?: string;
    status?: TrainerStatus;
    experience?: string;
    certifications?: string[];
  }) => void;
  updateTrainer: (id: string, updates: Partial<Trainer>) => void;
  deleteTrainer: (id: string) => void;
  approveTrainer: (id: string, commissionRate?: number, expectedStatus?: string, reviewPendingChanges?: boolean) => Promise<void>;
  rejectTrainer: (id: string, reason?: string, expectedStatus?: string) => Promise<void>;
  requestTrainerChanges: (id: string, notes: string, expectedStatus?: string, reviewPendingChanges?: boolean) => Promise<void>;
  suspendTrainer: (id: string, reason: string) => Promise<{ cancelledRequests?: number; flaggedBookings?: number }>;
  reactivateTrainer: (id: string, reason: string) => Promise<void>;
  auditLogs: AdminAuditLog[];
  payTrainer: (trainerId: string, amount: number, paymentMethod: PaymentMethod) => void;
  
  // Clients
  clients: Client[];
  addClient: (clientData: {
    name: string;
    email: string;
    phone: string;
    assignedTrainerId: string;
    planId: string;
    fitnessGoal: string;
    currentWeight: number;
    targetWeight: number;
  }) => void;
  updateClient: (id: string, updates: Partial<Client>) => void;
  deleteClient: (id: string) => void;

  // Plans
  plans: MembershipPlan[];
  addPlan: (planData: {
    name: string;
    price: number;
    billingCycle: 'Monthly' | 'Quarterly' | 'Yearly';
    description: string;
    features: string[];
    isPopular?: boolean;
  }) => void;
  updatePlan: (id: string, updates: Partial<MembershipPlan>) => void;
  deletePlan: (id: string) => void;

  // Transactions
  transactions: Transaction[];
  addTransaction: (data: {
    amount: number;
    type: Transaction['type'];
    category: 'inflow' | 'outflow';
    status: PaymentStatus;
    clientId?: string;
    clientName?: string;
    trainerId?: string;
    trainerName?: string;
    paymentMethod: PaymentMethod;
    description: string;
    notes?: string;
  }) => void;
  updateTransactionStatus: (id: string, status: PaymentStatus) => void;

  // Bookings
  bookings: Booking[];
  addBooking: (bookingData: {
    clientId?: string;
    clientName: string;
    trainerId?: string;
    trainerName: string;
    planId?: string;
    planName?: string;
    planPrice?: number;
    amount?: number;
    sessionType: string;
    date: string;
    startTime?: string;
    endTime?: string;
    time: string;
    status?: BookingStatus;
    duration?: string;
    location?: string;
    notes?: string;
  }) => void;
  updateBookingStatus: (id: string, status: BookingStatus) => void;
  deleteBooking: (id: string) => void;

  resetAllData: () => void;
}

const buildAdminClaimMissingMessage = (identity: string, uid: string): string =>
  `Signed in as ${identity} (UID: ${uid}), but Firebase Auth ADMIN custom claims are missing. Firestore rules require { role: "ADMIN", admin: true } custom claims — a users/${uid} role field alone is blocked. Run in backend/functions: GOOGLE_APPLICATION_CREDENTIALS=/path/to/serviceAccount.json npx ts-node scripts/audit-and-grant-admins.ts --apply --uids=${uid} — then click Refresh Access.`;

const buildLiveAdminUser = (fbUser: {
  uid: string;
  email?: string | null;
  displayName?: string | null;
  photoURL?: string | null;
}, fallbackEmail = 'admin@trainz.com'): AdminUser => ({
  id: fbUser.uid,
  username: fbUser.email?.split('@')[0] || 'admin',
  name: fbUser.displayName || 'Super Admin',
  email: fbUser.email || fallbackEmail,
  role: 'superadmin',
  avatar: fbUser.photoURL || 'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=200&auto=format&fit=crop&q=80',
  lastLogin: new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
});

const AppContext = createContext<AppContextType | undefined>(undefined);

export const AppProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [admin, setAdmin] = useState<AdminUser | null>({
    id: 'ADM-01',
    username: 'admin',
    name: 'Super Admin',
    email: 'admin@trainz.com',
    role: 'superadmin',
    avatar: 'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=200&auto=format&fit=crop&q=80',
    lastLogin: 'Live',
  });
  const [isAuthenticated, setIsAuthenticated] = useState<boolean>(true);
  const [authChecking, setAuthChecking] = useState<boolean>(false);
  const [authError, setAuthError] = useState<string | null>(null);

  // Real data state (starts completely empty - no demo mock pre-fills)
  const [trainers, setTrainers] = useState<Trainer[]>([]);
  const [clients, setClients] = useState<Client[]>([]);
  const [plans, setPlans] = useState<MembershipPlan[]>([]);
  const [transactions, setTransactions] = useState<Transaction[]>([]);
  const [bookings, setBookings] = useState<Booking[]>([]);
  const [auditLogs, setAuditLogs] = useState<AdminAuditLog[]>([]);

  const [isFirebaseActive] = useState<boolean>(() => isFirebaseConfigured());
  const [syncStatus, setSyncStatus] = useState<'live' | 'auth_required' | 'permission_denied' | 'offline'>('offline');
  const [syncError, setSyncError] = useState<string | null>(null);
  const startDataListenersRef = useRef<(() => void) | null>(null);

  // Load saved session on mount (deferred via microtask to avoid synchronous setState in effect)
  useEffect(() => {
    queueMicrotask(() => {
      try {
        const configured = isFirebaseConfigured();
        if (!configured) {
          const savedAuth = localStorage.getItem('trainz_is_auth');
          const savedAdmin = localStorage.getItem('trainz_admin');
          if (savedAuth === 'true') {
            setIsAuthenticated(true);
            if (savedAdmin) setAdmin(JSON.parse(savedAdmin));
          }
          setAuthChecking(false);
        }
        const savedTrainers = localStorage.getItem('trainz_trainers');
        const savedClients = localStorage.getItem('trainz_clients');
        const savedPlans = localStorage.getItem('trainz_plans');
        const savedTransactions = localStorage.getItem('trainz_transactions');
        const savedBookings = localStorage.getItem('trainz_bookings');

        if (savedTrainers) {
          try {
            const parsed = JSON.parse(savedTrainers);
            setTrainers(Array.isArray(parsed) ? parsed.filter((t: Trainer) => !t.id?.startsWith('TRN-0') && !t.id?.startsWith('MOCK-')) : []);
          } catch {}
        }
        if (savedClients) {
          try {
            const parsed = JSON.parse(savedClients);
            setClients(Array.isArray(parsed) ? parsed.filter((c: Client) => !c.id?.startsWith('CLI-0') && !c.id?.startsWith('MOCK-')) : []);
          } catch {}
        }
        if (savedPlans) {
          try {
            const parsed = JSON.parse(savedPlans);
            setPlans(Array.isArray(parsed) ? parsed : []);
          } catch {}
        }
        if (savedTransactions) {
          try {
            const parsed = JSON.parse(savedTransactions);
            setTransactions(Array.isArray(parsed) ? parsed.filter((tx: Transaction) => !tx.id?.startsWith('TXN-0') && !tx.id?.startsWith('MOCK-')) : []);
          } catch {}
        }
        if (savedBookings) {
          try {
            const parsed = JSON.parse(savedBookings);
            setBookings(Array.isArray(parsed) ? parsed.filter((b: Booking) => !b.id?.startsWith('BKG-0') && !b.id?.startsWith('MOCK-')) : []);
          } catch {}
        }
      } catch (e) {
        console.error('Error loading stored Train Z state', e);
      }
    });
  }, []);

  // Firebase Real-time listeners (strictly gated on verified ADMIN Firebase Auth)
  useEffect(() => {
    if (isFirebaseActive) {
      let unsubLiveUsers: (() => void) | null = null;
      let unsubPlans: (() => void) | null = null;
      let unsubTransactions: (() => void) | null = null;
      let unsubBookings: (() => void) | null = null;
      let unsubAuditLogs: (() => void) | null = null;
      let cancelled = false;

      const stopDataListeners = () => {
        unsubLiveUsers?.();
        unsubPlans?.();
        unsubTransactions?.();
        unsubBookings?.();
        unsubAuditLogs?.();
        unsubLiveUsers = null;
        unsubPlans = null;
        unsubTransactions = null;
        unsubBookings = null;
        unsubAuditLogs = null;
      };

      const startDataListeners = () => {
        stopDataListeners();

        // 1. Real-time Live Users stream (/users, /trainer_profiles, /client_profiles)
        unsubLiveUsers = subscribeToLiveUsers(
          ({ trainers: mobileTrainers, clients: mobileClients }) => {
            setSyncStatus('live');
            setSyncError(null);
            setTrainers(mobileTrainers);
            setClients(mobileClients);
            localStorage.setItem('trainz_trainers', JSON.stringify(mobileTrainers));
            localStorage.setItem('trainz_clients', JSON.stringify(mobileClients));
          },
          (err: unknown) => {
            const code = (err as { code?: string })?.code || '';
            const msg = (err as { message?: string })?.message || 'Permission denied';
            if (code === 'permission-denied' || msg.toLowerCase().includes('permission')) {
              const fbUser = auth?.currentUser;
              setSyncStatus('permission_denied');
              setSyncError(
                fbUser
                  ? buildAdminClaimMissingMessage(fbUser.email || fbUser.uid, fbUser.uid)
                  : 'Firestore rejected read access. Firebase Auth ADMIN custom claim is required.'
              );
            }
          }
        );

        // 2. Plans listener
        unsubPlans = subscribeToPlans((livePlans) => {
          setPlans(livePlans);
          localStorage.setItem('trainz_plans', JSON.stringify(livePlans));
        });

        // 3. Transactions listener
        unsubTransactions = subscribeToTransactions((liveTxns) => {
          setTransactions(liveTxns);
          localStorage.setItem('trainz_transactions', JSON.stringify(liveTxns));
        });

        // 4. Bookings listener
        unsubBookings = subscribeToBookings((liveBookings) => {
          setBookings(liveBookings);
          localStorage.setItem('trainz_bookings', JSON.stringify(liveBookings));
        });

        // 5. Audit logs listener
        unsubAuditLogs = subscribeToAdminAuditLogs((logs) => {
          setAuditLogs(logs);
        });
      };

      startDataListenersRef.current = startDataListeners;

      const unsubAuth = subscribeToAuth(async (user) => {
        if (cancelled) return;
        if (!user) {
          stopDataListeners();
          setIsAuthenticated(true);
          setAuthError(null);
          setSyncStatus('auth_required');
          setSyncError('Click "Sign in with Google" to connect live Firestore data without an ID/password screen.');
          setAuthChecking(false);
          return;
        }

        const isAdminUser = await verifyCurrentUserIsAdmin(user, true);
        if (cancelled) return;

        if (!isAdminUser) {
          stopDataListeners();
          setIsAuthenticated(true);
          setSyncStatus('permission_denied');
          const msg = buildAdminClaimMissingMessage(user.email || user.uid, user.uid);
          setAuthError(msg);
          setSyncError(msg);
          setAuthChecking(false);
          return;
        }

        const liveAdmin = buildLiveAdminUser(user);
        setAdmin(liveAdmin);
        setIsAuthenticated(true);
        setAuthError(null);
        localStorage.setItem('trainz_is_auth', 'true');
        localStorage.setItem('trainz_admin', JSON.stringify(liveAdmin));
        setSyncStatus('live');
        setSyncError(null);
        startDataListeners();
        setAuthChecking(false);
      });

      return () => {
        cancelled = true;
        startDataListenersRef.current = null;
        unsubAuth?.();
        stopDataListeners();
      };
    }
  }, []);

  const persist = (key: string, data: unknown) => {
    try {
      localStorage.setItem(key, typeof data === 'string' ? data : JSON.stringify(data));
    } catch (e) {
      console.error('Error persisting state', e);
    }
  };

  // ---------------- AUTHENTICATION ----------------
  const login = async (id: string, pass: string): Promise<{ success: boolean; message?: string }> => {
    const trimmedId = id.trim();
    const trimmedPass = pass.trim();

    if (!trimmedId || !trimmedPass) {
      return { success: false, message: 'Please provide both your ID / email and password.' };
    }

    // Try Firebase Authentication first (strictly required when Firebase is configured)
    if (isFirebaseConfigured()) {
      try {
        const userCredential = await loginWithFirebase(trimmedId, trimmedPass);
        const fbUser = userCredential.user;
        const isAdminUser = await verifyCurrentUserIsAdmin(fbUser, true);
        if (!isAdminUser) {
          const msg = buildAdminClaimMissingMessage(fbUser.email || fbUser.uid, fbUser.uid);
          setAuthError(msg);
          setSyncStatus('permission_denied');
          setSyncError(msg);
          return { success: false, message: msg };
        }
        const liveAdmin = buildLiveAdminUser(fbUser, trimmedId);
        setAdmin(liveAdmin);
        setIsAuthenticated(true);
        setAuthError(null);
        persist('trainz_is_auth', 'true');
        persist('trainz_admin', liveAdmin);
        return { success: true };
      } catch (err: unknown) {
        console.warn('Firebase login attempt:', err);
        const errCode = (err as { code?: string })?.code;
        if (errCode === 'auth/invalid-credential' || errCode === 'auth/wrong-password' || errCode === 'auth/user-not-found' || errCode === 'auth/invalid-email') {
          return { success: false, message: 'Invalid Firebase email or password. Use your Firebase Admin email (or create an account and set role = "ADMIN" in users/{uid}).' };
        }
        const msg = err instanceof Error ? err.message : 'Firebase login failed.';
        return { success: false, message: msg };
      }
    }

    // Offline / Local Super Admin Fallback
    if (
      (trimmedId.toLowerCase() === 'admin' || trimmedId.toLowerCase() === 'admin@trainz.com') && 
      (trimmedPass === 'admin123' || trimmedPass === 'admin')
    ) {
      const fallbackAdmin: AdminUser = {
        id: 'ADM-01',
        username: 'admin',
        name: 'Super Admin',
        email: 'admin@trainz.com',
        role: 'superadmin',
        avatar: 'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=200&auto=format&fit=crop&q=80',
        lastLogin: new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
      };
      setAdmin(fallbackAdmin);
      setIsAuthenticated(true);
      persist('trainz_is_auth', 'true');
      persist('trainz_admin', fallbackAdmin);
      return { success: true };
    }

    return { 
      success: false, 
      message: 'Invalid credentials. If you have not created your Firebase account yet, switch to "Create Super Admin" below.' 
    };
  };

  const loginWithGoogle = async (): Promise<{ success: boolean; message?: string }> => {
    if (!isFirebaseConfigured()) {
      return { success: false, message: 'Firebase is not configured.' };
    }
    try {
      const cred = await loginWithGooglePopup();
      const fbUser = cred.user;
      const isAdminUser = await verifyCurrentUserIsAdmin(fbUser, true);
      if (!isAdminUser) {
        const msg = buildAdminClaimMissingMessage(fbUser.email || fbUser.uid, fbUser.uid);
        setSyncStatus('permission_denied');
        setSyncError(msg);
        setAuthError(msg);
        return { success: false, message: msg };
      }
      const liveAdmin = buildLiveAdminUser(fbUser);
      setAdmin(liveAdmin);
      setAuthError(null);
      setSyncStatus('live');
      setSyncError(null);
      persist('trainz_is_auth', 'true');
      persist('trainz_admin', liveAdmin);
      startDataListenersRef.current?.();
      return { success: true };
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : 'Google sign-in failed.';
      setSyncError(msg);
      return { success: false, message: msg };
    }
  };

  const refreshAdminSession = async (): Promise<{ success: boolean; message?: string }> => {
    if (!isFirebaseConfigured() || !auth?.currentUser) {
      return loginWithGoogle();
    }
    try {
      const fbUser = auth.currentUser;
      const isAdminUser = await verifyCurrentUserIsAdmin(fbUser, true);
      if (!isAdminUser) {
        const msg = buildAdminClaimMissingMessage(fbUser.email || fbUser.uid, fbUser.uid);
        setSyncStatus('permission_denied');
        setSyncError(msg);
        setAuthError(msg);
        return { success: false, message: msg };
      }
      const liveAdmin = buildLiveAdminUser(fbUser);
      setAdmin(liveAdmin);
      setAuthError(null);
      setSyncStatus('live');
      setSyncError(null);
      persist('trainz_is_auth', 'true');
      persist('trainz_admin', liveAdmin);
      startDataListenersRef.current?.();
      return { success: true };
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : 'Failed to refresh admin session.';
      setSyncError(msg);
      return { success: false, message: msg };
    }
  };

  const registerAdmin = async (name: string, email: string, pass: string): Promise<{ success: boolean; message?: string }> => {
    if (!isFirebaseConfigured()) {
      return { success: false, message: 'Firebase is not connected in .env.local' };
    }

    try {
      const userCredential = await registerSuperAdminWithFirebase(email.trim(), pass.trim(), name.trim());
      const fbUser = userCredential.user;
      const isAdminUser = await verifyCurrentUserIsAdmin(fbUser, true);
      if (!isAdminUser) {
        const msg = buildAdminClaimMissingMessage(fbUser.email || fbUser.uid, fbUser.uid);
        setAuthError(msg);
        return { success: false, message: msg };
      }
      const liveAdmin = {
        ...buildLiveAdminUser(fbUser, email.trim()),
        name: name.trim() || 'Super Admin',
      };
      setAdmin(liveAdmin);
      setIsAuthenticated(true);
      setAuthError(null);
      persist('trainz_is_auth', 'true');
      persist('trainz_admin', liveAdmin);
      return { success: true };
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : 'Registration failed';
      return { success: false, message: msg };
    }
  };

  const logout = async () => {
    try {
      await logoutWithFirebase();
    } catch (e) {
      console.warn('Firebase logout warning:', e);
    }
    setAdmin(null);
    setIsAuthenticated(false);
    setAuthError(null);
    persist('trainz_is_auth', 'false');
    localStorage.removeItem('trainz_admin');
  };

  // ---------------- TRAINER ACTIONS ----------------
  const addTrainer = (data: {
    name: string;
    email: string;
    phone: string;
    specialization: string;
    bio: string;
    commissionRate: number;
    avatar?: string;
    status?: TrainerStatus;
    experience?: string;
    certifications?: string[];
  }) => {
    const idSuffix = Math.floor(1000 + Math.random() * 9000);
    const newId = `TRN-${idSuffix}`;
    const newTrainer: Trainer = {
      id: newId,
      name: data.name,
      email: data.email,
      phone: data.phone,
      specialization: data.specialization,
      bio: data.bio || 'Certified fitness trainer at Train Z.',
      rating: 5.0,
      activeClientsCount: 0,
      commissionRate: Number(data.commissionRate) || 70,
      monthlyEarnings: 0,
      pendingPayout: 0,
      status: data.status || 'Active',
      avatar: data.avatar || 'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=200&auto=format&fit=crop&q=80',
      joinedDate: new Date().toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }),
      appliedDate: new Date().toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }),
      experience: data.experience || '5+ Years Professional Coaching',
      certifications: data.certifications || ['NASM Certified Personal Trainer', 'CPR / AED Certified'],
    };

    const updated = [newTrainer, ...trainers];
    setTrainers(updated);
    persist('trainz_trainers', updated);
    saveTrainerToFirestore(newTrainer).catch(e => console.warn('Firestore write error:', e));
  };

  const updateTrainer = (id: string, updates: Partial<Trainer>) => {
    const updated = trainers.map(t => {
      if (t.id === id) {
        const modified = { ...t, ...updates };
        saveTrainerToFirestore(modified).catch(e => console.warn('Firestore update error:', e));
        return modified;
      }
      return t;
    });
    setTrainers(updated);
    persist('trainz_trainers', updated);
  };

  const deleteTrainer = (id: string) => {
    const updated = trainers.filter(t => t.id !== id);
    setTrainers(updated);
    persist('trainz_trainers', updated);
    deleteTrainerFromFirestore(id).catch(e => console.warn('Firestore delete error:', e));
  };

  const approveTrainer = async (
    id: string,
    commissionRate: number = 70,
    expectedStatus?: string,
    reviewPendingChanges: boolean = false
  ) => {
    await approveTrainerInFirestore(id, commissionRate, expectedStatus, reviewPendingChanges);
  };

  const rejectTrainer = async (
    id: string,
    reason: string = 'Application declined',
    expectedStatus?: string
  ) => {
    await rejectTrainerInFirestore(id, reason, expectedStatus);
  };

  const requestTrainerChanges = async (
    id: string,
    notes: string,
    expectedStatus?: string,
    reviewPendingChanges: boolean = false
  ) => {
    await requestTrainerChangesInFirestore(id, notes, expectedStatus, reviewPendingChanges);
  };

  const suspendTrainer = async (id: string, reason: string) => {
    return await setTrainerSuspensionInFirestore(id, 'SUSPEND', reason);
  };

  const reactivateTrainer = async (id: string, reason: string) => {
    await setTrainerSuspensionInFirestore(id, 'REACTIVATE', reason);
  };

  const payTrainer = (trainerId: string, amount: number, paymentMethod: PaymentMethod) => {
    const trainer = trainers.find(t => t.id === trainerId);
    if (!trainer) return;

    const idSuffix = Math.floor(1000 + Math.random() * 9000);
    const newTxn: Transaction = {
      id: `TXN-${idSuffix}`,
      invoiceNumber: `INV-${new Date().getFullYear()}-${idSuffix}`,
      date: new Date().toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }) + ' ' + new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
      amount: amount,
      type: 'Trainer Payout',
      category: 'outflow',
      status: 'Completed',
      trainerId: trainer.id,
      trainerName: trainer.name,
      paymentMethod: paymentMethod,
      description: `Trainer Commission Payout to ${trainer.name}`,
      notes: `Settled via Super Admin Payout Portal`,
    };

    const updatedTxns = [newTxn, ...transactions];
    setTransactions(updatedTxns);
    persist('trainz_transactions', updatedTxns);
    saveTransactionToFirestore(newTxn).catch(e => console.warn('Firestore write error:', e));

    const updatedTrainers = trainers.map(t => {
      if (t.id === trainerId) {
        const modified = {
          ...t,
          pendingPayout: Math.max(0, t.pendingPayout - amount),
          monthlyEarnings: t.monthlyEarnings + amount,
        };
        saveTrainerToFirestore(modified).catch(e => console.warn('Firestore update error:', e));
        return modified;
      }
      return t;
    });
    setTrainers(updatedTrainers);
    persist('trainz_trainers', updatedTrainers);
  };

  // ---------------- CLIENT ACTIONS ----------------
  const addClient = (data: {
    name: string;
    email: string;
    phone: string;
    assignedTrainerId: string;
    planId: string;
    fitnessGoal: string;
    currentWeight: number;
    targetWeight: number;
  }) => {
    const trainer = trainers.find(t => t.id === data.assignedTrainerId);
    const trainerName = trainer ? trainer.name : 'Unassigned';

    const plan = plans.find(p => p.id === data.planId);
    const planName = plan ? plan.name : 'Custom Plan';
    const planAmount = plan ? plan.price : 99;
    const billingCycle = plan ? plan.billingCycle : 'Monthly';

    const idSuffix = Math.floor(1000 + Math.random() * 9000);
    const newId = `CLT-${idSuffix}`;

    const newClient: Client = {
      id: newId,
      name: data.name,
      email: data.email,
      phone: data.phone,
      avatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200&auto=format&fit=crop&q=80',
      assignedTrainerId: data.assignedTrainerId || '',
      assignedTrainerName: trainerName,
      planId: data.planId || '',
      planName: planName,
      planAmount: planAmount,
      billingCycle: billingCycle,
      status: 'Active',
      startDate: new Date().toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }),
      renewDate: 'In 30 days',
      fitnessGoal: data.fitnessGoal || 'General Fitness',
      currentWeight: Number(data.currentWeight) || 70,
      targetWeight: Number(data.targetWeight) || 65,
    };

    const updatedClients = [newClient, ...clients];
    setClients(updatedClients);
    persist('trainz_clients', updatedClients);
    saveClientToFirestore(newClient).catch(e => console.warn('Firestore write error:', e));

    if (trainer) {
      const updatedTrainers = trainers.map(t => {
        if (t.id === trainer.id) {
          const mod = { ...t, activeClientsCount: t.activeClientsCount + 1 };
          saveTrainerToFirestore(mod).catch(e => console.warn('Firestore update error:', e));
          return mod;
        }
        return t;
      });
      setTrainers(updatedTrainers);
      persist('trainz_trainers', updatedTrainers);
    }

    if (plan) {
      const updatedPlans = plans.map(p => {
        if (p.id === plan.id) {
          const mod = { ...p, activeClientsCount: p.activeClientsCount + 1 };
          savePlanToFirestore(mod).catch(e => console.warn('Firestore update error:', e));
          return mod;
        }
        return p;
      });
      setPlans(updatedPlans);
      persist('trainz_plans', updatedPlans);
    }

    // Record initial revenue transaction
    const initialTxn: Transaction = {
      id: `TXN-${idSuffix}`,
      invoiceNumber: `INV-${new Date().getFullYear()}-${idSuffix}`,
      date: new Date().toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }) + ' ' + new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
      amount: planAmount,
      type: 'Membership',
      category: 'inflow',
      status: 'Completed',
      clientId: newId,
      clientName: data.name,
      trainerId: data.assignedTrainerId,
      trainerName: trainerName,
      paymentMethod: 'Credit Card',
      description: `New Enrollment: ${planName}`,
    };
    const updatedTxns = [initialTxn, ...transactions];
    setTransactions(updatedTxns);
    persist('trainz_transactions', updatedTxns);
    saveTransactionToFirestore(initialTxn).catch(e => console.warn('Firestore write error:', e));
  };

  const updateClient = (id: string, updates: Partial<Client>) => {
    const updated = clients.map(c => {
      if (c.id === id) {
        const mod = { ...c, ...updates };
        saveClientToFirestore(mod).catch(e => console.warn('Firestore update error:', e));
        return mod;
      }
      return c;
    });
    setClients(updated);
    persist('trainz_clients', updated);
  };

  const deleteClient = (id: string) => {
    const updated = clients.filter(c => c.id !== id);
    setClients(updated);
    persist('trainz_clients', updated);
    deleteClientFromFirestore(id).catch(e => console.warn('Firestore delete error:', e));
  };

  // ---------------- PLAN ACTIONS ----------------
  const addPlan = (data: {
    name: string;
    price: number;
    billingCycle: 'Monthly' | 'Quarterly' | 'Yearly';
    description: string;
    features: string[];
    isPopular?: boolean;
  }) => {
    const idSuffix = Math.floor(100 + Math.random() * 900);
    const newPlan: MembershipPlan = {
      id: `PLAN-${idSuffix}`,
      name: data.name,
      price: Number(data.price),
      billingCycle: data.billingCycle,
      description: data.description,
      features: data.features.length ? data.features : ['Gym Access', 'Trainer Guidance'],
      activeClientsCount: 0,
      status: 'Active',
      isPopular: !!data.isPopular,
    };

    const updated = [...plans, newPlan];
    setPlans(updated);
    persist('trainz_plans', updated);
    savePlanToFirestore(newPlan).catch(e => console.warn('Firestore write error:', e));
  };

  const updatePlan = (id: string, updates: Partial<MembershipPlan>) => {
    const updated = plans.map(p => {
      if (p.id === id) {
        const mod = { ...p, ...updates };
        savePlanToFirestore(mod).catch(e => console.warn('Firestore update error:', e));
        return mod;
      }
      return p;
    });
    setPlans(updated);
    persist('trainz_plans', updated);
  };

  const deletePlan = (id: string) => {
    const updated = plans.filter(p => p.id !== id);
    setPlans(updated);
    persist('trainz_plans', updated);
    deletePlanFromFirestore(id).catch(e => console.warn('Firestore delete error:', e));
  };

  // ---------------- TRANSACTION ACTIONS ----------------
  const addTransaction = (data: {
    amount: number;
    type: Transaction['type'];
    category: 'inflow' | 'outflow';
    status: PaymentStatus;
    clientId?: string;
    clientName?: string;
    trainerId?: string;
    trainerName?: string;
    paymentMethod: PaymentMethod;
    description: string;
    notes?: string;
  }) => {
    const idSuffix = Math.floor(1000 + Math.random() * 9000);
    const newTxn: Transaction = {
      id: `TXN-${idSuffix}`,
      invoiceNumber: `INV-${new Date().getFullYear()}-${idSuffix}`,
      date: new Date().toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }) + ' ' + new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
      ...data,
    };

    const updated = [newTxn, ...transactions];
    setTransactions(updated);
    persist('trainz_transactions', updated);
    saveTransactionToFirestore(newTxn).catch(e => console.warn('Firestore write error:', e));
  };

  const updateTransactionStatus = (id: string, status: PaymentStatus) => {
    const updated = transactions.map(t => {
      if (t.id === id) {
        const mod = { ...t, status };
        saveTransactionToFirestore(mod).catch(e => console.warn('Firestore update error:', e));
        return mod;
      }
      return t;
    });
    setTransactions(updated);
    persist('trainz_transactions', updated);
  };

  // ---------------- BOOKING ACTIONS ----------------
  const addBooking = (data: {
    clientId?: string;
    clientName: string;
    trainerId?: string;
    trainerName: string;
    planId?: string;
    planName?: string;
    planPrice?: number;
    amount?: number;
    sessionType: string;
    date: string;
    startTime?: string;
    endTime?: string;
    time: string;
    status?: BookingStatus;
    duration?: string;
    location?: string;
    notes?: string;
  }) => {
    const idSuffix = Math.floor(1000 + Math.random() * 9000);
    const calculatedPrice = Number(data.planPrice ?? data.amount ?? 50);

    const newBooking: Booking = {
      id: `BKG-${idSuffix}`,
      clientId: data.clientId || '',
      clientName: data.clientName,
      clientAvatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200',
      trainerId: data.trainerId || '',
      trainerName: data.trainerName,
      trainerAvatar: 'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=200',
      planId: data.planId || '',
      planName: data.planName || 'Standard Session',
      planPrice: calculatedPrice,
      amount: calculatedPrice,
      sessionType: data.sessionType || '1-on-1 Personal Training',
      date: data.date,
      startTime: data.startTime || data.time.split('-')[0]?.trim() || '10:00 AM',
      endTime: data.endTime || data.time.split('-')[1]?.trim() || '11:00 AM',
      time: data.time || '10:00 AM - 11:00 AM',
      status: data.status || 'Active',
      duration: data.duration || '60 mins',
      location: data.location || 'Client Workout Location',
      notes: data.notes || '',
      createdAt: new Date().toISOString(),
      updatedAt: new Date().toISOString(),
    };

    const updated = [newBooking, ...bookings];
    setBookings(updated);
    persist('trainz_bookings', updated);
    saveBookingToFirestore(newBooking).catch(e => console.warn('Firestore booking save error:', e));
  };

  const updateBookingStatus = (id: string, status: BookingStatus) => {
    const updated = bookings.map(b => {
      if (b.id === id) {
        const mod = { ...b, status, updatedAt: new Date().toISOString() };
        saveBookingToFirestore(mod).catch(e => console.warn('Firestore booking update error:', e));
        return mod;
      }
      return b;
    });
    setBookings(updated);
    persist('trainz_bookings', updated);
  };

  const deleteBooking = (id: string) => {
    const updated = bookings.filter(b => b.id !== id);
    setBookings(updated);
    persist('trainz_bookings', updated);
    deleteBookingFromFirestore(id).catch(e => console.warn('Firestore booking delete error:', e));
  };

  const resetAllData = () => {
    setTrainers([]);
    setClients([]);
    setPlans([]);
    setTransactions([]);
    setBookings([]);
    localStorage.removeItem('trainz_trainers');
    localStorage.removeItem('trainz_clients');
    localStorage.removeItem('trainz_plans');
    localStorage.removeItem('trainz_transactions');
    localStorage.removeItem('trainz_bookings');
  };

  return (
    <AppContext.Provider
      value={{
        admin,
        isAuthenticated,
        authChecking,
        authError,
        login,
        loginWithGoogle,
        refreshAdminSession,
        registerAdmin,
        logout,
        isFirebaseActive,
        firebaseProjectId: firebaseConfig.projectId,
        syncStatus,
        syncError,
        trainers,
        addTrainer,
        updateTrainer,
        deleteTrainer,
        approveTrainer,
        rejectTrainer,
        requestTrainerChanges,
        suspendTrainer,
        reactivateTrainer,
        auditLogs,
        payTrainer,
        clients,
        addClient,
        updateClient,
        deleteClient,
        plans,
        addPlan,
        updatePlan,
        deletePlan,
        transactions,
        addTransaction,
        updateTransactionStatus,
        bookings,
        addBooking,
        updateBookingStatus,
        deleteBooking,
        resetAllData,
      }}
    >
      {children}
    </AppContext.Provider>
  );
};

export const useApp = () => {
  const context = useContext(AppContext);
  if (!context) {
    throw new Error('useApp must be used within an AppProvider');
  }
  return context;
};
