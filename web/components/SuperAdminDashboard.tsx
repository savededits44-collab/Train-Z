'use client';

import React, { useState, useEffect, useMemo } from 'react';
import { useApp } from '@/context/AppContext';
import { Trainer, TrainerStatus, Client } from '@/types';
import {
  Users,
  Award,
  LogOut,
  Search,
  Trash2,
  Eye,
  CheckCircle2,
  Clock,
  AlertCircle,
  Filter,
  Calendar,
  CalendarCheck,
  MapPin,
  ShieldCheck,
  ArrowDownWideNarrow,
  Phone,
  Sparkles,
} from 'lucide-react';
import { FirebaseSetupModal } from './modals/FirebaseSetupModal';
import { ReviewTrainerModal } from './modals/ReviewTrainerModal';
import { ViewClientModal } from './modals/ViewClientModal';

type Tab = 'bookings' | 'requests' | 'trainers' | 'clients';

const NAV_ITEMS: { id: Tab; icon: React.ElementType; label: string }[] = [
  { id: 'bookings', icon: CalendarCheck, label: 'Bookings' },
  { id: 'requests', icon: ShieldCheck, label: 'Trainer Requests' },
  { id: 'trainers', icon: Award, label: 'Trainers' },
  { id: 'clients', icon: Users, label: 'Clients' },
];

const formatInr = (amount: number): string => {
  const n = Math.round(Number(amount) || 0);
  return `₹${n.toLocaleString('en-IN')}`;
};

function BookingStatusBadge({
  status,
  rawStatus,
  trainerName,
}: {
  status: string;
  rawStatus?: string;
  trainerName?: string;
}) {
  const raw = (rawStatus || '').toUpperCase();
  if (raw === 'RESERVED' || raw === 'PENDING') {
    const isUnassigned = !trainerName || trainerName === 'Unassigned Coach';
    return (
      <span className="inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full text-[11px] font-semibold bg-amber-50 text-amber-800 border border-amber-200">
        <span className="w-1.5 h-1.5 rounded-full bg-amber-500" />
        {raw === 'RESERVED'
          ? 'Coach Assigned · Hold'
          : isUnassigned
            ? 'Pending Broadcast'
            : 'Pending'}
      </span>
    );
  }
  if (status === 'Active') {
    return (
      <span className="inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full text-[11px] font-semibold bg-[#111111] text-[#B2FF59]">
        <span className="w-1.5 h-1.5 rounded-full bg-[#B2FF59]" />
        Confirmed
      </span>
    );
  }
  if (status === 'Closed') {
    return (
      <span className="inline-flex items-center gap-1 px-2.5 py-0.5 rounded-full text-[11px] font-semibold bg-emerald-50 text-emerald-700 border border-emerald-200">
        <CheckCircle2 className="w-3 h-3" />
        Completed
      </span>
    );
  }
  return (
    <span className="inline-flex items-center px-2.5 py-0.5 rounded-full text-[11px] font-semibold bg-red-50 text-red-600 border border-red-200">
      Cancelled
    </span>
  );
}

function NewestOrderBadge() {
  return (
    <div
      className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl bg-[#F5F6F8] border border-gray-200/80 text-[11px] font-semibold text-gray-700 shrink-0"
      title="Fixed sort: newest signups, requests, and bookings always stay on top"
    >
      <ArrowDownWideNarrow className="w-3.5 h-3.5 text-[#111111]" />
      <span>Order: Newest First</span>
    </div>
  );
}

export const SuperAdminDashboard: React.FC = () => {
  const {
    admin,
    logout,
    loginWithGoogle,
    refreshAdminSession,
    isFirebaseActive,
    syncStatus,
    syncError,
    trainers,
    updateTrainer,
    deleteTrainer,
    clients,
    deleteClient,
    bookings,
    updateBookingStatus,
    deleteBooking,
  } = useApp();

  const [activeTab, setActiveTab] = useState<Tab>('bookings');

  // Real-time ticking clock
  const [currentDateTime, setCurrentDateTime] = useState<Date | null>(null);
  useEffect(() => {
    queueMicrotask(() => setCurrentDateTime(new Date()));
    const interval = setInterval(() => {
      setCurrentDateTime(new Date());
    }, 1000);
    return () => clearInterval(interval);
  }, []);

  const formattedLiveDate = currentDateTime
    ? currentDateTime.toLocaleDateString('en-IN', {
        weekday: 'short',
        day: 'numeric',
        month: 'short',
        year: 'numeric',
      })
    : '';

  const formattedLiveTime = currentDateTime
    ? currentDateTime.toLocaleTimeString('en-IN', {
        hour: '2-digit',
        minute: '2-digit',
        second: '2-digit',
        hour12: true,
      })
    : '';

  // Modals
  const [isFirebaseModalOpen, setIsFirebaseModalOpen] = useState(false);
  const [selectedTrainerForReview, setSelectedTrainerForReview] = useState<Trainer | null>(null);
  const [selectedClientForView, setSelectedClientForView] = useState<Client | null>(null);

  // Filters (newest-first ordering is fixed across all 4 sections)
  const [bookingSearch, setBookingSearch] = useState('');
  const [bookingStatusFilter, setBookingStatusFilter] = useState<'ALL' | 'Active' | 'Closed' | 'Cancelled'>('ALL');

  const [requestSearch, setRequestSearch] = useState('');
  const [requestFilter, setRequestFilter] = useState<'ALL' | 'Pending Approval' | 'Changes Requested'>('ALL');

  const [trainerSearch, setTrainerSearch] = useState('');
  const [trainerStatusFilter, setTrainerStatusFilter] = useState<'ALL' | 'Active' | 'Suspended' | 'Rejected'>('ALL');
  const [trainerSpecFilter, setTrainerSpecFilter] = useState('ALL');

  const [clientSearch, setClientSearch] = useState('');
  const [clientOnboardingFilter, setClientOnboardingFilter] = useState<'ALL' | 'onboarded' | 'pending'>('ALL');

  // Split incoming trainer requests from verified/roster coaches
  const trainerRequests = useMemo(() => {
    return trainers
      .filter((t) => t.status === 'Pending Approval' || t.status === 'Changes Requested' || t.hasPendingChanges)
      .sort((a, b) => {
        const diff = (b.submittedAtMs || b.createdAtMs || b.updatedAtMs || 0) -
          (a.submittedAtMs || a.createdAtMs || a.updatedAtMs || 0);
        if (diff !== 0) return diff;
        return a.name.localeCompare(b.name);
      });
  }, [trainers]);

  const rosterTrainers = useMemo(() => {
    return trainers
      .filter((t) => t.status !== 'Pending Approval')
      .sort((a, b) => {
        const diff = (b.createdAtMs || b.submittedAtMs || b.updatedAtMs || 0) -
          (a.createdAtMs || a.submittedAtMs || a.updatedAtMs || 0);
        if (diff !== 0) return diff;
        return a.name.localeCompare(b.name);
      });
  }, [trainers]);

  const uniqueSpecializations = useMemo(
    () => Array.from(new Set(rosterTrainers.map((t) => t.specialization).filter(Boolean))),
    [rosterTrainers]
  );

  // ── 1. Bookings (Fixed Newest First) ──
  const sortedBookings = useMemo(() => {
    const q = bookingSearch.toLowerCase().trim();
    return bookings
      .filter((b) => {
        const matchesSearch =
          !q ||
          (b.id || '').toLowerCase().includes(q) ||
          (b.clientName || '').toLowerCase().includes(q) ||
          (b.clientPhone || '').toLowerCase().includes(q) ||
          (b.trainerName || '').toLowerCase().includes(q) ||
          (b.planName || '').toLowerCase().includes(q) ||
          (b.location || '').toLowerCase().includes(q);
        const matchesStatus = bookingStatusFilter === 'ALL' || b.status === bookingStatusFilter;
        return matchesSearch && matchesStatus;
      })
      .sort((a, b) => {
        const diff = (b.createdAtMs || b.updatedAtMs || 0) - (a.createdAtMs || a.updatedAtMs || 0);
        if (diff !== 0) return diff;
        return b.id.localeCompare(a.id);
      });
  }, [bookings, bookingSearch, bookingStatusFilter]);

  // ── 2. Trainer Requests (Fixed Newest First) ──
  const sortedRequests = useMemo(() => {
    const q = requestSearch.toLowerCase().trim();
    return trainerRequests.filter((t) => {
      const matchesSearch =
        !q ||
        (t.name || '').toLowerCase().includes(q) ||
        (t.email || '').toLowerCase().includes(q) ||
        (t.phone || '').toLowerCase().includes(q) ||
        (t.specialization || '').toLowerCase().includes(q) ||
        (t.specialties || []).some((s) => s.toLowerCase().includes(q));
      const matchesFilter = requestFilter === 'ALL' || t.status === requestFilter;
      return matchesSearch && matchesFilter;
    });
  }, [trainerRequests, requestSearch, requestFilter]);

  // ── 3. Trainers Roster (Fixed Newest First) ──
  const sortedTrainers = useMemo(() => {
    const q = trainerSearch.toLowerCase().trim();
    return rosterTrainers.filter((t) => {
      const matchesSearch =
        !q ||
        (t.name || '').toLowerCase().includes(q) ||
        (t.email || '').toLowerCase().includes(q) ||
        (t.phone || '').toLowerCase().includes(q) ||
        (t.specialization || '').toLowerCase().includes(q) ||
        (t.specialties || []).some((s) => s.toLowerCase().includes(q)) ||
        (t.cityId || '').toLowerCase().includes(q);
      const matchesStatus = trainerStatusFilter === 'ALL' || t.status === trainerStatusFilter;
      const matchesSpec =
        trainerSpecFilter === 'ALL' ||
        t.specialization === trainerSpecFilter ||
        (t.specialties || []).includes(trainerSpecFilter);
      return matchesSearch && matchesStatus && matchesSpec;
    });
  }, [rosterTrainers, trainerSearch, trainerStatusFilter, trainerSpecFilter]);

  // ── 4. Clients (Fixed Newest First) ──
  const sortedClients = useMemo(() => {
    const q = clientSearch.toLowerCase().trim();
    return [...clients]
      .filter((c) => {
        const matchesSearch =
          !q ||
          (c.name || '').toLowerCase().includes(q) ||
          (c.email || '').toLowerCase().includes(q) ||
          (c.phone || '').toLowerCase().includes(q) ||
          (c.preferredCityId || '').toLowerCase().includes(q) ||
          (c.preferredWorkoutTime || '').toLowerCase().includes(q) ||
          (c.fitnessGoal || '').toLowerCase().includes(q);
        const matchesOnboarding =
          clientOnboardingFilter === 'ALL'
            ? true
            : clientOnboardingFilter === 'onboarded'
              ? Boolean(c.isOnboarded)
              : !c.isOnboarded;
        return matchesSearch && matchesOnboarding;
      })
      .sort((a, b) => {
        const diff = (b.createdAtMs || b.updatedAtMs || 0) - (a.createdAtMs || a.updatedAtMs || 0);
        if (diff !== 0) return diff;
        return a.name.localeCompare(b.name);
      });
  }, [clients, clientSearch, clientOnboardingFilter]);

  const tabMeta: Record<Tab, { title: string; subtitle: string }> = {
    bookings: {
      title: 'Bookings',
      subtitle: 'Live client sessions, schedules, workout locations & payment status',
    },
    requests: {
      title: 'Trainer Requests',
      subtitle: 'Review new coach signups, credentials & working hours in real time',
    },
    trainers: {
      title: 'Trainers',
      subtitle: 'Approved coaches, live working hours, specialties & account controls',
    },
    clients: {
      title: 'Clients',
      subtitle: 'Registered members, preferred workout times, saved addresses & goals',
    },
  };

  if (!currentDateTime) {
    return (
      <div className="flex h-screen bg-[#F8F9FB] items-center justify-center">
        <div className="flex items-center gap-2.5 text-gray-600 text-xs font-semibold">
          <div className="w-7 h-7 rounded-lg bg-[#111111] flex items-center justify-center font-black text-[#B2FF59] text-sm">
            Z
          </div>
          <span>Loading Train Z Admin...</span>
        </div>
      </div>
    );
  }

  return (
    <div className="flex h-screen bg-[#F8F9FB] overflow-hidden text-xs sm:text-sm text-[#111111]">
      {/* ── Left Sidebar ── */}
      <aside className="w-16 lg:w-56 bg-white border-r border-gray-200/80 flex flex-col py-4 shrink-0">
        {/* Train Z App-Matched Brand */}
        <div className="px-3.5 mb-6 flex items-center gap-2.5">
          <div className="w-8 h-8 rounded-xl bg-[#111111] flex items-center justify-center font-black text-[#B2FF59] text-base shrink-0 shadow-xs">
            Z
          </div>
          <div className="hidden lg:block overflow-hidden">
            <p className="font-black text-[#111111] tracking-tight text-sm leading-none">
              Train<span className="text-[#65A30D]">Z</span>
            </p>
            <p className="text-[11px] text-gray-400 mt-1">Admin Console</p>
          </div>
        </div>

        {/* Focused 4-Tab Nav */}
        <nav className="flex-1 px-2.5 space-y-1.5">
          {NAV_ITEMS.map(({ id, icon: Icon, label }) => {
            const isActive = activeTab === id;
            const count =
              id === 'bookings'
                ? bookings.length
                : id === 'requests'
                  ? trainerRequests.length
                  : id === 'trainers'
                    ? rosterTrainers.length
                    : clients.length;
            return (
              <button
                key={id}
                onClick={() => setActiveTab(id)}
                className={`w-full flex items-center gap-2.5 px-3 py-2.5 rounded-xl text-xs font-semibold transition-all ${
                  isActive
                    ? 'bg-[#111111] text-white shadow-xs'
                    : 'text-gray-600 hover:bg-gray-100/80 hover:text-[#111111]'
                }`}
              >
                <Icon className={`w-4 h-4 shrink-0 ${isActive ? 'text-[#B2FF59]' : 'text-gray-400'}`} />
                <span className="hidden lg:block flex-1 text-left truncate">{label}</span>
                {count > 0 && (
                  <span
                    className={`hidden lg:inline-flex items-center px-1.5 py-0.5 rounded-full text-[10px] font-bold ${
                      id === 'requests'
                        ? isActive
                          ? 'bg-[#B2FF59] text-[#111111]'
                          : 'bg-amber-100 text-amber-800'
                        : isActive
                          ? 'bg-white/15 text-white'
                          : 'bg-gray-100 text-gray-600'
                    }`}
                  >
                    {count}
                  </span>
                )}
              </button>
            );
          })}
        </nav>

        {/* Admin User + Sign Out */}
        <div className="px-2.5 mt-2 space-y-1 border-t border-gray-100 pt-3">
          <div className="flex items-center gap-2.5 px-2 py-1.5">
            <img
              src={
                admin?.avatar ||
                'https://images.unsplash.com/photo-1472099645785-5658abf4ff4e?w=200&auto=format&fit=crop&q=80'
              }
              className="w-6 h-6 rounded-full object-cover shrink-0 border border-gray-200"
              alt="Admin"
            />
            <div className="hidden lg:block overflow-hidden">
              <p className="text-[11px] font-bold text-gray-900 truncate">{admin?.name || 'Super Admin'}</p>
              <p className="text-[10px] text-gray-400">Admin</p>
            </div>
          </div>
          <button
            onClick={logout}
            className="w-full flex items-center gap-2.5 px-2.5 py-2 rounded-xl text-xs font-medium text-red-500 hover:text-red-600 hover:bg-red-50 transition-colors"
          >
            <LogOut className="w-3.5 h-3.5 shrink-0" />
            <span className="hidden lg:block text-[11px]">Sign Out</span>
          </button>
        </div>
      </aside>

      {/* ── Main Content ── */}
      <div className="flex-1 flex flex-col overflow-hidden">
        {/* Clean Top Header Bar */}
        <header className="bg-white border-b border-gray-200/80 px-4 sm:px-6 py-3 flex items-center justify-between gap-3 shrink-0">
          <div className="min-w-0">
            <h1 className="text-base sm:text-lg font-bold text-[#111111] tracking-tight truncate">
              {tabMeta[activeTab].title}
            </h1>
            <p className="text-[11px] text-gray-500 truncate hidden sm:block">
              {tabMeta[activeTab].subtitle}
            </p>
          </div>

          <div className="flex items-center gap-2 sm:gap-2.5 shrink-0">
            {/* Live Date & Time Indicator */}
            {currentDateTime && (
              <div className="hidden md:flex items-center gap-2 px-3 py-1.5 rounded-xl bg-[#F5F6F8] border border-gray-200/70">
                <span className="w-1.5 h-1.5 rounded-full bg-emerald-500" />
                <span className="text-[10px] font-bold uppercase tracking-wider text-gray-700">Live</span>
                <div className="h-3 w-px bg-gray-300" />
                <span className="text-[11px] font-medium text-gray-600 font-mono">{formattedLiveDate}</span>
                <div className="h-3 w-px bg-gray-300" />
                <span className="text-[11px] font-bold text-[#111111] font-mono">{formattedLiveTime}</span>
              </div>
            )}

            {/* Firebase Cloud Status */}
            <button
              onClick={() => setIsFirebaseModalOpen(true)}
              className={`flex items-center gap-1.5 px-3 py-1.5 rounded-xl border text-[11px] font-semibold transition-all ${
                isFirebaseActive && syncStatus === 'live'
                  ? 'bg-[#111111] text-[#B2FF59] border-[#111111] hover:opacity-90'
                  : 'bg-amber-50 text-amber-800 border-amber-200 hover:bg-amber-100'
              }`}
              title="Firebase Cloud Sync & Collections"
            >
              <span
                className={`w-1.5 h-1.5 rounded-full ${
                  isFirebaseActive && syncStatus === 'live' ? 'bg-[#B2FF59]' : 'bg-amber-500'
                }`}
              />
              <span>{isFirebaseActive && syncStatus === 'live' ? 'Cloud Live' : 'Sync Status'}</span>
            </button>
          </div>
        </header>

        {/* Scrollable Workspace */}
        <main className="flex-1 overflow-y-auto p-4 sm:p-6 space-y-4">
          {/* Firebase Auth / Permission Banner */}
          {(syncStatus === 'auth_required' || syncStatus === 'permission_denied') && (
            <div
              className={`rounded-2xl p-4 border flex flex-col sm:flex-row sm:items-center justify-between gap-3 ${
                syncStatus === 'permission_denied'
                  ? 'bg-red-50 border-red-200 text-red-900'
                  : 'bg-amber-50 border-amber-200 text-amber-900'
              }`}
            >
              <div className="flex items-start gap-2.5">
                <AlertCircle
                  className={`w-4 h-4 mt-0.5 shrink-0 ${
                    syncStatus === 'permission_denied' ? 'text-red-600' : 'text-amber-600'
                  }`}
                />
                <div>
                  <p className="text-xs font-bold">
                    {syncStatus === 'permission_denied'
                      ? 'Firestore Permission Denied — Live App Requests Blocked'
                      : 'Firebase Auth Required for Live App Sync'}
                  </p>
                  <p className="text-[11px] opacity-90 mt-0.5">{syncError}</p>
                </div>
              </div>
              {syncStatus === 'auth_required' ? (
                <button
                  onClick={() => loginWithGoogle()}
                  className="px-3.5 py-2 rounded-xl bg-[#111111] text-[#B2FF59] text-xs font-bold hover:opacity-90 transition-opacity shrink-0"
                >
                  Sign in with Google
                </button>
              ) : (
                <div className="flex items-center gap-2 shrink-0">
                  <button
                    onClick={() => refreshAdminSession()}
                    className="px-3.5 py-2 rounded-xl bg-[#111111] text-[#D4F933] text-xs font-bold hover:opacity-90 transition-opacity"
                  >
                    Refresh Access
                  </button>
                  <button
                    onClick={() => loginWithGoogle()}
                    className="px-3 py-2 rounded-xl bg-white border border-red-200 text-red-900 text-xs font-semibold hover:bg-red-100/50 transition-colors"
                  >
                    Switch Account
                  </button>
                </div>
              )}
            </div>
          )}

          {/* Trust & Live Operations Strip */}
          <div className="rounded-2xl px-3.5 py-2.5 bg-gradient-to-r from-emerald-50 to-green-50/70 border border-emerald-200/90 flex flex-wrap items-center justify-between gap-2">
            <div className="flex items-center gap-2 min-w-0">
              <ShieldCheck className="w-4 h-4 text-emerald-700 shrink-0" />
              <p className="text-[11px] font-semibold text-emerald-900 truncate">
                Fixed Plans Only • ID-Verified Coaches • Real-Time Push Alerts
              </p>
            </div>
            <span className="text-[10px] font-bold uppercase tracking-wider px-2 py-0.5 rounded-full bg-white text-emerald-800 border border-emerald-200">
              {isFirebaseActive && syncStatus === 'live' ? 'Live Synced' : 'Admin Console'}
            </span>
          </div>

          {/* Compact 4-Section Summary Strip */}
          <div className="grid grid-cols-2 lg:grid-cols-4 gap-3.5">
            {[
              {
                tab: 'bookings' as Tab,
                label: 'Bookings',
                count: bookings.length,
                sub: `${bookings.filter((b) => b.status === 'Active').length} active`,
                icon: CalendarCheck,
              },
              {
                tab: 'requests' as Tab,
                label: 'Trainer Requests',
                count: trainerRequests.length,
                sub: trainerRequests.length > 0 ? 'Needs review' : 'All reviewed',
                icon: ShieldCheck,
                highlight: trainerRequests.length > 0,
              },
              {
                tab: 'trainers' as Tab,
                label: 'Trainers',
                count: rosterTrainers.length,
                sub: `${rosterTrainers.filter((t) => t.status === 'Active').length} active coaches`,
                icon: Award,
              },
              {
                tab: 'clients' as Tab,
                label: 'Clients',
                count: clients.length,
                sub: `${clients.filter((c) => c.isOnboarded).length} onboarded`,
                icon: Users,
              },
            ].map((item) => {
              const Icon = item.icon;
              const isSelected = activeTab === item.tab;
              return (
                <button
                  key={item.tab}
                  onClick={() => setActiveTab(item.tab)}
                  className={`text-left rounded-[20px] p-4 border transition-all flex items-start justify-between gap-2 ${
                    isSelected
                      ? 'bg-gradient-to-br from-[#0D0F14] to-[#1A1E28] text-white border-[#B2FF59]/50 shadow-lg shadow-black/15'
                      : 'bg-white text-[#111111] border-gray-200/80 shadow-sm hover:shadow-md hover:border-gray-300'
                  }`}
                >
                  <div className="min-w-0">
                    <p
                      className={`text-[10px] font-bold uppercase tracking-wider truncate ${
                        isSelected ? 'text-gray-400' : 'text-gray-500'
                      }`}
                    >
                      {item.label}
                    </p>
                    <p className="text-xl sm:text-2xl font-bold mt-1 tracking-tight">{item.count}</p>
                    <p
                      className={`text-[11px] mt-0.5 font-medium truncate ${
                        item.highlight
                          ? isSelected
                            ? 'text-[#B2FF59]'
                            : 'text-amber-700'
                          : isSelected
                            ? 'text-gray-300'
                            : 'text-gray-500'
                      }`}
                    >
                      {item.sub}
                    </p>
                  </div>
                  <div
                    className={`w-9 h-9 rounded-xl flex items-center justify-center shrink-0 border ${
                      isSelected
                        ? 'bg-[#B2FF59]/15 border-[#B2FF59]/30 text-[#B2FF59]'
                        : item.highlight
                          ? 'bg-amber-50 border-amber-200 text-amber-700'
                          : 'bg-[#F5F6F8] border-gray-200/70 text-gray-700'
                    }`}
                  >
                    <Icon className="w-4 h-4" />
                  </div>
                </button>
              );
            })}
          </div>

          {/* ═══════════════ 1. BOOKINGS ═══════════════ */}
          {activeTab === 'bookings' && (
            <div className="space-y-3.5">
              {/* Filter & Search Bar */}
              <div className="bg-white rounded-2xl border border-gray-200/80 p-3 flex flex-col lg:flex-row lg:items-center justify-between gap-2.5">
                <div className="flex items-center gap-2 flex-wrap">
                  {(['ALL', 'Active', 'Closed', 'Cancelled'] as const).map((status) => (
                    <button
                      key={status}
                      onClick={() => setBookingStatusFilter(status)}
                      className={`px-3 py-1.5 rounded-xl text-xs font-semibold transition-all ${
                        bookingStatusFilter === status
                          ? 'bg-[#111111] text-[#B2FF59]'
                          : 'bg-[#F5F6F8] text-gray-600 hover:text-[#111111]'
                      }`}
                    >
                      {status === 'ALL'
                        ? `All (${bookings.length})`
                        : status === 'Active'
                          ? `Confirmed / Active (${bookings.filter((b) => b.status === 'Active').length})`
                          : status === 'Closed'
                            ? `Completed (${bookings.filter((b) => b.status === 'Closed').length})`
                            : `Cancelled (${bookings.filter((b) => b.status === 'Cancelled').length})`}
                    </button>
                  ))}
                </div>

                <div className="flex items-center gap-2 flex-wrap">
                  <div className="relative flex-1 sm:w-64">
                    <Search className="w-3.5 h-3.5 absolute left-3 top-2.5 text-gray-400" />
                    <input
                      type="text"
                      value={bookingSearch}
                      onChange={(e) => setBookingSearch(e.target.value)}
                      placeholder="Search client, coach, plan, area..."
                      className="w-full bg-[#F5F6F8] border border-gray-200/80 rounded-xl pl-8 pr-3 py-1.5 text-xs text-gray-800 placeholder-gray-400 focus:outline-none focus:border-[#111111]"
                    />
                  </div>
                  <NewestOrderBadge />
                </div>
              </div>

              {/* Bookings Table */}
              <div className="bg-white rounded-2xl border border-gray-200/80 overflow-hidden">
                <div className="px-4 py-3 border-b border-gray-100 flex items-center justify-between">
                  <span className="text-xs font-bold text-[#111111]">Live Session Bookings</span>
                  <span className="text-[11px] text-gray-500 font-mono">
                    {sortedBookings.length} {sortedBookings.length === 1 ? 'booking' : 'bookings'} · newest on top
                  </span>
                </div>

                <div className="overflow-x-auto">
                  <table className="w-full text-xs">
                    <thead>
                      <tr className="bg-[#F8F9FB] text-[10.5px] font-bold text-gray-500 uppercase tracking-wider">
                        <th className="text-left px-4 py-2.5">Booking &amp; Created</th>
                        <th className="text-left px-4 py-2.5">Session &amp; Location</th>
                        <th className="text-left px-4 py-2.5">Client &amp; Payment</th>
                        <th className="text-left px-4 py-2.5">Coach</th>
                        <th className="text-left px-4 py-2.5">Plan &amp; Price</th>
                        <th className="text-left px-4 py-2.5">Status</th>
                        <th className="text-right px-4 py-2.5">Actions</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-gray-100">
                      {sortedBookings.length === 0 ? (
                        <tr>
                          <td colSpan={7} className="px-4 py-12 text-center">
                            <CalendarCheck className="w-8 h-8 text-gray-300 mx-auto mb-2" />
                            <p className="text-xs font-bold text-gray-900">No Bookings Found</p>
                            <p className="text-[11px] text-gray-500 mt-0.5">
                              Bookings placed by clients in the Train Z mobile app appear here in real time.
                            </p>
                          </td>
                        </tr>
                      ) : (
                        sortedBookings.map((b, index) => {
                          const rawPay = (b.paymentStatus || '').toUpperCase();
                          const isPaid = rawPay === 'COMPLETED' || rawPay === 'SUCCESS';
                          const isPayLater = rawPay === 'PAY_AFTER_SESSION';
                          return (
                            <tr key={b.id} className="hover:bg-gray-50/70 transition-colors">
                              <td className="px-4 py-3">
                                <div className="flex items-center gap-1.5">
                                  <span className="font-mono font-bold text-gray-900 text-xs">{b.id}</span>
                                  {index === 0 && bookingStatusFilter === 'ALL' && !bookingSearch && (
                                    <span className="px-1.5 py-0.5 rounded text-[9px] font-bold bg-[#111111] text-[#B2FF59]">
                                      LATEST
                                    </span>
                                  )}
                                </div>
                                <p className="text-[10.5px] text-gray-500 mt-0.5 font-mono">
                                  {b.createdTimeLabel || b.createdAt || b.date}
                                </p>
                              </td>

                              <td className="px-4 py-3">
                                <div className="flex items-center gap-1.5 font-semibold text-gray-900">
                                  <Calendar className="w-3 h-3 text-gray-400 shrink-0" />
                                  <span>{b.date}</span>
                                  <span className="text-gray-300">·</span>
                                  <span>{b.time}</span>
                                </div>
                                <div className="flex items-center gap-1 text-[11px] text-gray-500 mt-1">
                                  <MapPin className="w-3 h-3 text-gray-400 shrink-0" />
                                  <span className="truncate max-w-[200px]">{b.location || 'Client Workout Location'}</span>
                                </div>
                              </td>

                              <td className="px-4 py-3">
                                <div className="flex items-center gap-2">
                                  <img
                                    src={b.clientAvatar}
                                    alt={b.clientName}
                                    className="w-7 h-7 rounded-full object-cover shrink-0 border border-gray-200"
                                  />
                                  <div className="min-w-0">
                                    <p className="font-semibold text-gray-900 truncate">{b.clientName}</p>
                                    <div className="flex items-center gap-1.5 mt-0.5">
                                      <span
                                        className={`px-1.5 py-0.2 rounded text-[10px] font-semibold ${
                                          isPaid
                                            ? 'bg-emerald-50 text-emerald-700'
                                            : isPayLater
                                              ? 'bg-blue-50 text-blue-700'
                                              : 'bg-amber-50 text-amber-700'
                                        }`}
                                      >
                                        {isPaid ? 'Paid' : isPayLater ? 'Pay After Session' : 'Payment Pending'}
                                      </span>
                                      {b.clientPhone && (
                                        <span className="text-[10px] text-gray-400 truncate">{b.clientPhone}</span>
                                      )}
                                    </div>
                                  </div>
                                </div>
                              </td>

                              <td className="px-4 py-3">
                                <div className="flex items-center gap-2">
                                  <img
                                    src={b.trainerAvatar}
                                    alt={b.trainerName}
                                    className="w-7 h-7 rounded-full object-cover shrink-0 border border-gray-200"
                                  />
                                  <div className="min-w-0">
                                    <p className="font-semibold text-gray-900 truncate">{b.trainerName}</p>
                                    <p className="text-[10.5px] text-gray-400 truncate">{b.sessionType}</p>
                                  </div>
                                </div>
                              </td>

                              <td className="px-4 py-3">
                                <p className="font-semibold text-gray-900">{b.planName || 'Personal Training'}</p>
                                <p className="text-[11px] font-bold text-[#111111] font-mono mt-0.5">
                                  {formatInr(b.planPrice || b.amount || 0)}
                                  {b.sessionsCount ? (
                                    <span className="font-sans font-normal text-gray-500">
                                      {' '}
                                      · {b.sessionsCount} session{b.sessionsCount > 1 ? 's' : ''}
                                    </span>
                                  ) : null}
                                </p>
                              </td>

                              <td className="px-4 py-3">
                                <BookingStatusBadge status={b.status} rawStatus={b.rawStatus} trainerName={b.trainerName} />
                              </td>

                              <td className="px-4 py-3 text-right">
                                <div className="inline-flex items-center gap-1.5">
                                  {b.status === 'Active' ? (
                                    <button
                                      onClick={() => updateBookingStatus(b.id, 'Closed')}
                                      className="px-2.5 py-1 rounded-lg text-[11px] font-semibold bg-[#111111] hover:opacity-90 text-[#B2FF59] transition-opacity"
                                    >
                                      Complete
                                    </button>
                                  ) : (
                                    <button
                                      onClick={() => updateBookingStatus(b.id, 'Active')}
                                      className="px-2.5 py-1 rounded-lg text-[11px] font-semibold bg-gray-100 hover:bg-gray-200 text-gray-700 transition-colors"
                                    >
                                      Reopen
                                    </button>
                                  )}
                                  <button
                                    onClick={() => {
                                      if (confirm(`Delete booking "${b.id}"?`)) deleteBooking(b.id);
                                    }}
                                    className="p-1.5 rounded-lg text-gray-300 hover:text-red-500 hover:bg-red-50 transition-colors"
                                    title="Delete booking"
                                  >
                                    <Trash2 className="w-3.5 h-3.5" />
                                  </button>
                                </div>
                              </td>
                            </tr>
                          );
                        })
                      )}
                    </tbody>
                  </table>
                </div>
              </div>
            </div>
          )}

          {/* ═══════════════ 2. TRAINER REQUESTS ═══════════════ */}
          {activeTab === 'requests' && (
            <div className="space-y-3.5">
              {/* Filter & Search Bar */}
              <div className="bg-white rounded-2xl border border-gray-200/80 p-3 flex flex-col lg:flex-row lg:items-center justify-between gap-2.5">
                <div className="flex items-center gap-2 flex-wrap">
                  {(['ALL', 'Pending Approval', 'Changes Requested'] as const).map((status) => (
                    <button
                      key={status}
                      onClick={() => setRequestFilter(status)}
                      className={`px-3 py-1.5 rounded-xl text-xs font-semibold transition-all ${
                        requestFilter === status
                          ? 'bg-[#111111] text-[#B2FF59]'
                          : 'bg-[#F5F6F8] text-gray-600 hover:text-[#111111]'
                      }`}
                    >
                      {status === 'ALL'
                        ? `All Requests (${trainerRequests.length})`
                        : status === 'Pending Approval'
                          ? `Pending Review (${trainerRequests.filter((t) => t.status === 'Pending Approval').length})`
                          : `Changes Requested (${trainerRequests.filter((t) => t.status === 'Changes Requested').length})`}
                    </button>
                  ))}
                </div>

                <div className="flex items-center gap-2 flex-wrap">
                  <div className="relative flex-1 sm:w-64">
                    <Search className="w-3.5 h-3.5 absolute left-3 top-2.5 text-gray-400" />
                    <input
                      type="text"
                      value={requestSearch}
                      onChange={(e) => setRequestSearch(e.target.value)}
                      placeholder="Search requests by name, specialty..."
                      className="w-full bg-[#F5F6F8] border border-gray-200/80 rounded-xl pl-8 pr-3 py-1.5 text-xs text-gray-800 placeholder-gray-400 focus:outline-none focus:border-[#111111]"
                    />
                  </div>
                  <NewestOrderBadge />
                </div>
              </div>

              {/* Requests Queue */}
              <div className="bg-white rounded-2xl border border-gray-200/80 overflow-hidden">
                <div className="px-4 py-3 border-b border-gray-100 flex items-center justify-between">
                  <span className="text-xs font-bold text-[#111111]">Incoming Coach Applications</span>
                  <span className="text-[11px] text-gray-500 font-mono">
                    {sortedRequests.length} {sortedRequests.length === 1 ? 'request' : 'requests'} · newest on top
                  </span>
                </div>

                {sortedRequests.length === 0 ? (
                  <div className="px-4 py-12 text-center">
                    <CheckCircle2 className="w-8 h-8 text-emerald-500 mx-auto mb-2" />
                    <p className="text-xs font-bold text-gray-900">No Pending Trainer Requests</p>
                    <p className="text-[11px] text-gray-500 mt-0.5 max-w-md mx-auto">
                      New trainer signups from the Train Z app appear here automatically in real time for your review.
                    </p>
                  </div>
                ) : (
                  <div className="divide-y divide-gray-100">
                    {sortedRequests.map((t, index) => (
                      <div
                        key={t.id}
                        className="p-4 hover:bg-gray-50/70 transition-colors flex flex-col lg:flex-row lg:items-center justify-between gap-4"
                      >
                        <div className="flex items-start gap-3.5 min-w-0">
                          <img
                            src={t.avatar}
                            alt={t.name}
                            className="w-12 h-12 rounded-2xl object-cover border border-gray-200 shrink-0"
                          />
                          <div className="min-w-0 space-y-1">
                            <div className="flex flex-wrap items-center gap-2">
                              <h4 className="font-bold text-[#111111] text-sm">{t.name}</h4>
                              {index === 0 && (
                                <span className="px-2 py-0.5 rounded-full text-[10px] font-bold bg-[#111111] text-[#B2FF59]">
                                  NEWEST
                                </span>
                              )}
                              <span
                                className={`px-2 py-0.5 rounded-full text-[10.5px] font-semibold border ${
                                  t.status === 'Changes Requested'
                                    ? 'bg-orange-50 text-orange-700 border-orange-200'
                                    : 'bg-amber-50 text-amber-800 border-amber-200'
                                }`}
                              >
                                {t.status}
                              </span>
                              {t.category && (
                                <span className="px-2 py-0.5 rounded-full text-[10px] font-semibold bg-[#F5F6F8] text-gray-700 border border-gray-200">
                                  {t.category.replaceAll('_', ' ')}
                                </span>
                              )}
                            </div>

                            <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-[11px] text-gray-500">
                              <span className="font-semibold text-gray-800">
                                {t.specialties && t.specialties.length > 0
                                  ? t.specialties.slice(0, 3).join(', ')
                                  : t.specialization}
                              </span>
                              <span>·</span>
                              <span>{t.experience}</span>
                              {t.hourlyRate ? (
                                <>
                                  <span>·</span>
                                  <span className="font-semibold text-gray-800">₹{t.hourlyRate}/hr</span>
                                </>
                              ) : null}
                              {t.trainsGenderPreference && (
                                <>
                                  <span>·</span>
                                  <span>Trains: {t.trainsGenderPreference}</span>
                                </>
                              )}
                            </div>

                            {(t.workingDays?.length || t.workingHours) && (
                              <div className="flex items-center gap-1.5 text-[11px] text-gray-600">
                                <Clock className="w-3 h-3 text-gray-400 shrink-0" />
                                <span>
                                  {[
                                    t.workingDays?.length ? t.workingDays.join(', ') : null,
                                    t.workingHours || null,
                                  ]
                                    .filter(Boolean)
                                    .join(' · ')}
                                </span>
                              </div>
                            )}

                            <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-[10.5px] text-gray-400 font-mono">
                              <span>{t.email || 'No email'}</span>
                              {t.phone && t.phone !== 'N/A' && <span>{t.phone}</span>}
                              <span>Applied: {t.joinedTimeLabel || t.appliedDate}</span>
                            </div>
                          </div>
                        </div>

                        <div className="flex items-center gap-2 shrink-0">
                          <button
                            onClick={() => setSelectedTrainerForReview(t)}
                            className="px-4 py-2 rounded-xl text-xs font-bold bg-[#111111] hover:opacity-90 text-[#B2FF59] transition-opacity flex items-center gap-1.5"
                          >
                            <ShieldCheck className="w-3.5 h-3.5" />
                            <span>Review Request</span>
                          </button>
                          <button
                            onClick={() => {
                              if (confirm(`Delete trainer request for ${t.name}?`)) deleteTrainer(t.id);
                            }}
                            className="p-2 rounded-xl text-gray-300 hover:text-red-500 hover:bg-red-50 transition-colors"
                            title="Delete request"
                          >
                            <Trash2 className="w-4 h-4" />
                          </button>
                        </div>
                      </div>
                    ))}
                  </div>
                )}
              </div>
            </div>
          )}

          {/* ═══════════════ 3. TRAINERS ═══════════════ */}
          {activeTab === 'trainers' && (
            <div className="space-y-3.5">
              {/* Filter & Search Bar */}
              <div className="bg-white rounded-2xl border border-gray-200/80 p-3 flex flex-col lg:flex-row lg:items-center justify-between gap-2.5">
                <div className="flex items-center gap-2 flex-wrap">
                  {(['ALL', 'Active', 'Suspended', 'Rejected'] as const).map((status) => (
                    <button
                      key={status}
                      onClick={() => setTrainerStatusFilter(status)}
                      className={`px-3 py-1.5 rounded-xl text-xs font-semibold transition-all ${
                        trainerStatusFilter === status
                          ? 'bg-[#111111] text-[#B2FF59]'
                          : 'bg-[#F5F6F8] text-gray-600 hover:text-[#111111]'
                      }`}
                    >
                      {status === 'ALL'
                        ? `All Trainers (${rosterTrainers.length})`
                        : `${status} (${rosterTrainers.filter((t) => t.status === status).length})`}
                    </button>
                  ))}
                </div>

                <div className="flex items-center gap-2 flex-wrap">
                  <div className="relative flex-1 sm:w-56">
                    <Search className="w-3.5 h-3.5 absolute left-3 top-2.5 text-gray-400" />
                    <input
                      type="text"
                      value={trainerSearch}
                      onChange={(e) => setTrainerSearch(e.target.value)}
                      placeholder="Search coaches..."
                      className="w-full bg-[#F5F6F8] border border-gray-200/80 rounded-xl pl-8 pr-3 py-1.5 text-xs text-gray-800 placeholder-gray-400 focus:outline-none focus:border-[#111111]"
                    />
                  </div>
                  <div className="flex items-center gap-1.5 bg-[#F5F6F8] border border-gray-200/80 rounded-xl px-2.5 py-1.5">
                    <Filter className="w-3 h-3 text-gray-400" />
                    <select
                      value={trainerSpecFilter}
                      onChange={(e) => setTrainerSpecFilter(e.target.value)}
                      className="bg-transparent text-xs text-gray-700 font-medium focus:outline-none cursor-pointer"
                    >
                      <option value="ALL">All Specialties</option>
                      {uniqueSpecializations.map((spec) => (
                        <option key={spec} value={spec}>
                          {spec}
                        </option>
                      ))}
                    </select>
                  </div>
                  <NewestOrderBadge />
                </div>
              </div>

              {/* Trainers Table */}
              <div className="bg-white rounded-2xl border border-gray-200/80 overflow-hidden">
                <div className="px-4 py-3 border-b border-gray-100 flex items-center justify-between">
                  <span className="text-xs font-bold text-[#111111]">Train Z Coaches Roster</span>
                  <span className="text-[11px] text-gray-500 font-mono">
                    {sortedTrainers.length} {sortedTrainers.length === 1 ? 'trainer' : 'trainers'} · newest on top
                  </span>
                </div>

                <div className="overflow-x-auto">
                  <table className="w-full text-xs">
                    <thead>
                      <tr className="bg-[#F8F9FB] text-[10.5px] font-bold text-gray-500 uppercase tracking-wider">
                        <th className="text-left px-4 py-2.5">Trainer &amp; Joined</th>
                        <th className="text-left px-4 py-2.5">Specialties &amp; Rate</th>
                        <th className="text-left px-4 py-2.5">Live Working Schedule</th>
                        <th className="text-left px-4 py-2.5">Preferences &amp; Rating</th>
                        <th className="text-left px-4 py-2.5">Status</th>
                        <th className="text-right px-4 py-2.5">Actions</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-gray-100">
                      {sortedTrainers.length === 0 ? (
                        <tr>
                          <td colSpan={6} className="px-4 py-12 text-center">
                            <Award className="w-8 h-8 text-gray-300 mx-auto mb-2" />
                            <p className="text-xs font-bold text-gray-900">No Trainers Found</p>
                            <p className="text-[11px] text-gray-500 mt-0.5">
                              Approved coaches from Trainer Requests appear here with live synced details.
                            </p>
                          </td>
                        </tr>
                      ) : (
                        sortedTrainers.map((t, index) => (
                          <tr key={t.id} className="hover:bg-gray-50/70 transition-colors">
                            <td className="px-4 py-3">
                              <div className="flex items-center gap-2.5">
                                <img
                                  src={t.avatar}
                                  alt={t.name}
                                  className="w-8 h-8 rounded-full object-cover border border-gray-200 shrink-0"
                                />
                                <div className="min-w-0">
                                  <div className="flex items-center gap-1.5">
                                    <p className="font-semibold text-gray-900 truncate">{t.name}</p>
                                    {index === 0 && trainerStatusFilter === 'ALL' && !trainerSearch && (
                                      <span className="px-1.5 py-0.2 rounded text-[9px] font-bold bg-[#111111] text-[#B2FF59]">
                                        NEW
                                      </span>
                                    )}
                                  </div>
                                  <p className="text-[10.5px] text-gray-400 truncate">
                                    {t.email || (t.phone !== 'N/A' ? t.phone : '—')}
                                  </p>
                                  <p className="text-[10px] text-gray-500 font-mono mt-0.5">
                                    {t.joinedTimeLabel || t.joinedDate}
                                  </p>
                                </div>
                              </div>
                            </td>

                            <td className="px-4 py-3">
                              <p className="font-medium text-gray-900">
                                {t.specialties && t.specialties.length > 0
                                  ? t.specialties.slice(0, 2).join(', ')
                                  : t.specialization}
                              </p>
                              <p className="text-[10.5px] text-gray-500 mt-0.5">
                                {t.experience}
                                {t.hourlyRate ? ` · ₹${t.hourlyRate}/hr` : ''}
                              </p>
                            </td>

                            <td className="px-4 py-3">
                              {t.workingDays?.length || t.workingHours ? (
                                <div className="space-y-0.5">
                                  <p className="font-medium text-gray-800 truncate max-w-[200px]">
                                    {t.workingDays?.join(', ') || 'Days not set'}
                                  </p>
                                  <p className="text-[10.5px] text-gray-500">
                                    {t.workingHours || 'Hours not set'}
                                  </p>
                                </div>
                              ) : (
                                <span className="text-gray-400">Schedule not set</span>
                              )}
                            </td>

                            <td className="px-4 py-3">
                              <p className="text-gray-800 font-medium">
                                {[
                                  t.trainsGenderPreference ? `Trains: ${t.trainsGenderPreference}` : null,
                                  t.cityId || null,
                                ]
                                  .filter(Boolean)
                                  .join(' · ') || '—'}
                              </p>
                              <p className="text-[10.5px] text-gray-500 mt-0.5">
                                ★ {t.rating.toFixed(1)}
                                {t.totalReviews ? ` (${t.totalReviews})` : ''}
                              </p>
                            </td>

                            <td className="px-4 py-3">
                              <select
                                value={t.status}
                                onChange={(e) => updateTrainer(t.id, { status: e.target.value as TrainerStatus })}
                                className="text-[11px] font-semibold border border-gray-200 rounded-lg px-2 py-1 bg-white text-gray-800 focus:outline-none focus:border-[#111111]"
                              >
                                <option value="Active">Active</option>
                                <option value="On Leave">On Leave</option>
                                <option value="Suspended">Suspended</option>
                                <option value="Rejected">Rejected</option>
                                <option value="Inactive">Inactive</option>
                              </select>
                            </td>

                            <td className="px-4 py-3 text-right">
                              <div className="inline-flex items-center gap-1">
                                <button
                                  onClick={() => setSelectedTrainerForReview(t)}
                                  className="px-2.5 py-1 rounded-lg text-[11px] font-semibold bg-[#F5F6F8] hover:bg-gray-200 text-[#111111] transition-colors inline-flex items-center gap-1"
                                >
                                  <Eye className="w-3 h-3" /> Inspect
                                </button>
                                <button
                                  onClick={() => {
                                    if (confirm(`Remove trainer ${t.name}?`)) deleteTrainer(t.id);
                                  }}
                                  className="p-1.5 rounded-lg text-gray-300 hover:text-red-500 hover:bg-red-50 transition-colors"
                                  title="Delete trainer"
                                >
                                  <Trash2 className="w-3.5 h-3.5" />
                                </button>
                              </div>
                            </td>
                          </tr>
                        ))
                      )}
                    </tbody>
                  </table>
                </div>
              </div>
            </div>
          )}

          {/* ═══════════════ 4. CLIENTS ═══════════════ */}
          {activeTab === 'clients' && (
            <div className="space-y-3.5">
              {/* Filter & Search Bar */}
              <div className="bg-white rounded-2xl border border-gray-200/80 p-3 flex flex-col lg:flex-row lg:items-center justify-between gap-2.5">
                <div className="flex items-center gap-2 flex-wrap">
                  {(['ALL', 'onboarded', 'pending'] as const).map((filterVal) => (
                    <button
                      key={filterVal}
                      onClick={() => setClientOnboardingFilter(filterVal)}
                      className={`px-3 py-1.5 rounded-xl text-xs font-semibold transition-all ${
                        clientOnboardingFilter === filterVal
                          ? 'bg-[#111111] text-[#B2FF59]'
                          : 'bg-[#F5F6F8] text-gray-600 hover:text-[#111111]'
                      }`}
                    >
                      {filterVal === 'ALL'
                        ? `All Clients (${clients.length})`
                        : filterVal === 'onboarded'
                          ? `Onboarded (${clients.filter((c) => c.isOnboarded).length})`
                          : `Setup Pending (${clients.filter((c) => !c.isOnboarded).length})`}
                    </button>
                  ))}
                </div>

                <div className="flex items-center gap-2 flex-wrap">
                  <div className="relative flex-1 sm:w-64">
                    <Search className="w-3.5 h-3.5 absolute left-3 top-2.5 text-gray-400" />
                    <input
                      type="text"
                      value={clientSearch}
                      onChange={(e) => setClientSearch(e.target.value)}
                      placeholder="Search name, email, city, workout time..."
                      className="w-full bg-[#F5F6F8] border border-gray-200/80 rounded-xl pl-8 pr-3 py-1.5 text-xs text-gray-800 placeholder-gray-400 focus:outline-none focus:border-[#111111]"
                    />
                  </div>
                  <NewestOrderBadge />
                </div>
              </div>

              {/* Clients Table */}
              <div className="bg-white rounded-2xl border border-gray-200/80 overflow-hidden">
                <div className="px-4 py-3 border-b border-gray-100 flex items-center justify-between">
                  <span className="text-xs font-bold text-[#111111]">Train Z Clients Directory</span>
                  <span className="text-[11px] text-gray-500 font-mono">
                    {sortedClients.length} {sortedClients.length === 1 ? 'client' : 'clients'} · newest on top
                  </span>
                </div>

                <div className="overflow-x-auto">
                  <table className="w-full text-xs">
                    <thead>
                      <tr className="bg-[#F8F9FB] text-[10.5px] font-bold text-gray-500 uppercase tracking-wider">
                        <th className="text-left px-4 py-2.5">Client &amp; Joined</th>
                        <th className="text-left px-4 py-2.5">Age &amp; Gender</th>
                        <th className="text-left px-4 py-2.5">Workout Time &amp; City</th>
                        <th className="text-left px-4 py-2.5">Goals &amp; Level</th>
                        <th className="text-left px-4 py-2.5">Profile Status</th>
                        <th className="text-right px-4 py-2.5">Actions</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-gray-100">
                      {sortedClients.length === 0 ? (
                        <tr>
                          <td colSpan={6} className="px-4 py-12 text-center">
                            <Users className="w-8 h-8 text-gray-300 mx-auto mb-2" />
                            <p className="text-xs font-bold text-gray-900">No Clients Found</p>
                            <p className="text-[11px] text-gray-500 mt-0.5">
                              Clients signing up via the Train Z mobile app sync here automatically with newest on top.
                            </p>
                          </td>
                        </tr>
                      ) : (
                        sortedClients.map((c, index) => (
                          <tr key={c.id} className="hover:bg-gray-50/70 transition-colors">
                            <td className="px-4 py-3">
                              <div className="flex items-center gap-2.5">
                                <img
                                  src={c.avatar}
                                  alt={c.name}
                                  className="w-8 h-8 rounded-full object-cover border border-gray-200 shrink-0"
                                />
                                <div className="min-w-0">
                                  <div className="flex items-center gap-1.5">
                                    <p className="font-semibold text-gray-900 truncate">{c.name}</p>
                                    {index === 0 && clientOnboardingFilter === 'ALL' && !clientSearch && (
                                      <span className="px-1.5 py-0.2 rounded text-[9px] font-bold bg-[#111111] text-[#B2FF59]">
                                        NEW
                                      </span>
                                    )}
                                  </div>
                                  <p className="text-[10.5px] text-gray-400 truncate">{c.email || '—'}</p>
                                  <div className="flex items-center gap-2 text-[10px] text-gray-500 font-mono mt-0.5">
                                    <span>{c.joinedTimeLabel || c.startDate}</span>
                                    {c.phone && c.phone !== 'N/A' && (
                                      <span className="inline-flex items-center gap-0.5 text-gray-400">
                                        <Phone className="w-2.5 h-2.5" />
                                        {c.phone}
                                      </span>
                                    )}
                                  </div>
                                </div>
                              </div>
                            </td>

                            <td className="px-4 py-3">
                              <p className="font-semibold text-gray-900">
                                {c.age ? `${c.age} yrs` : 'Age not set'}
                              </p>
                              <p className="text-[10.5px] text-gray-500 mt-0.5">{c.gender || '—'}</p>
                            </td>

                            <td className="px-4 py-3">
                              <p className="font-medium text-gray-900">
                                {c.preferredWorkoutTime || 'Workout time not set'}
                              </p>
                              <p className="text-[10.5px] text-gray-500 mt-0.5">
                                {[c.preferredCityId, c.preferredTrainingLocation].filter(Boolean).join(' · ') || '—'}
                              </p>
                            </td>

                            <td className="px-4 py-3">
                              <p className="font-medium text-gray-800 truncate max-w-[190px]">
                                {c.fitnessGoal || '—'}
                              </p>
                              <p className="text-[10.5px] text-gray-500 mt-0.5">
                                {c.fitnessLevel || (c.assignedTrainerName !== 'Unassigned' ? `Coach: ${c.assignedTrainerName}` : '—')}
                              </p>
                            </td>

                            <td className="px-4 py-3">
                              {c.isOnboarded ? (
                                <span className="inline-flex items-center gap-1 px-2.5 py-0.5 rounded-full text-[11px] font-semibold bg-[#111111] text-[#B2FF59]">
                                  <Sparkles className="w-3 h-3" />
                                  Onboarded
                                </span>
                              ) : (
                                <span className="inline-flex items-center gap-1 px-2.5 py-0.5 rounded-full text-[11px] font-semibold bg-amber-50 text-amber-800 border border-amber-200">
                                  Setup Incomplete
                                </span>
                              )}
                            </td>

                            <td className="px-4 py-3 text-right">
                              <div className="inline-flex items-center gap-1">
                                <button
                                  onClick={() => setSelectedClientForView(c)}
                                  className="px-2.5 py-1 rounded-lg text-[11px] font-semibold bg-[#F5F6F8] hover:bg-gray-200 text-[#111111] transition-colors inline-flex items-center gap-1"
                                  title={`View full details & saved addresses for ${c.name}`}
                                >
                                  <Eye className="w-3 h-3" /> Details
                                </button>
                                <button
                                  onClick={() => {
                                    if (confirm(`Remove client ${c.name}?`)) deleteClient(c.id);
                                  }}
                                  className="p-1.5 rounded-lg text-gray-300 hover:text-red-500 hover:bg-red-50 transition-colors"
                                  title="Delete client"
                                >
                                  <Trash2 className="w-3.5 h-3.5" />
                                </button>
                              </div>
                            </td>
                          </tr>
                        ))
                      )}
                    </tbody>
                  </table>
                </div>
              </div>
            </div>
          )}
        </main>
      </div>

      {/* Focused Modals */}
      <FirebaseSetupModal isOpen={isFirebaseModalOpen} onClose={() => setIsFirebaseModalOpen(false)} />
      <ReviewTrainerModal
        trainer={selectedTrainerForReview}
        isOpen={!!selectedTrainerForReview}
        onClose={() => setSelectedTrainerForReview(null)}
      />
      <ViewClientModal
        client={selectedClientForView}
        isOpen={!!selectedClientForView}
        onClose={() => setSelectedClientForView(null)}
      />
    </div>
  );
};
