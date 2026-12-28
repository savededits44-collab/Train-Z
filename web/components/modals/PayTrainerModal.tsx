'use client';

import React, { useState } from 'react';
import { useApp } from '@/context/AppContext';
import { Trainer, PaymentMethod } from '@/types';
import { X, CreditCard, CheckCircle2 } from 'lucide-react';

interface PayTrainerModalProps {
  isOpen: boolean;
  onClose: () => void;
  trainer: Trainer | null;
}

export const PayTrainerModal: React.FC<PayTrainerModalProps> = ({ isOpen, onClose, trainer }) => {
  const { payTrainer } = useApp();

  const [amount, setAmount] = useState<number>(trainer?.pendingPayout || 500);
  const [method, setMethod] = useState<PaymentMethod>('Bank Transfer');
  const [isSuccess, setIsSuccess] = useState(false);

  // Sync state if trainer changes
  React.useEffect(() => {
    if (trainer) {
      queueMicrotask(() => {
        setAmount(trainer.pendingPayout > 0 ? trainer.pendingPayout : 250);
        setIsSuccess(false);
      });
    }
  }, [trainer]);

  if (!isOpen || !trainer) return null;

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (amount <= 0) return;

    payTrainer(trainer.id, Number(amount), method);
    setIsSuccess(true);
    setTimeout(() => {
      setIsSuccess(false);
      onClose();
    }, 1200);
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/30 backdrop-blur-sm animate-in fade-in">
      <div className="bg-white border border-gray-200 rounded-2xl w-full max-w-md overflow-hidden shadow-2xl">
        <div className="flex items-center justify-between px-6 py-4 border-b border-gray-100">
          <div className="flex items-center gap-2.5">
            <div className="w-8 h-8 rounded-xl bg-[#4cd2fc]/20 text-[#0284c7] flex items-center justify-center">
              <CreditCard className="w-4 h-4" />
            </div>
            <div>
              <h3 className="font-bold text-gray-900 text-base">Disburse Trainer Payout</h3>
              <p className="text-xs text-gray-500">Settle commission & monthly accrued earnings</p>
            </div>
          </div>
          <button
            onClick={onClose}
            className="p-1.5 text-gray-400 hover:text-gray-700 hover:bg-gray-100 rounded-lg transition-colors"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {isSuccess ? (
          <div className="p-8 text-center space-y-3">
            <div className="w-12 h-12 rounded-full bg-emerald-100 text-emerald-600 flex items-center justify-center mx-auto">
              <CheckCircle2 className="w-6 h-6" />
            </div>
            <h4 className="font-bold text-gray-900 text-lg">Payout Disbursed!</h4>
            <p className="text-xs text-gray-500">
              Successfully paid <span className="font-bold text-gray-900">₹{amount.toLocaleString()}</span> to {trainer.name}.
            </p>
          </div>
        ) : (
          <form onSubmit={handleSubmit} className="p-6 space-y-4">
            {/* Trainer Snapshot */}
            <div className="p-3.5 bg-gray-50 rounded-xl border border-gray-100 flex items-center gap-3">
              <img
                src={trainer.avatar}
                alt={trainer.name}
                className="w-10 h-10 rounded-xl object-cover"
              />
              <div className="flex-1 min-w-0">
                <p className="font-bold text-gray-900 text-sm truncate">{trainer.name}</p>
                <p className="text-xs text-gray-500">{trainer.specialization}</p>
              </div>
              <div className="text-right">
                <p className="text-[10px] text-gray-400 uppercase font-semibold">Accrued Due</p>
                <p className="text-sm font-black text-amber-600">₹{trainer.pendingPayout.toLocaleString()}</p>
              </div>
            </div>

            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">
                Disbursement Amount (INR ₹) *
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
                  className="w-full bg-white border border-gray-200 rounded-xl pl-8 pr-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 font-bold transition-all"
                />
              </div>
              <div className="flex justify-between items-center mt-1">
                <button
                  type="button"
                  onClick={() => setAmount(trainer.pendingPayout)}
                  className="text-[11px] text-[#0284c7] hover:underline font-semibold"
                >
                  Pay full accrued balance (₹{trainer.pendingPayout})
                </button>
              </div>
            </div>

            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">
                Disbursement Channel
              </label>
              <select
                value={method}
                onChange={(e) => setMethod(e.target.value as PaymentMethod)}
                className="w-full bg-white border border-gray-200 rounded-xl px-3.5 py-2.5 text-sm text-gray-900 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all font-medium"
              >
                <option value="UPI">UPI (Google Pay / PhonePe / Paytm)</option>
                <option value="Bank Transfer">Direct Bank Wire / NEFT</option>
                <option value="Stripe">Stripe Connect Payout</option>
                <option value="Cash">Physical Cash Receipt</option>
                <option value="Credit Card">Corporate Debit Card</option>
              </select>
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
                Confirm Payout
              </button>
            </div>
          </form>
        )}
      </div>
    </div>
  );
};
