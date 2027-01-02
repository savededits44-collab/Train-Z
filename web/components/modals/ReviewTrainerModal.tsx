'use client';

import React, { useState, useEffect } from 'react';
import { useApp } from '@/context/AppContext';
import { Trainer } from '@/types';
import {
  getSecureDocumentUrl,
  subscribeToTrainerPrivate,
  subscribeToTrainerSubmissions,
} from '@/lib/firebaseServices';
import {
  X,
  CheckCircle2,
  XCircle,
  ShieldCheck,
  Award,
  Mail,
  Phone,
  Calendar,
  Briefcase,
  Percent,
  AlertCircle,
  FileText,
  ExternalLink,
  History,
  Ban,
  RotateCcw,
} from 'lucide-react';

interface ReviewTrainerModalProps {
  trainer: Trainer | null;
  isOpen: boolean;
  onClose: () => void;
}

type ActionMode = 'none' | 'reject' | 'changes' | 'suspend' | 'reactivate';

export const ReviewTrainerModal: React.FC<ReviewTrainerModalProps> = ({
  trainer,
  isOpen,
  onClose,
}) => {
  const {
    approveTrainer,
    rejectTrainer,
    requestTrainerChanges,
    suspendTrainer,
    reactivateTrainer,
  } = useApp();

  const [commissionRate, setCommissionRate] = useState<number>(70);
  const [actionMode, setActionMode] = useState<ActionMode>('none');
  const [notes, setNotes] = useState<string>('');
  const [isSubmitting, setIsSubmitting] = useState<boolean>(false);
  const [successFeedback, setSuccessFeedback] = useState<string | null>(null);
  const [errorFeedback, setErrorFeedback] = useState<string | null>(null);

  const [privateDoc, setPrivateDoc] = useState<Record<string, unknown> | null>(null);
  const [submissions, setSubmissions] = useState<Array<Record<string, unknown>>>([]);
  const [docUrls, setDocUrls] = useState<Record<string, string>>({});

  useEffect(() => {
    if (!trainer || !isOpen) return;
    queueMicrotask(() => {
      setCommissionRate(trainer.commissionRate || 70);
      setActionMode('none');
      setNotes('');
      setSuccessFeedback(null);
      setErrorFeedback(null);
      setDocUrls({});
    });

    const u1 = subscribeToTrainerPrivate(trainer.id, setPrivateDoc);
    const u2 = subscribeToTrainerSubmissions(trainer.id, setSubmissions);
    return () => {
      u1();
      u2();
    };
  }, [trainer, isOpen]);

  useEffect(() => {
    if (!privateDoc) return;
    const pendingChanges = privateDoc.pendingChanges as Record<string, unknown> | undefined;
    const paths = [
      privateDoc.idProofPath,
      ...((Array.isArray(privateDoc.certificationPaths) ? privateDoc.certificationPaths : []) as unknown[]),
      pendingChanges?.idProofPath,
      ...((Array.isArray(pendingChanges?.certificationPaths) ? pendingChanges.certificationPaths : []) as unknown[]),
    ].filter((p): p is string => typeof p === 'string' && p.trim().length > 0);

    paths.forEach((p) => {
      if (docUrls[p]) return;
      getSecureDocumentUrl(p)
        .then((url) => setDocUrls((prev) => ({ ...prev, [p]: url })))
        .catch(() => {});
    });
  }, [privateDoc, docUrls]);

  if (!isOpen || !trainer) return null;

  const isSuspended = trainer.status === 'Suspended';
  const isApproved = trainer.status === 'Active';
  const pendingChanges = privateDoc?.pendingChanges as Record<string, unknown> | undefined;
  const privatePhone = (privateDoc?.phoneNumber as string | undefined) || trainer.phone;
  const idProofPath = privateDoc?.idProofPath as string | undefined;
  const certPaths = Array.isArray(privateDoc?.certificationPaths)
    ? (privateDoc.certificationPaths as string[])
    : [];

  const handleAction = async (
    kind: 'approve' | 'approve_docs' | 'reject' | 'changes' | 'changes_docs' | 'suspend' | 'reactivate'
  ) => {
    setErrorFeedback(null);
    if (['reject', 'changes', 'changes_docs', 'suspend', 'reactivate'].includes(kind) && !notes.trim()) {
      setErrorFeedback('Please enter a reason / notes before continuing.');
      return;
    }
    setIsSubmitting(true);
    try {
      if (kind === 'approve') {
        await approveTrainer(trainer.id, commissionRate, trainer.verificationStatus, false);
        setSuccessFeedback(`${trainer.name} is now Approved & Live in the App.`);
      } else if (kind === 'approve_docs') {
        await approveTrainer(trainer.id, commissionRate, trainer.verificationStatus, true);
        setSuccessFeedback(`Updated documents for ${trainer.name} approved.`);
      } else if (kind === 'reject') {
        await rejectTrainer(trainer.id, notes.trim(), trainer.verificationStatus);
        setSuccessFeedback(`Application for ${trainer.name} was rejected.`);
      } else if (kind === 'changes') {
        await requestTrainerChanges(trainer.id, notes.trim(), trainer.verificationStatus, false);
        setSuccessFeedback(`Requested changes from ${trainer.name}.`);
      } else if (kind === 'changes_docs') {
        await requestTrainerChanges(trainer.id, notes.trim(), trainer.verificationStatus, true);
        setSuccessFeedback(`Requested updates on ${trainer.name}'s documents.`);
      } else if (kind === 'suspend') {
        const res = await suspendTrainer(trainer.id, notes.trim());
        setSuccessFeedback(
          `Suspended. ${res?.cancelledRequests ?? 0} pending request(s) cancelled, ${res?.flaggedBookings ?? 0} booking(s) flagged.`
        );
      } else if (kind === 'reactivate') {
        await reactivateTrainer(trainer.id, notes.trim());
        setSuccessFeedback(`${trainer.name} has been reactivated.`);
      }
      setTimeout(() => onClose(), 1000);
    } catch (err) {
      setErrorFeedback(err instanceof Error ? err.message : 'Action failed. Please refresh and try again.');
      setIsSubmitting(false);
    }
  };

  const renderDocRow = (path: string, label: string) => {
    const href = docUrls[path];
    return (
      <div
        key={`${label}_${path}`}
        className="flex items-center justify-between gap-2 px-3 py-2 rounded-xl bg-white border border-gray-200 text-xs"
      >
        <span className="flex items-center gap-1.5 text-gray-700 font-medium truncate">
          <FileText className="w-3.5 h-3.5 text-gray-900 shrink-0" />
          {label}
        </span>
        {href ? (
          <a
            href={href}
            target="_blank"
            rel="noreferrer"
            className="inline-flex items-center gap-1 text-gray-900 hover:underline font-semibold shrink-0"
          >
            View <ExternalLink className="w-3 h-3" />
          </a>
        ) : (
          <span className="text-gray-400 truncate max-w-[160px]">{path}</span>
        )}
      </div>
    );
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/60 backdrop-blur-sm animate-fadeIn">
      <div
        className="bg-white w-full max-w-2xl rounded-[28px] shadow-2xl border border-gray-100 overflow-hidden flex flex-col max-h-[92vh] animate-scaleUp"
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div className="px-6 py-5 border-b border-gray-100 flex items-center justify-between bg-white">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-2xl bg-[#111111] flex items-center justify-center text-[#B2FF59]">
              <ShieldCheck className="w-5 h-5" />
            </div>
            <div>
              <h2 className="text-xl font-bold text-gray-900 tracking-tight">Trainer Application Review</h2>
              <p className="text-xs text-gray-500">
                Real-time verification &amp; profile sync with Train Z app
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
          {successFeedback && (
            <div className="p-4 rounded-2xl bg-emerald-500 text-white flex items-center gap-3 shadow-lg">
              <CheckCircle2 className="w-6 h-6 shrink-0" />
              <p className="text-sm font-bold">{successFeedback}</p>
            </div>
          )}

          {errorFeedback && (
            <div className="p-3.5 rounded-2xl bg-red-50 border border-red-200 text-red-700 flex items-center gap-2 text-xs font-medium">
              <AlertCircle className="w-4 h-4 shrink-0" />
              <span>{errorFeedback}</span>
            </div>
          )}

          {/* Profile Card */}
          <div className="flex flex-col sm:flex-row items-center sm:items-start gap-5 p-4 rounded-2xl bg-gray-50 border border-gray-100">
            <img
              src={trainer.avatar || 'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=200&auto=format&fit=crop&q=80'}
              alt={trainer.name}
              className="w-20 h-20 rounded-2xl object-cover border-2 border-white shadow-sm"
            />
            <div className="flex-1 text-center sm:text-left">
              <div className="flex flex-wrap items-center justify-center sm:justify-start gap-2">
                <h3 className="text-lg font-bold text-gray-900">{trainer.name}</h3>
                <span
                  className={`inline-flex items-center px-2.5 py-0.5 rounded-full text-xs font-semibold ${
                    isApproved
                      ? 'bg-emerald-50 text-emerald-700 border border-emerald-200'
                      : isSuspended || trainer.status === 'Rejected'
                      ? 'bg-red-50 text-red-700 border border-red-200'
                      : 'bg-amber-50 text-amber-700 border border-amber-200'
                  }`}
                >
                  {trainer.status}
                </span>
                {trainer.submissionVersion ? (
                  <span className="text-[11px] font-semibold text-gray-500">
                    v{trainer.submissionVersion}
                  </span>
                ) : null}
              </div>
              <p className="text-sm font-medium text-gray-700 mt-0.5 flex items-center justify-center sm:justify-start gap-1">
                <Briefcase className="w-3.5 h-3.5 text-gray-500" />
                {trainer.specialization || 'Fitness Coach'}
              </p>
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2 mt-3 text-xs text-gray-600">
                <div className="flex items-center gap-1.5"><Mail className="w-3.5 h-3.5 text-gray-400" /><span className="truncate">{trainer.email || '—'}</span></div>
                <div className="flex items-center gap-1.5"><Phone className="w-3.5 h-3.5 text-gray-400" /><span>{privatePhone || '—'}</span></div>
                <div className="flex items-center gap-1.5"><Calendar className="w-3.5 h-3.5 text-gray-400" /><span>Applied: {trainer.joinedTimeLabel || trainer.appliedDate || trainer.joinedDate || 'Recently'}</span></div>
                <div className="flex items-center gap-1.5"><Award className="w-3.5 h-3.5 text-gray-400" /><span>{trainer.experience || 'Certified Trainer'}</span></div>
              </div>
            </div>
          </div>

          {/* Bio */}
          <div>
            <label className="text-xs font-semibold text-gray-500 uppercase tracking-wider block mb-1.5">
              Trainer Bio
            </label>
            <div className="p-3.5 bg-gray-50 border border-gray-200/80 rounded-xl text-sm text-gray-700 leading-relaxed italic">
              &quot;{trainer.bio || 'No biography provided.'}&quot;
            </div>
          </div>

          {/* Full Mobile Profile Details (Synced from users & trainer_profiles) */}
          <div className="p-4 rounded-2xl bg-gray-50/80 border border-gray-100 space-y-3">
            <div className="flex items-center justify-between">
              <label className="text-xs font-semibold text-gray-700 uppercase tracking-wider">
                Full Trainer Profile Details
              </label>
              {typeof trainer.profileCompletionScore === 'number' && (
                <span className="text-[11px] font-bold px-2 py-0.5 rounded-full bg-[#111111] text-[#B2FF59]">
                  {trainer.profileCompletionScore}% Complete
                </span>
              )}
            </div>

            <div className="grid grid-cols-2 sm:grid-cols-3 gap-2.5 text-xs">
              <div>
                <p className="text-gray-400">Category</p>
                <p className="font-semibold text-gray-900">{trainer.category || 'TRAINER'}</p>
              </div>
              <div>
                <p className="text-gray-400">Gender</p>
                <p className="font-semibold text-gray-900">{trainer.gender || '—'}</p>
              </div>
              <div>
                <p className="text-gray-400">Trains Gender</p>
                <p className="font-semibold text-gray-900">{trainer.trainsGenderPreference || 'Same-gender default'}</p>
              </div>
              <div>
                <p className="text-gray-400">Hourly Rate</p>
                <p className="font-semibold text-gray-900">{trainer.hourlyRate ? `₹${trainer.hourlyRate}/hr` : '—'}</p>
              </div>
              <div>
                <p className="text-gray-400">Date of Birth</p>
                <p className="font-semibold text-gray-900">{trainer.dateOfBirth || '—'}</p>
              </div>
              <div>
                <p className="text-gray-400">Travel Radius</p>
                <p className="font-semibold text-gray-900">
                  {typeof trainer.travelRadiusKm === 'number' ? `${trainer.travelRadiusKm} km` : '—'}
                </p>
              </div>
              <div>
                <p className="text-gray-400">Training Mode</p>
                <p className="font-semibold text-gray-900">
                  {[
                    trainer.trainsAtHome ? 'Home' : null,
                    trainer.trainsAtGym ? 'Gym' : null,
                  ].filter(Boolean).join(' & ') || '—'}
                </p>
              </div>
              <div className="col-span-2 sm:col-span-3">
                <p className="text-gray-400">Working Schedule</p>
                <p className="font-semibold text-gray-900">
                  {trainer.workingDays && trainer.workingDays.length > 0
                    ? trainer.workingDays.join(', ')
                    : '—'}
                  {trainer.workingHours ? ` · ${trainer.workingHours}` : ''}
                </p>
              </div>
              {Array.isArray(trainer.certifications) && trainer.certifications.length > 0 && (
                <div className="col-span-2 sm:col-span-3 pt-1">
                  <p className="text-gray-400 mb-1.5">Qualifications &amp; Certifications</p>
                  <div className="flex flex-wrap gap-1.5">
                    {trainer.certifications.map((cert) => (
                      <span
                        key={cert}
                        className="inline-flex items-center gap-1 text-[11px] font-semibold px-2.5 py-1 rounded-full bg-emerald-50 text-emerald-800 border border-emerald-200"
                      >
                        <Award className="w-3 h-3 text-emerald-600" />
                        {cert}
                      </span>
                    ))}
                  </div>
                </div>
              )}
              {trainer.cityId && (
                <div>
                  <p className="text-gray-400">City</p>
                  <p className="font-semibold text-gray-900">{trainer.cityId}</p>
                </div>
              )}
              {trainer.submittedAt && (
                <div className="col-span-2">
                  <p className="text-gray-400">Submitted At</p>
                  <p className="font-semibold text-gray-900">{trainer.submittedAt}</p>
                </div>
              )}
            </div>

            {trainer.trainingApproach && (
              <div className="text-xs">
                <p className="text-gray-400 mb-0.5">Training Approach</p>
                <p className="text-gray-800">{trainer.trainingApproach}</p>
              </div>
            )}
            {trainer.professionalExperience && (
              <div className="text-xs">
                <p className="text-gray-400 mb-0.5">Professional Experience</p>
                <p className="text-gray-800">{trainer.professionalExperience}</p>
              </div>
            )}

            {[
              { label: 'Specialties', items: trainer.specialties },
              { label: 'Languages', items: trainer.languages },
              { label: 'Client Types', items: trainer.clientTypes },
              { label: 'Training Goals', items: trainer.trainingGoals },
              { label: 'Training Methods', items: trainer.trainingMethods },
              { label: 'Service Areas', items: trainer.serviceAreas },
              { label: 'Other Locations', items: trainer.otherTrainingLocations },
            ].map(({ label, items }) =>
              items && items.length > 0 ? (
                <div key={label} className="text-xs">
                  <p className="text-gray-400 mb-1">{label}</p>
                  <div className="flex flex-wrap gap-1.5">
                    {items.map((item) => (
                      <span
                        key={`${label}_${item}`}
                        className="px-2 py-0.5 rounded-full bg-white border border-gray-200 text-gray-700 font-medium"
                      >
                        {item}
                      </span>
                    ))}
                  </div>
                </div>
              ) : null
            )}
          </div>

          {/* Private Documents */}
          <div className="space-y-2">
            <label className="text-xs font-semibold text-gray-500 uppercase tracking-wider block">
              Private ID & Certification Documents
            </label>
            {idProofPath || certPaths.length > 0 ? (
              <div className="space-y-2">
                {idProofPath && renderDocRow(idProofPath, 'ID Proof')}
                {certPaths.map((p, i) => renderDocRow(p, `Certification #${i + 1}`))}
              </div>
            ) : (
              <p className="text-xs text-gray-400 italic">No private documents uploaded yet in trainer_private.</p>
            )}
          </div>

          {/* Pending Document Update */}
          {pendingChanges && (
            <div className="p-3.5 bg-amber-50 border border-amber-200 rounded-2xl space-y-2">
              <div className="text-xs font-bold text-amber-800">
                Pending Document Update (trainer remains live while reviewing)
              </div>
              {typeof pendingChanges.idProofPath === 'string' &&
                renderDocRow(pendingChanges.idProofPath, 'New ID Proof')}
              {Array.isArray(pendingChanges.certificationPaths) &&
                (pendingChanges.certificationPaths as string[]).map((p, i) =>
                  renderDocRow(p, `New Certification #${i + 1}`)
                )}
              <div className="flex gap-2 pt-1">
                <button
                  type="button"
                  disabled={isSubmitting}
                  onClick={() => handleAction('approve_docs')}
                  className="px-3 py-1.5 text-xs font-bold rounded-lg bg-emerald-600 text-white hover:bg-emerald-700"
                >
                  Approve New Docs
                </button>
                <button
                  type="button"
                  disabled={isSubmitting}
                  onClick={() => handleAction('changes_docs')}
                  className="px-3 py-1.5 text-xs font-semibold rounded-lg bg-amber-200 text-amber-900 hover:bg-amber-300"
                >
                  Request Re-upload (uses notes below)
                </button>
              </div>
            </div>
          )}

          {/* Commission */}
          {!isApproved && !isSuspended && (
            <div className="p-4 bg-gray-50/80 rounded-2xl border border-gray-100 space-y-2">
              <div className="flex items-center justify-between">
                <label className="text-sm font-semibold text-gray-900 flex items-center gap-1.5">
                  <Percent className="w-4 h-4 text-gray-900" />
                  Trainer Payout Split
                </label>
                <span className="text-sm font-bold text-gray-900">{commissionRate}%</span>
              </div>
              <input
                type="range"
                min="10"
                max="95"
                step="5"
                value={commissionRate}
                onChange={(e) => setCommissionRate(Number(e.target.value))}
                className="w-full accent-[#111111] cursor-pointer"
              />
            </div>
          )}

          {/* Submission History */}
          {submissions.length > 0 && (
            <div className="space-y-1.5">
              <label className="text-xs font-semibold text-gray-500 uppercase tracking-wider flex items-center gap-1.5">
                <History className="w-3.5 h-3.5" /> Submission History
              </label>
              <div className="bg-gray-50 rounded-xl border border-gray-100 divide-y divide-gray-100 text-xs">
                {submissions.map((s) => (
                  <div key={String(s.id)} className="px-3 py-2 flex items-center justify-between">
                    <span className="font-semibold text-gray-800">
                      v{String(s.version ?? '')} · {String(s.type ?? '')}
                    </span>
                    <span className="text-gray-500">from {String(s.previousStatus ?? '')}</span>
                  </div>
                ))}
              </div>
            </div>
          )}

          {/* Reason / Notes input */}
          {actionMode !== 'none' && (
            <div className="p-4 bg-gray-50 border border-gray-200 rounded-2xl space-y-2">
              <label className="text-xs font-semibold text-gray-800 flex items-center gap-1.5">
                <AlertCircle className="w-4 h-4 text-amber-600" />
                {actionMode === 'reject'
                  ? 'Reason for Rejection (required)'
                  : actionMode === 'changes'
                  ? 'Changes Requested Notes (required)'
                  : actionMode === 'suspend'
                  ? 'Reason for Suspension (required)'
                  : 'Reason for Reactivation (required)'}
              </label>
              <textarea
                rows={2}
                value={notes}
                onChange={(e) => setNotes(e.target.value)}
                placeholder="Write a clear explanation shown to the trainer and logged in audit history."
                className="w-full px-3 py-2 text-xs text-gray-800 bg-white border border-gray-200 rounded-xl focus:outline-none focus:ring-2 focus:ring-gray-900/20"
              />
            </div>
          )}
        </div>

        {/* Footer Actions */}
        <div className="px-6 py-4 border-t border-gray-100 bg-gray-50/50 flex flex-wrap items-center justify-between gap-2">
          <button
            type="button"
            onClick={onClose}
            className="px-4 py-2 text-xs font-semibold text-gray-600 hover:bg-gray-100 rounded-xl"
          >
            Close
          </button>

          <div className="flex flex-wrap items-center gap-2">
            {actionMode !== 'none' ? (
              <>
                <button
                  type="button"
                  disabled={isSubmitting}
                  onClick={() => setActionMode('none')}
                  className="px-3.5 py-2 text-xs font-semibold text-gray-600 bg-gray-100 rounded-xl"
                >
                  Back
                </button>
                <button
                  type="button"
                  disabled={isSubmitting || !!successFeedback}
                  onClick={() => handleAction(actionMode)}
                  className={`px-4 py-2 text-xs font-bold rounded-xl text-white ${
                    actionMode === 'reactivate'
                      ? 'bg-emerald-600 hover:bg-emerald-700'
                      : actionMode === 'changes'
                      ? 'bg-amber-600 hover:bg-amber-700'
                      : 'bg-red-600 hover:bg-red-700'
                  }`}
                >
                  {isSubmitting ? 'Processing…' : 'Confirm'}
                </button>
              </>
            ) : isSuspended ? (
              <button
                type="button"
                disabled={isSubmitting}
                onClick={() => setActionMode('reactivate')}
                className="inline-flex items-center gap-1.5 px-4 py-2 text-xs font-bold rounded-xl bg-emerald-600 text-white hover:bg-emerald-700"
              >
                <RotateCcw className="w-3.5 h-3.5" /> Reactivate Trainer
              </button>
            ) : isApproved ? (
              <button
                type="button"
                disabled={isSubmitting}
                onClick={() => setActionMode('suspend')}
                className="inline-flex items-center gap-1.5 px-4 py-2 text-xs font-bold rounded-xl bg-red-50 text-red-700 border border-red-200 hover:bg-red-100"
              >
                <Ban className="w-3.5 h-3.5" /> Suspend Trainer
              </button>
            ) : (
              <>
                <button
                  type="button"
                  onClick={() => setActionMode('changes')}
                  className="px-3.5 py-2 text-xs font-semibold text-amber-800 bg-amber-50 border border-amber-200 rounded-xl hover:bg-amber-100"
                >
                  Request Changes
                </button>
                <button
                  type="button"
                  onClick={() => setActionMode('reject')}
                  className="inline-flex items-center gap-1 px-3.5 py-2 text-xs font-semibold text-red-600 bg-red-50 border border-red-200 rounded-xl hover:bg-red-100"
                >
                  <XCircle className="w-3.5 h-3.5" /> Reject
                </button>
                <button
                  type="button"
                  disabled={isSubmitting || !!successFeedback}
                  onClick={() => handleAction('approve')}
                  className="inline-flex items-center gap-1.5 px-5 py-2 text-xs font-bold text-[#111111] bg-[#B2FF59] hover:bg-[#a3f348] rounded-xl shadow-xs transition-colors"
                >
                  <CheckCircle2 className="w-4 h-4" />
                  <span>{isSubmitting ? 'Approving…' : 'Approve & Activate'}</span>
                </button>
              </>
            )}
          </div>
        </div>
      </div>
    </div>
  );
};
