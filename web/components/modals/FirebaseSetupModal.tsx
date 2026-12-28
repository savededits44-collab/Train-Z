'use client';

import React from 'react';
import { useApp } from '@/context/AppContext';
import { 
  X, 
  Database, 
  CalendarCheck,
  Users, 
  Award, 
  ShieldCheck, 
  AlertCircle, 
  ExternalLink
} from 'lucide-react';

interface FirebaseSetupModalProps {
  isOpen: boolean;
  onClose: () => void;
}

export const FirebaseSetupModal: React.FC<FirebaseSetupModalProps> = ({ isOpen, onClose }) => {
  const { 
    isFirebaseActive, 
    firebaseProjectId, 
    trainers,
    clients,
    bookings
  } = useApp();

  if (!isOpen) return null;

  const collections = [
    {
      name: 'bookings',
      icon: CalendarCheck,
      count: bookings.length,
      desc: 'Live client session bookings, dates, slots, saved workout locations & payment status.',
      fields: 'clientId, trainerId, packageName, packagePrice, sessionDate, startTime, endTime, workoutLocation, status'
    },
    {
      name: 'trainer_profiles',
      icon: ShieldCheck,
      count: trainers.length,
      desc: 'Coach onboarding requests, verification status, specialties, working days & working hours.',
      fields: 'uid, fullName, category, specialties, trainsGenderPreference, workingDays, workingHours, verificationStatus'
    },
    {
      name: 'users',
      icon: Award,
      count: trainers.length + clients.length,
      desc: 'Core mobile auth accounts across clients and trainers synced in real time.',
      fields: 'uid, role, displayName, email, phoneNumber, gender, age, onboarded, createdAt'
    },
    {
      name: 'client_profiles',
      icon: Users,
      count: clients.length,
      desc: 'Client onboarding details, preferred workout time, fitness goals & saved workout locations.',
      fields: 'uid, age, preferredWorkoutTime, fitnessGoals, fitnessLevel, preferredCityId, preferredTrainingLocation'
    }
  ];

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/40 backdrop-blur-sm animate-fadeIn">
      <div className="bg-white rounded-2xl max-w-xl w-full border border-gray-100 shadow-2xl overflow-hidden">
        {/* Header */}
        <div className="p-6 border-b border-gray-100 flex items-center justify-between">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-xl bg-[#111111] flex items-center justify-center text-[#B2FF59]">
              <Database className="w-5 h-5" />
            </div>
            <div>
              <h2 className="text-lg font-bold text-gray-900">Firebase Firestore Architecture</h2>
              <p className="text-xs text-gray-500">Live production database collections & schema</p>
            </div>
          </div>
          <button 
            onClick={onClose}
            className="w-8 h-8 rounded-lg flex items-center justify-center text-gray-400 hover:text-gray-700 hover:bg-gray-100 transition-colors"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        {/* Body */}
        <div className="p-6 space-y-5 max-h-[75vh] overflow-y-auto">
          {/* Status Banner */}
          <div className={`p-4 rounded-xl border flex items-start gap-3.5 ${
            isFirebaseActive 
              ? 'bg-emerald-50/60 border-emerald-200 text-emerald-900' 
              : 'bg-amber-50/60 border-amber-200 text-amber-900'
          }`}>
            {isFirebaseActive ? (
              <ShieldCheck className="w-5 h-5 text-emerald-600 shrink-0 mt-0.5" />
            ) : (
              <AlertCircle className="w-5 h-5 text-amber-600 shrink-0 mt-0.5" />
            )}
            <div className="flex-1 text-xs">
              <div className="font-semibold text-sm flex items-center gap-2">
                {isFirebaseActive ? `Connected to ${firebaseProjectId}` : 'Local Standby'}
                <span className={`px-2 py-0.5 rounded-full text-[10px] font-bold uppercase tracking-wider ${
                  isFirebaseActive ? 'bg-emerald-200 text-emerald-800' : 'bg-amber-200 text-amber-800'
                }`}>
                  {isFirebaseActive ? 'Live Real-time' : 'Local'}
                </span>
              </div>
              <p className="mt-1 text-gray-600 leading-relaxed">
                Bookings, trainer requests, approved coaches, and client profiles sync in real time with Cloud Firestore.
              </p>
            </div>
          </div>

          {/* Database Tables Overview */}
          <div>
            <div className="flex items-center justify-between mb-3">
              <h3 className="text-xs font-bold text-gray-800 uppercase tracking-wider">
                Firestore Collections (Tables)
              </h3>
              <a 
                href={`https://console.firebase.google.com/project/${firebaseProjectId}/firestore`} 
                target="_blank" 
                rel="noreferrer"
                className="text-xs text-amber-600 hover:text-amber-700 font-semibold inline-flex items-center gap-1"
              >
                Open in Firebase Console <ExternalLink className="w-3 h-3" />
              </a>
            </div>

            <div className="space-y-3">
              {collections.map((col) => {
                const Icon = col.icon;
                return (
                  <div key={col.name} className="p-3.5 bg-gray-50 border border-gray-200/70 rounded-xl">
                    <div className="flex items-center justify-between mb-1.5">
                      <div className="flex items-center gap-2">
                        <div className="w-6 h-6 rounded-lg bg-white border border-gray-200 flex items-center justify-center text-gray-700">
                          <Icon className="w-3.5 h-3.5" />
                        </div>
                        <span className="font-mono font-bold text-xs text-gray-900">/{col.name}</span>
                      </div>
                      <span className="px-2 py-0.5 rounded-full bg-white text-gray-700 font-bold text-[11px] border border-gray-200">
                        {col.count} {col.count === 1 ? 'doc' : 'docs'}
                      </span>
                    </div>
                    <p className="text-xs text-gray-600 leading-relaxed mb-2">{col.desc}</p>
                    <div className="bg-white/80 p-2 rounded-lg border border-gray-100">
                      <span className="text-[10px] font-bold text-gray-400 uppercase tracking-wider block mb-0.5">Schema Fields</span>
                      <p className="font-mono text-[11px] text-gray-700 truncate">{col.fields}</p>
                    </div>
                  </div>
                );
              })}
            </div>
          </div>
        </div>

        {/* Footer */}
        <div className="p-4 bg-gray-50 border-t border-gray-100 flex justify-end">
          <button
            onClick={onClose}
            className="px-5 py-2 rounded-xl text-xs font-semibold bg-gray-900 hover:bg-gray-800 text-white transition-colors"
          >
            Close
          </button>
        </div>
      </div>
    </div>
  );
};
