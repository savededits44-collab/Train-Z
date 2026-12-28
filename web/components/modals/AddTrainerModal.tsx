'use client';

import React, { useState } from 'react';
import { useApp } from '@/context/AppContext';
import { X, UserPlus, Percent } from 'lucide-react';

interface AddTrainerModalProps {
  isOpen: boolean;
  onClose: () => void;
}

export const AddTrainerModal: React.FC<AddTrainerModalProps> = ({ isOpen, onClose }) => {
  const { addTrainer } = useApp();
  const [name, setName] = useState('');
  const [email, setEmail] = useState('');
  const [phone, setPhone] = useState('');
  const [specialization, setSpecialization] = useState('Strength & Conditioning');
  const [commissionRate, setCommissionRate] = useState(70);
  const [bio, setBio] = useState('');

  if (!isOpen) return null;

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!name.trim() || !email.trim()) return;
    addTrainer({
      name: name.trim(),
      email: email.trim(),
      phone: phone.trim() || 'N/A',
      specialization,
      bio: bio.trim() || 'Professional fitness trainer at Train Z.',
      commissionRate: Number(commissionRate) || 70,
    });
    setName(''); setEmail(''); setPhone(''); setBio('');
    onClose();
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/40 backdrop-blur-sm animate-in">
      <div className="bg-white rounded-2xl border border-gray-200 w-full max-w-lg shadow-2xl overflow-hidden">
        <div className="flex items-center justify-between px-6 py-4 border-b border-gray-100">
          <div className="flex items-center gap-2.5">
            <div className="w-8 h-8 rounded-xl bg-[#4cd2fc]/10 text-[#0284c7] flex items-center justify-center">
              <UserPlus className="w-4 h-4" />
            </div>
            <div>
              <h3 className="font-bold text-gray-900">Add New Trainer</h3>
              <p className="text-xs text-gray-400 mt-0.5">Register a certified coach to the roster</p>
            </div>
          </div>
          <button onClick={onClose} className="p-1.5 text-gray-400 hover:text-gray-700 hover:bg-gray-100 rounded-lg transition-colors">
            <X className="w-4 h-4" />
          </button>
        </div>

        <form onSubmit={handleSubmit} className="p-6 space-y-4">
          <div>
            <label className="block text-xs font-semibold text-gray-700 mb-1.5">Full Name *</label>
            <input type="text" required placeholder="e.g. Victor Stone" value={name} onChange={e => setName(e.target.value)}
              className="w-full border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 placeholder-gray-400 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all" />
          </div>

          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">Email *</label>
              <input type="email" required placeholder="coach@trainz.in" value={email} onChange={e => setEmail(e.target.value)}
                className="w-full border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 placeholder-gray-400 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all" />
            </div>
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">Phone</label>
              <input type="text" placeholder="+91 98765 43210" value={phone} onChange={e => setPhone(e.target.value)}
                className="w-full border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 placeholder-gray-400 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all" />
            </div>
          </div>

          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">Specialization</label>
              <select value={specialization} onChange={e => setSpecialization(e.target.value)}
                className="w-full border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 bg-white focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all">
                <option value="Strength & Conditioning">Strength & Conditioning</option>
                <option value="Hypertrophy & Bodybuilding">Hypertrophy & Bodybuilding</option>
                <option value="Functional HIIT & Mobility">Functional HIIT & Mobility</option>
                <option value="Endurance & Sports Diet">Endurance & Sports Diet</option>
                <option value="Combat Boxing & Agility">Combat Boxing & Agility</option>
                <option value="Rehab & Posture Longevity">Rehab & Posture Longevity</option>
              </select>
            </div>
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5 flex items-center gap-1">
                <Percent className="w-3 h-3 text-gray-500" /> Commission Rate (%)
              </label>
              <input type="number" min="30" max="90" value={commissionRate} onChange={e => setCommissionRate(Number(e.target.value))}
                className="w-full border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 font-mono focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all" />
            </div>
          </div>

          <div>
            <label className="block text-xs font-semibold text-gray-700 mb-1.5">Bio / Background</label>
            <textarea rows={2} placeholder="Certifications, coaching experience..." value={bio} onChange={e => setBio(e.target.value)}
              className="w-full border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 placeholder-gray-400 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all" />
          </div>

          <div className="flex justify-end gap-3 pt-2">
            <button type="button" onClick={onClose} className="px-4 py-2 rounded-xl text-xs font-semibold text-gray-500 hover:text-gray-700 hover:bg-gray-100 transition-colors">Cancel</button>
            <button type="submit" className="px-5 py-2.5 rounded-xl text-xs font-bold bg-[#4cd2fc] hover:bg-[#38bdf8] text-gray-900 shadow-sm transition-all flex items-center gap-2">
              <UserPlus className="w-4 h-4 text-gray-900" /> Save Trainer
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};
