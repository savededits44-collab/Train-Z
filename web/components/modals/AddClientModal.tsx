'use client';

import React, { useState } from 'react';
import { useApp } from '@/context/AppContext';
import { X, UserPlus, Dumbbell, Target, Layers } from 'lucide-react';

interface AddClientModalProps {
  isOpen: boolean;
  onClose: () => void;
}

export const AddClientModal: React.FC<AddClientModalProps> = ({ isOpen, onClose }) => {
  const { trainers, plans, addClient } = useApp();
  
  const [name, setName] = useState('');
  const [email, setEmail] = useState('');
  const [phone, setPhone] = useState('');
  const [assignedTrainerId, setAssignedTrainerId] = useState(trainers[0]?.id || '');
  const [planId, setPlanId] = useState(plans[0]?.id || '');
  const [fitnessGoal, setFitnessGoal] = useState('Body Recomposition & Muscle Gain');
  const [currentWeight, setCurrentWeight] = useState(72);
  const [targetWeight, setTargetWeight] = useState(68);

  if (!isOpen) return null;

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!name.trim() || !email.trim()) return;

    addClient({
      name: name.trim(),
      email: email.trim(),
      phone: phone.trim() || 'N/A',
      assignedTrainerId: assignedTrainerId || (trainers[0]?.id ?? ''),
      planId: planId || (plans[0]?.id ?? ''),
      fitnessGoal,
      currentWeight: Number(currentWeight) || 70,
      targetWeight: Number(targetWeight) || 65,
    });

    setName('');
    setEmail('');
    setPhone('');
    onClose();
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/40 backdrop-blur-sm animate-in fade-in">
      <div className="bg-white border border-gray-200 rounded-2xl w-full max-w-lg overflow-hidden shadow-2xl">
        <div className="flex items-center justify-between px-6 py-4 border-b border-gray-100">
          <div className="flex items-center gap-2.5">
            <div className="w-8 h-8 rounded-xl bg-[#4cd2fc]/10 text-[#0284c7] flex items-center justify-center">
              <UserPlus className="w-4 h-4" />
            </div>
            <div>
              <h3 className="font-bold text-gray-900 text-base">Enroll New Client</h3>
              <p className="text-xs text-gray-500">Register member, allocate coach & assign plan</p>
            </div>
          </div>
          <button
            onClick={onClose}
            className="p-1.5 text-gray-400 hover:text-gray-700 hover:bg-gray-100 rounded-lg transition-colors"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <form onSubmit={handleSubmit} className="p-6 space-y-4 max-h-[80vh] overflow-y-auto">
          <div>
            <label className="block text-xs font-semibold text-gray-700 mb-1.5">
              Client Full Name *
            </label>
            <input
              type="text"
              required
              placeholder="e.g. Jessica Taylor"
              value={name}
              onChange={(e) => setName(e.target.value)}
              className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 placeholder-gray-400 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all"
            />
          </div>

          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">
                Email Address *
              </label>
              <input
                type="email"
                required
                placeholder="client@gmail.com"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 placeholder-gray-400 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">
                Phone Number
              </label>
              <input
                type="text"
                placeholder="+91 98765 43210"
                value={phone}
                onChange={(e) => setPhone(e.target.value)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 placeholder-gray-400 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all"
              />
            </div>
          </div>

          {/* Trainer Assignment & Plan */}
          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5 flex items-center gap-1.5">
                <Dumbbell className="w-3.5 h-3.5 text-gray-500" />
                Assigned Trainer
              </label>
              <select
                value={assignedTrainerId}
                onChange={(e) => setAssignedTrainerId(e.target.value)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all"
              >
                <option value="">Unassigned (No Coach)</option>
                {trainers.map((t) => (
                  <option key={t.id} value={t.id}>
                    {t.name} ({t.specialization})
                  </option>
                ))}
              </select>
            </div>

            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5 flex items-center gap-1.5">
                <Layers className="w-3.5 h-3.5 text-gray-500" />
                Membership Plan
              </label>
              <select
                value={planId}
                onChange={(e) => setPlanId(e.target.value)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all"
              >
                {plans.length === 0 ? (
                  <option value="">General Gym Access (₹999/month)</option>
                ) : (
                  plans.map((p) => (
                    <option key={p.id} value={p.id}>
                      {p.name} - ₹{p.price}/{p.billingCycle.toLowerCase()}
                    </option>
                  ))
                )}
              </select>
            </div>
          </div>

          <div>
            <label className="block text-xs font-semibold text-gray-700 mb-1.5 flex items-center gap-1.5">
              <Target className="w-3.5 h-3.5 text-gray-500" />
              Fitness Goal
            </label>
            <input
              type="text"
              placeholder="e.g. Hypertrophy & Fat Loss"
              value={fitnessGoal}
              onChange={(e) => setFitnessGoal(e.target.value)}
              className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 placeholder-gray-400 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all"
            />
          </div>

          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">
                Current Weight (kg)
              </label>
              <input
                type="number"
                value={currentWeight}
                onChange={(e) => setCurrentWeight(Number(e.target.value))}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 placeholder-gray-400 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">
                Target Weight (kg)
              </label>
              <input
                type="number"
                value={targetWeight}
                onChange={(e) => setTargetWeight(Number(e.target.value))}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 placeholder-gray-400 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all"
              />
            </div>
          </div>

          <div className="pt-3 flex justify-end gap-2 border-t border-gray-100">
            <button
              type="button"
              onClick={onClose}
              className="px-4 py-2 rounded-xl text-xs font-semibold text-gray-600 hover:bg-gray-100 transition-colors"
            >
              Cancel
            </button>
            <button
              type="submit"
              className="px-5 py-2.5 rounded-xl text-xs font-bold bg-[#4cd2fc] hover:bg-[#38bdf8] text-gray-900 transition-all shadow-sm flex items-center gap-2"
            >
              <UserPlus className="w-4 h-4 text-gray-900" /> Enroll Client
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};
