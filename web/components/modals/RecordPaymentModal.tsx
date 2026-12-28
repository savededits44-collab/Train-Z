'use client';

import React, { useState } from 'react';
import { useApp } from '@/context/AppContext';
import { X, CreditCard, ArrowDownLeft, ArrowUpRight } from 'lucide-react';
import { PaymentMethod, PaymentStatus, TransactionType } from '@/types';

interface RecordPaymentModalProps {
  isOpen: boolean;
  onClose: () => void;
}

export const RecordPaymentModal: React.FC<RecordPaymentModalProps> = ({ isOpen, onClose }) => {
  const { clients, trainers, addTransaction } = useApp();

  const [category, setCategory] = useState<'inflow' | 'outflow'>('inflow');
  const [amount, setAmount] = useState<number>(150);
  const [type, setType] = useState<TransactionType>('Personal Training');
  const [status, setStatus] = useState<PaymentStatus>('Completed');
  const [paymentMethod, setPaymentMethod] = useState<PaymentMethod>('Credit Card');
  const [selectedClientId, setSelectedClientId] = useState<string>(clients[0]?.id || '');
  const [selectedTrainerId, setSelectedTrainerId] = useState<string>(trainers[0]?.id || '');
  const [description, setDescription] = useState('');
  const [notes, setNotes] = useState('');

  if (!isOpen) return null;

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!amount || amount <= 0) return;

    const client = clients.find(c => c.id === selectedClientId);
    const trainer = trainers.find(t => t.id === selectedTrainerId);

    addTransaction({
      amount: Number(amount),
      type,
      category,
      status,
      paymentMethod,
      clientId: category === 'inflow' ? client?.id : undefined,
      clientName: category === 'inflow' ? client?.name : undefined,
      trainerId: trainer?.id,
      trainerName: trainer?.name,
      description: description || `${type} transaction`,
      notes: notes || undefined,
    });

    onClose();
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/30 backdrop-blur-sm animate-in fade-in">
      <div className="bg-white border border-gray-200 rounded-2xl w-full max-w-lg overflow-hidden shadow-2xl">
        <div className="flex items-center justify-between px-6 py-4 border-b border-gray-100">
          <div className="flex items-center gap-2.5">
            <div className="w-8 h-8 rounded-xl bg-amber-50 text-amber-600 flex items-center justify-center">
              <CreditCard className="w-4 h-4" />
            </div>
            <div>
              <h3 className="font-bold text-gray-900 text-base">Record Payment / Transaction</h3>
              <p className="text-xs text-gray-500">Log manual incoming revenue or operational outflow</p>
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
          {/* Flow Category Selector */}
          <div>
            <label className="block text-xs font-semibold text-gray-700 mb-2">
              Transaction Flow
            </label>
            <div className="grid grid-cols-2 gap-3">
              <button
                type="button"
                onClick={() => {
                  setCategory('inflow');
                  setType('Personal Training');
                }}
                className={`flex items-center justify-center gap-2 py-2.5 px-4 rounded-xl border text-xs font-semibold transition-all ${
                  category === 'inflow'
                    ? 'bg-emerald-50 border-emerald-300 text-emerald-800'
                    : 'bg-white border-gray-200 text-gray-600 hover:bg-gray-50'
                }`}
              >
                <ArrowDownLeft className="w-4 h-4 text-emerald-600" />
                Inflow (Revenue)
              </button>

              <button
                type="button"
                onClick={() => {
                  setCategory('outflow');
                  setType('Trainer Payout');
                }}
                className={`flex items-center justify-center gap-2 py-2.5 px-4 rounded-xl border text-xs font-semibold transition-all ${
                  category === 'outflow'
                    ? 'bg-red-50 border-red-300 text-red-800'
                    : 'bg-white border-gray-200 text-gray-600 hover:bg-gray-50'
                }`}
              >
                <ArrowUpRight className="w-4 h-4 text-red-600" />
                Outflow (Expense)
              </button>
            </div>
          </div>

          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">
                Amount (INR ₹) *
              </label>
              <div className="relative">
                <span className="absolute left-3.5 top-2.5 text-gray-500 font-bold text-sm">₹</span>
                <input
                  type="number"
                  required
                  min="1"
                  step="1"
                  value={amount}
                  onChange={(e) => setAmount(Number(e.target.value))}
                  className="w-full bg-white border border-gray-200 rounded-xl pl-8 pr-3.5 py-2.5 text-sm text-gray-900 placeholder-gray-400 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all font-bold"
                />
              </div>
            </div>
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">
                Category Type
              </label>
              <select
                value={type}
                onChange={(e) => setType(e.target.value as TransactionType)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100 transition-all"
              >
                {category === 'inflow' ? (
                  <>
                    <option value="Personal Training">Personal Training</option>
                    <option value="Membership">Membership Plan</option>
                    <option value="Merchandise">Merchandise / Cafe</option>
                    <option value="Other">Other Revenue</option>
                  </>
                ) : (
                  <>
                    <option value="Trainer Payout">Trainer Payout</option>
                    <option value="Equipment">Equipment / Maintenance</option>
                    <option value="Facility / Utilities">Facility / Utilities</option>
                    <option value="Other">Operational Expense</option>
                  </>
                )}
              </select>
            </div>
          </div>

          {/* Party Association */}
          {category === 'inflow' ? (
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">
                Paid by Member (Client)
              </label>
              <select
                value={selectedClientId}
                onChange={(e) => setSelectedClientId(e.target.value)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100 transition-all"
              >
                <option value="">Walk-in / Anonymous Member</option>
                {clients.map(c => (
                  <option key={c.id} value={c.id}>{c.name} ({c.id})</option>
                ))}
              </select>
            </div>
          ) : (
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">
                Paid to Trainer / Vendor
              </label>
              <select
                value={selectedTrainerId}
                onChange={(e) => setSelectedTrainerId(e.target.value)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100 transition-all"
              >
                <option value="">Gym Facility Vendor / Other</option>
                {trainers.map(t => (
                  <option key={t.id} value={t.id}>{t.name} (Pending: ₹{t.pendingPayout})</option>
                ))}
              </select>
            </div>
          )}

          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">
                Payment Method
              </label>
              <select
                value={paymentMethod}
                onChange={(e) => setPaymentMethod(e.target.value as PaymentMethod)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all font-medium"
              >
                <option value="UPI">UPI (Google Pay / PhonePe / Paytm)</option>
                <option value="Credit Card">Credit Card / POS</option>
                <option value="Bank Transfer">Direct Bank Wire / NEFT</option>
                <option value="Cash">Cash in Hand</option>
                <option value="Stripe">Stripe Checkout</option>
              </select>
            </div>
            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">
                Initial Status
              </label>
              <select
                value={status}
                onChange={(e) => setStatus(e.target.value as PaymentStatus)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100 transition-all"
              >
                <option value="Completed">Completed (Settled)</option>
                <option value="Pending">Pending Clearance</option>
              </select>
            </div>
          </div>

          <div>
            <label className="block text-xs font-semibold text-gray-700 mb-1.5">
              Description / Memo
            </label>
            <input
              type="text"
              placeholder="e.g. 10-Session PT Package or Dumbbell Maintenance"
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 placeholder-gray-400 focus:outline-none focus:border-amber-400 focus:ring-2 focus:ring-amber-100 transition-all"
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
              Post Transaction
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};
