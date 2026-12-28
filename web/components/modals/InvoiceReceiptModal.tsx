'use client';

import React from 'react';
import { Transaction } from '@/types';
import { X, Printer, Download, CheckCircle2, Building, ShieldCheck } from 'lucide-react';

interface InvoiceReceiptModalProps {
  isOpen: boolean;
  onClose: () => void;
  transaction: Transaction | null;
}

export const InvoiceReceiptModal: React.FC<InvoiceReceiptModalProps> = ({ isOpen, onClose, transaction }) => {
  if (!isOpen || !transaction) return null;

  const handlePrint = () => {
    window.print();
  };

  const isCompleted = transaction.status === 'Completed';

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/40 backdrop-blur-sm animate-in fade-in">
      <div className="bg-white border border-gray-200 rounded-2xl w-full max-w-lg overflow-hidden shadow-2xl flex flex-col max-h-[90vh]">
        {/* Top Actions */}
        <div className="flex items-center justify-between px-6 py-4 border-b border-gray-100 bg-gray-50/50">
          <div className="flex items-center gap-2">
            <ShieldCheck className="w-4 h-4 text-emerald-600" />
            <span className="text-xs font-bold text-gray-700 uppercase tracking-wider">Official Ledger Record</span>
          </div>
          <div className="flex items-center gap-2">
            <button
              onClick={handlePrint}
              className="p-1.5 text-gray-500 hover:text-gray-900 hover:bg-gray-100 rounded-lg transition-colors flex items-center gap-1.5 text-xs font-semibold px-2.5"
            >
              <Printer className="w-3.5 h-3.5" /> Print
            </button>
            <button
              onClick={onClose}
              className="p-1.5 text-gray-400 hover:text-gray-900 hover:bg-gray-100 rounded-lg transition-colors"
            >
              <X className="w-4 h-4" />
            </button>
          </div>
        </div>

        {/* Printable Receipt Body */}
        <div className="p-8 overflow-y-auto space-y-6 text-gray-800" id="printable-receipt">
          {/* Header */}
          <div className="flex justify-between items-start border-b border-gray-100 pb-6">
            <div>
              <div className="flex items-center gap-2 mb-2">
                <div className="w-8 h-8 rounded-xl bg-gray-900 text-[#4cd2fc] flex items-center justify-center font-black text-sm">
                  Z
                </div>
                <span className="font-black text-lg text-gray-900 tracking-tight">Train Z Fitness</span>
              </div>
              <p className="text-xs text-gray-500">742 Evergreen Fitness Blvd, Suite 400</p>
              <p className="text-xs text-gray-500">Metro City, NY 10001 · +1 (800) TRAIN-Z</p>
            </div>
            <div className="text-right">
              <span className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-xs font-bold ${
                isCompleted ? 'bg-emerald-50 text-emerald-700 border border-emerald-200' : 'bg-amber-50 text-amber-700 border border-amber-200'
              }`}>
                <CheckCircle2 className="w-3 h-3" />
                {transaction.status}
              </span>
              <p className="text-xs font-mono font-bold text-gray-900 mt-2">{transaction.invoiceNumber}</p>
              <p className="text-[11px] text-gray-400">{transaction.date}</p>
            </div>
          </div>

          {/* Details Grid */}
          <div className="grid grid-cols-2 gap-4 text-xs">
            <div className="p-3 bg-gray-50 rounded-xl">
              <span className="text-[10px] text-gray-400 font-bold uppercase tracking-wider block mb-1">
                {transaction.category === 'inflow' ? 'Billed To Client' : 'Disbursed To Trainer'}
              </span>
              <p className="font-bold text-gray-900 text-sm">
                {transaction.clientName || transaction.trainerName || 'General Fitness Account'}
              </p>
              <p className="text-gray-500 mt-0.5">
                ID: {transaction.clientId || transaction.trainerId || 'N/A'}
              </p>
            </div>

            <div className="p-3 bg-gray-50 rounded-xl">
              <span className="text-[10px] text-gray-400 font-bold uppercase tracking-wider block mb-1">
                Payment Method & Flow
              </span>
              <p className="font-bold text-gray-900 text-sm">{transaction.paymentMethod}</p>
              <p className="text-gray-500 capitalize mt-0.5 font-medium">
                Type: {transaction.category === 'inflow' ? 'Incoming Inflow' : 'Operational Outflow'}
              </p>
            </div>
          </div>

          {/* Breakdown Table */}
          <div className="border border-gray-100 rounded-xl overflow-hidden">
            <table className="w-full text-left text-xs">
              <thead className="bg-gray-50 text-gray-500 border-b border-gray-100 font-semibold uppercase text-[10px]">
                <tr>
                  <th className="p-3">Item / Description</th>
                  <th className="p-3">Category</th>
                  <th className="p-3 text-right">Amount</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-gray-100">
                <tr>
                  <td className="p-3">
                    <p className="font-bold text-gray-900">{transaction.description}</p>
                    {transaction.notes && (
                      <p className="text-[11px] text-gray-400 mt-0.5">{transaction.notes}</p>
                    )}
                  </td>
                  <td className="p-3 text-gray-600">{transaction.type}</td>
                  <td className="p-3 text-right font-bold text-gray-900 font-mono">
                    ₹{transaction.amount.toFixed(2)}
                  </td>
                </tr>
              </tbody>
            </table>
          </div>

          {/* Total */}
          <div className="flex justify-between items-center pt-2 border-t border-gray-100">
            <div>
              <p className="text-xs text-gray-400">Total Transaction Value</p>
              <p className="text-[11px] text-gray-400">Transaction ID: {transaction.id}</p>
            </div>
            <div className="text-right">
              <span className="text-2xl font-black text-gray-900 font-mono">
                ₹{transaction.amount.toFixed(2)}
              </span>
              <p className="text-[10px] text-emerald-600 font-semibold">INR (₹) Verified</p>
            </div>
          </div>
        </div>

        {/* Footer */}
        <div className="p-4 bg-gray-50 border-t border-gray-100 flex justify-end">
          <button
            onClick={onClose}
            className="px-5 py-2 rounded-xl text-xs font-semibold bg-gray-900 hover:bg-gray-800 text-white transition-colors"
          >
            Close Receipt
          </button>
        </div>
      </div>
    </div>
  );
};
