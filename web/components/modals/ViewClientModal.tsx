'use client';

import React, { useEffect, useState } from 'react';
import { Client } from '@/types';
import { ClientSavedAddress, subscribeToClientAddresses } from '@/lib/firebaseServices';
import {
  X,
  User,
  Mail,
  Phone,
  Calendar,
  MapPin,
  Clock,
  Target,
  Dumbbell,
  ShieldCheck,
  AlertCircle,
  CheckCircle2,
} from 'lucide-react';

interface ViewClientModalProps {
  client: Client | null;
  isOpen: boolean;
  onClose: () => void;
}

const ChipList: React.FC<{ label: string; items?: string[] }> = ({ label, items }) => {
  if (!items || items.length === 0) return null;
  return (
    <div>
      <span className="text-[11px] font-semibold text-gray-500 uppercase tracking-wider block mb-1.5">
        {label}
      </span>
      <div className="flex flex-wrap gap-1.5">
        {items.map((item) => (
          <span
            key={`${label}_${item}`}
            className="px-2.5 py-0.5 rounded-full text-xs font-medium bg-gray-100 text-gray-800 border border-gray-200"
          >
            {item}
          </span>
        ))}
      </div>
    </div>
  );
};

export const ViewClientModal: React.FC<ViewClientModalProps> = ({
  client,
  isOpen,
  onClose,
}) => {
  const [savedAddresses, setSavedAddresses] = useState<ClientSavedAddress[]>([]);

  useEffect(() => {
    if (!isOpen || !client?.id) return;
    const unsub = subscribeToClientAddresses(client.id, setSavedAddresses);
    return () => unsub();
  }, [isOpen, client?.id]);

  if (!isOpen || !client) return null;

  const defaultSavedAddress =
    savedAddresses.find((a) => a.isDefault) || savedAddresses[0] || null;

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/60 backdrop-blur-sm animate-fadeIn"
      onClick={onClose}
    >
      <div
        className="bg-white w-full max-w-2xl rounded-[28px] shadow-2xl border border-gray-100 overflow-hidden flex flex-col max-h-[92vh] animate-scaleUp"
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div className="px-6 py-5 border-b border-gray-100 flex items-center justify-between bg-white">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-2xl bg-[#111111] flex items-center justify-center text-[#B2FF59]">
              <User className="w-5 h-5" />
            </div>
            <div>
              <h2 className="text-xl font-bold text-gray-900 tracking-tight">Client Profile Details</h2>
              <p className="text-xs text-gray-500">
                Live synced from Firebase (`users`, `client_profiles` &amp; saved addresses)
              </p>
            </div>
          </div>
          <button
            onClick={onClose}
            className="w-9 h-9 rounded-full bg-gray-100 hover:bg-gray-200 text-gray-500 hover:text-gray-800 flex items-center justify-center transition-colors"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Content */}
        <div className="p-6 overflow-y-auto space-y-5">
          {/* Identity Card */}
          <div className="flex flex-col sm:flex-row items-center sm:items-start gap-5 p-4 rounded-2xl bg-gray-50 border border-gray-100">
            <img
              src={client.avatar || 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200'}
              alt={client.name}
              className="w-20 h-20 rounded-2xl object-cover border-2 border-white shadow-sm"
            />
            <div className="flex-1 text-center sm:text-left">
              <div className="flex flex-wrap items-center justify-center sm:justify-start gap-2">
                <h3 className="text-lg font-bold text-gray-900">{client.name}</h3>
                <span
                  className={`inline-flex items-center px-2.5 py-0.5 rounded-full text-xs font-semibold ${
                    client.status === 'Active'
                      ? 'bg-emerald-50 text-emerald-700 border border-emerald-200'
                      : client.status === 'Expired'
                      ? 'bg-red-50 text-red-700 border border-red-200'
                      : 'bg-amber-50 text-amber-700 border border-amber-200'
                  }`}
                >
                  {client.status}
                </span>
                {client.isOnboarded ? (
                  <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[11px] font-semibold bg-[#111111] text-[#B2FF59]">
                    <CheckCircle2 className="w-3 h-3" /> Onboarded
                  </span>
                ) : (
                  <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[11px] font-semibold bg-gray-100 text-gray-600 border border-gray-200">
                    <AlertCircle className="w-3 h-3" /> Setup Incomplete
                  </span>
                )}
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2 mt-3 text-xs text-gray-600">
                <div className="flex items-center gap-1.5">
                  <Mail className="w-3.5 h-3.5 text-gray-400" />
                  <span className="truncate">{client.email || '—'}</span>
                </div>
                <div className="flex items-center gap-1.5">
                  <Phone className="w-3.5 h-3.5 text-gray-400" />
                  <span>{client.phone || '—'}</span>
                </div>
                <div className="flex items-center gap-1.5">
                  <Calendar className="w-3.5 h-3.5 text-gray-400" />
                  <span>Joined: {client.joinedTimeLabel || client.startDate || '—'}</span>
                </div>
                <div className="flex items-center gap-1.5">
                  <ShieldCheck className="w-3.5 h-3.5 text-gray-400" />
                  <span>
                    Email: {client.isEmailVerified ? 'Verified' : 'Unverified'}
                  </span>
                </div>
              </div>
            </div>
          </div>

          {/* Personal & Onboarding Details */}
          <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
            <div className="p-3 rounded-xl bg-gray-50 border border-gray-100">
              <p className="text-[10px] font-semibold text-gray-400 uppercase">Age</p>
              <p className="text-sm font-bold text-gray-900 mt-0.5">{client.age ? `${client.age} yrs` : '—'}</p>
            </div>
            <div className="p-3 rounded-xl bg-gray-50 border border-gray-100">
              <p className="text-[10px] font-semibold text-gray-400 uppercase">Gender</p>
              <p className="text-sm font-bold text-gray-900 mt-0.5">{client.gender || '—'}</p>
            </div>
            <div className="p-3 rounded-xl bg-gray-50 border border-gray-100">
              <p className="text-[10px] font-semibold text-gray-400 uppercase">Date of Birth</p>
              <p className="text-sm font-bold text-gray-900 mt-0.5">{client.dateOfBirth || '—'}</p>
            </div>
            <div className="p-3 rounded-xl bg-gray-50 border border-gray-100">
              <p className="text-[10px] font-semibold text-gray-400 uppercase">Fitness Level</p>
              <p className="text-sm font-bold text-gray-900 mt-0.5">{client.fitnessLevel || '—'}</p>
            </div>
          </div>

          {/* Workout Location & Schedule */}
          <div className="p-4 rounded-2xl bg-gray-50 border border-gray-200/80 space-y-2.5">
            <h4 className="text-xs font-bold text-gray-800 uppercase tracking-wider flex items-center gap-1.5">
              <MapPin className="w-3.5 h-3.5 text-gray-900" />
              Workout Location &amp; Schedule
            </h4>
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 text-xs">
              <div>
                <p className="text-gray-400 font-medium">Preferred Workout Time</p>
                <p className="text-gray-900 font-semibold flex items-center gap-1 mt-0.5">
                  <Clock className="w-3 h-3 text-gray-400" />
                  {client.preferredWorkoutTime || '—'}
                </p>
              </div>
              <div>
                <p className="text-gray-400 font-medium">City</p>
                <p className="text-gray-900 font-semibold mt-0.5">{client.preferredCityId || '—'}</p>
              </div>
              <div className="sm:col-span-2">
                <p className="text-gray-400 font-medium">Saved Workout Locations</p>
                {defaultSavedAddress ? (
                  <div className="mt-1 space-y-1.5">
                    {savedAddresses.map((addr) => {
                      const full = [
                        addr.flatNo,
                        addr.building,
                        addr.area,
                        addr.landmark ? `Near ${addr.landmark}` : '',
                        addr.city,
                      ]
                        .filter(Boolean)
                        .join(', ');
                      const formatted = addr.pincode ? `${full} - ${addr.pincode}` : full;
                      return (
                        <div
                          key={addr.id}
                          className="p-2.5 rounded-xl bg-white border border-gray-200 flex items-start justify-between gap-2"
                        >
                          <div>
                            <p className="text-gray-900 font-semibold">{formatted || '—'}</p>
                            <p className="text-[11px] text-gray-500 mt-0.5">{addr.label}</p>
                          </div>
                          {addr.isDefault && (
                            <span className="px-2 py-0.5 rounded-full text-[10px] font-bold bg-[#111111] text-[#B2FF59] shrink-0">
                              Default
                            </span>
                          )}
                        </div>
                      );
                    })}
                  </div>
                ) : (
                  <p className="text-gray-900 font-semibold mt-0.5">
                    {client.privateAddress || '—'}
                  </p>
                )}
              </div>
              {client.preferredTrainingLocation && (
                <div>
                  <p className="text-gray-400 font-medium">Training Location Type</p>
                  <p className="text-gray-900 font-semibold">{client.preferredTrainingLocation}</p>
                </div>
              )}
            </div>
          </div>

          {/* Goals, Types & Interests */}
          <div className="space-y-3">
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div className="p-3 rounded-xl bg-gray-50 border border-gray-100">
                <p className="text-[10px] font-semibold text-gray-400 uppercase flex items-center gap-1">
                  <Target className="w-3 h-3" /> Assigned Trainer
                </p>
                <p className="text-sm font-bold text-gray-900 mt-0.5">{client.assignedTrainerName || 'Unassigned'}</p>
              </div>
              <div className="p-3 rounded-xl bg-gray-50 border border-gray-100">
                <p className="text-[10px] font-semibold text-gray-400 uppercase flex items-center gap-1">
                  <Dumbbell className="w-3 h-3" /> Active Plan
                </p>
                <p className="text-sm font-bold text-gray-900 mt-0.5">
                  {client.planName || '—'}
                  {client.planAmount > 0 ? ` · ₹${client.planAmount}` : ''}
                </p>
              </div>
            </div>

            <ChipList label="Fitness Goals" items={client.fitnessGoals} />
            <ChipList label="Preferred Training Types" items={client.preferredTrainingTypes} />
            <ChipList label="Fitness Interests" items={client.fitnessInterests} />

            {client.emergencyContact && (
              <div className="p-3 rounded-xl bg-amber-50/60 border border-amber-200 text-xs">
                <span className="font-semibold text-amber-900">Emergency Contact: </span>
                <span className="text-amber-800">{client.emergencyContact}</span>
              </div>
            )}
          </div>
        </div>

        {/* Footer */}
        <div className="px-6 py-4 border-t border-gray-100 bg-gray-50/50 flex justify-end">
          <button
            type="button"
            onClick={onClose}
            className="px-5 py-2 text-xs font-bold text-gray-700 bg-white border border-gray-200 hover:bg-gray-100 rounded-xl"
          >
            Close
          </button>
        </div>
      </div>
    </div>
  );
};
