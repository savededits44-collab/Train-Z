'use client';

import React, { useState } from 'react';
import { useApp } from '@/context/AppContext';
import { X, Calendar, Clock, MapPin, User, Award, Layers } from 'lucide-react';
import { BookingStatus } from '@/types';

interface AddBookingModalProps {
  isOpen: boolean;
  onClose: () => void;
}

export const AddBookingModal: React.FC<AddBookingModalProps> = ({ isOpen, onClose }) => {
  const { clients, trainers, plans, addBooking } = useApp();

  const [clientName, setClientName] = useState(clients[0]?.name || '');
  const [trainerName, setTrainerName] = useState(trainers[0]?.name || '');
  const [planId, setPlanId] = useState(plans[0]?.id || '');
  const [planName, setPlanName] = useState(plans[0]?.name || 'Standard Session');
  const [price, setPrice] = useState<number>(plans[0]?.price || 50);
  const [sessionType, setSessionType] = useState('1-on-1 Personal Training');
  const [date, setDate] = useState(new Date().toISOString().slice(0, 10));
  const [startTime, setStartTime] = useState('10:00 AM');
  const [duration, setDuration] = useState('60 mins');
  const [location, setLocation] = useState('Client Workout Location');
  const [status, setStatus] = useState<BookingStatus>('Active');
  const [notes, setNotes] = useState('');

  // Auto-sync plan details when plan changes
  const handlePlanChange = (selectedPlanId: string) => {
    setPlanId(selectedPlanId);
    const selected = plans.find(p => p.id === selectedPlanId);
    if (selected) {
      setPlanName(selected.name);
      setPrice(selected.price);
    }
  };

  // When client changes, auto-assign their trainer and plan if available
  const handleClientChange = (selectedName: string) => {
    setClientName(selectedName);
    const client = clients.find(c => c.name === selectedName);
    if (client) {
      if (client.assignedTrainerName && client.assignedTrainerName !== 'Unassigned') {
        setTrainerName(client.assignedTrainerName);
      }
      if (client.planId) {
        handlePlanChange(client.planId);
      } else if (client.planName) {
        setPlanName(client.planName);
        if (client.planAmount) setPrice(client.planAmount);
      }
    }
  };

  if (!isOpen) return null;

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!clientName.trim()) return;

    const matchedClient = clients.find(c => c.name.toLowerCase() === clientName.toLowerCase());
    const matchedTrainer = trainers.find(t => t.name.toLowerCase() === trainerName.toLowerCase());

    const timeString = `${startTime} (${duration})`;

    addBooking({
      clientId: matchedClient?.id,
      clientName: clientName.trim(),
      trainerId: matchedTrainer?.id,
      trainerName: trainerName.trim() || 'Unassigned Coach',
      planId: planId || undefined,
      planName: planName,
      planPrice: Number(price) || 50,
      amount: Number(price) || 50,
      sessionType,
      date,
      startTime,
      time: timeString,
      duration,
      location,
      status,
      notes,
    });

    onClose();
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/40 backdrop-blur-sm animate-fadeIn">
      <div className="bg-white border border-gray-200 rounded-2xl w-full max-w-lg overflow-hidden shadow-2xl">
        <div className="flex items-center justify-between px-6 py-4 border-b border-gray-100">
          <div className="flex items-center gap-2.5">
            <div className="w-8 h-8 rounded-xl bg-amber-50 text-amber-600 flex items-center justify-center">
              <Calendar className="w-4 h-4" />
            </div>
            <div>
              <h3 className="font-bold text-gray-900 text-base">Schedule New Booking</h3>
              <p className="text-xs text-gray-500">Create real-time session appointment with date, timing & pricing</p>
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
          {/* Client Selection */}
          <div>
            <label className="block text-xs font-semibold text-gray-700 mb-1.5 flex items-center gap-1.5">
              <User className="w-3.5 h-3.5 text-gray-500" /> Member (Client) *
            </label>
            {clients.length > 0 ? (
              <select
                value={clientName}
                onChange={(e) => handleClientChange(e.target.value)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100"
              >
                {clients.map(c => (
                  <option key={c.id} value={c.name}>{c.name} ({c.email})</option>
                ))}
              </select>
            ) : (
              <input
                type="text"
                required
                placeholder="Client full name"
                value={clientName}
                onChange={(e) => setClientName(e.target.value)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100"
              />
            )}
          </div>

          {/* Trainer Selection */}
          <div>
            <label className="block text-xs font-semibold text-gray-700 mb-1.5 flex items-center gap-1.5">
              <Award className="w-3.5 h-3.5 text-gray-500" /> Assigned Coach / Trainer
            </label>
            {trainers.length > 0 ? (
              <select
                value={trainerName}
                onChange={(e) => setTrainerName(e.target.value)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100"
              >
                <option value="Unassigned">Unassigned</option>
                {trainers.map(t => (
                  <option key={t.id} value={t.name}>{t.name} ({t.specialization})</option>
                ))}
              </select>
            ) : (
              <input
                type="text"
                placeholder="Trainer name"
                value={trainerName}
                onChange={(e) => setTrainerName(e.target.value)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100"
              />
            )}
          </div>

          {/* Plan & Price Section */}
          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5 flex items-center gap-1.5">
                <Layers className="w-3.5 h-3.5 text-gray-500" /> Membership Plan
              </label>
              {plans.length > 0 ? (
                <select
                  value={planId}
                  onChange={(e) => handlePlanChange(e.target.value)}
                  className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100"
                >
                  {plans.map(p => (
                    <option key={p.id} value={p.id}>{p.name} (₹{p.price})</option>
                  ))}
                </select>
              ) : (
                <input
                  type="text"
                  placeholder="Basic Plan"
                  value={planName}
                  onChange={(e) => setPlanName(e.target.value)}
                  className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100"
                />
              )}
            </div>

            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5 flex items-center gap-1.5">
                <span className="text-sm font-bold text-[#0284c7]">₹</span> Plan / Session Price (₹) *
              </label>
              <div className="relative">
                <span className="absolute left-3.5 top-2.5 text-gray-600 text-sm font-bold">₹</span>
                <input
                  type="number"
                  required
                  min="0"
                  step="1"
                  value={price}
                  onChange={(e) => setPrice(Number(e.target.value))}
                  className="w-full bg-white border border-gray-200 rounded-xl pl-8 pr-3.5 py-2.5 text-sm text-gray-900 font-bold focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20"
                />
              </div>
            </div>
          </div>

          {/* Session Type */}
          <div>
            <label className="block text-xs font-semibold text-gray-700 mb-1.5">Session Type</label>
            <select
              value={sessionType}
              onChange={(e) => setSessionType(e.target.value)}
              className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100"
            >
              <option value="1-on-1 Personal Training">1-on-1 Personal Training</option>
              <option value="Cardio & HIIT Conditioning">Cardio & HIIT Conditioning</option>
              <option value="Strength & Form Assessment">Strength & Form Assessment</option>
              <option value="Nutrition & Diet Consultation">Nutrition & Diet Consultation</option>
              <option value="Recovery & Mobility Therapy">Recovery & Mobility Therapy</option>
            </select>
          </div>

          {/* Date & Start Timing */}
          <div className="grid grid-cols-3 gap-3">
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5 flex items-center gap-1.5">
                <Calendar className="w-3.5 h-3.5 text-gray-500" /> Booking Date *
              </label>
              <input
                type="date"
                required
                value={date}
                onChange={(e) => setDate(e.target.value)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3 py-2.5 text-xs text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5 flex items-center gap-1.5">
                <Clock className="w-3.5 h-3.5 text-gray-500" /> Start Timing *
              </label>
              <select
                value={startTime}
                onChange={(e) => setStartTime(e.target.value)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3 py-2.5 text-xs text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100"
              >
                <option value="06:00 AM">06:00 AM</option>
                <option value="07:00 AM">07:00 AM</option>
                <option value="08:00 AM">08:00 AM</option>
                <option value="09:00 AM">09:00 AM</option>
                <option value="10:00 AM">10:00 AM</option>
                <option value="11:00 AM">11:00 AM</option>
                <option value="12:00 PM">12:00 PM</option>
                <option value="01:00 PM">01:00 PM</option>
                <option value="02:00 PM">02:00 PM</option>
                <option value="03:00 PM">03:00 PM</option>
                <option value="04:00 PM">04:00 PM</option>
                <option value="05:00 PM">05:00 PM</option>
                <option value="06:00 PM">06:00 PM</option>
                <option value="07:00 PM">07:00 PM</option>
                <option value="08:00 PM">08:00 PM</option>
              </select>
            </div>

            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">Duration</label>
              <select
                value={duration}
                onChange={(e) => setDuration(e.target.value)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3 py-2.5 text-xs text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100"
              >
                <option value="30 mins">30 mins</option>
                <option value="45 mins">45 mins</option>
                <option value="60 mins">60 mins</option>
                <option value="90 mins">90 mins</option>
                <option value="120 mins">120 mins</option>
              </select>
            </div>
          </div>

          {/* Location & Status */}
          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5 flex items-center gap-1.5">
                <MapPin className="w-3.5 h-3.5 text-gray-500" /> Location / Studio
              </label>
              <input
                type="text"
                placeholder="Client Workout Location"
                value={location}
                onChange={(e) => setLocation(e.target.value)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100"
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">Initial Status</label>
              <select
                value={status}
                onChange={(e) => setStatus(e.target.value as BookingStatus)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100"
              >
                <option value="Active">Active (Ongoing / Scheduled)</option>
                <option value="Closed">Closed (Completed)</option>
                <option value="Cancelled">Cancelled</option>
              </select>
            </div>
          </div>

          {/* Notes */}
          <div>
            <label className="block text-xs font-semibold text-gray-700 mb-1.5">Special Instructions / Notes</label>
            <textarea
              rows={2}
              placeholder="Focus on squat form, warm up beforehand..."
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
              className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 placeholder-gray-400 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100"
            />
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
              className="px-5 py-2 rounded-xl text-xs font-semibold bg-gray-900 hover:bg-gray-800 text-white transition-all shadow-sm"
            >
              Confirm Booking
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};
