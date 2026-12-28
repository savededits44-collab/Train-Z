'use client';

import React, { useState } from 'react';
import { useApp } from '@/context/AppContext';
import { Shield, Lock, Mail, User, Eye, EyeOff, ArrowRight, AlertCircle, Sparkles } from 'lucide-react';

interface LoginPageProps {
  onLoginSuccess: () => void;
  externalError?: string | null;
}

export const LoginPage: React.FC<LoginPageProps> = ({ onLoginSuccess, externalError }) => {
  const { login, registerAdmin, isFirebaseActive } = useApp();

  const [mode, setMode] = useState<'login' | 'register'>('login');
  const [name, setName] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [errorMsg, setErrorMsg] = useState('');
  const [isLoading, setIsLoading] = useState(false);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setIsLoading(true);
    setErrorMsg('');

    try {
      if (mode === 'register') {
        const result = await registerAdmin(name, email, password);
        setIsLoading(false);
        if (result.success) {
          onLoginSuccess();
        } else {
          setErrorMsg(result.message || 'Registration failed. Check Firebase settings.');
        }
      } else {
        const result = await login(email, password);
        setIsLoading(false);
        if (result.success) {
          onLoginSuccess();
        } else {
          setErrorMsg(result.message || 'Invalid credentials.');
        }
      }
    } catch (err: unknown) {
      setIsLoading(false);
      setErrorMsg(err instanceof Error ? err.message : 'Authentication failed');
    }
  };

  return (
    <div className="min-h-screen bg-gray-50 flex">
      {/* Left decorative panel */}
      <div className="hidden lg:flex lg:w-1/2 bg-gradient-to-br from-gray-950 via-slate-900 to-gray-900 flex-col justify-between p-12 relative overflow-hidden">
        <div className="absolute top-20 left-20 w-72 h-72 bg-[#4cd2fc]/10 rounded-full blur-3xl" />
        <div className="absolute bottom-20 right-10 w-96 h-96 bg-[#4cd2fc]/5 rounded-full blur-3xl" />

        <div className="relative z-10">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-xl bg-[#4cd2fc] flex items-center justify-center font-black text-gray-950 text-xl shadow-md shadow-[#4cd2fc]/20">Z</div>
            <span className="text-white font-bold text-xl tracking-tight">Train Z</span>
          </div>
        </div>

        <div className="relative z-10 space-y-6">
          <div>
            <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-white/10 text-[#4cd2fc] text-xs font-semibold mb-4 border border-white/10">
              <Sparkles className="w-3.5 h-3.5" />
              Live Cloud Infrastructure
            </div>
            <h1 className="text-4xl font-black text-white leading-tight">
              Enterprise Fitness<br />
              <span className="text-[#4cd2fc]">Super Admin Platform</span>
            </h1>
            <p className="text-gray-400 mt-4 text-sm leading-relaxed max-w-sm">
              Live Cloud Firestore database connected to Train Z mobile app. Manage coaches, member approvals, schedules, and payouts seamlessly in real time.
            </p>
          </div>

          <div className="bg-white/5 border border-white/10 rounded-2xl p-5 max-w-sm">
            <p className="text-xs font-semibold text-gray-400 uppercase tracking-wider">Cloud Sync</p>
            <div className="flex items-center gap-2 mt-2">
              <span className={`w-2.5 h-2.5 rounded-full ${isFirebaseActive ? 'bg-emerald-400 animate-pulse' : 'bg-amber-400'}`} />
              <span className="text-white text-sm font-bold">
                {isFirebaseActive ? 'Firebase Project Connected' : 'Local Standby Mode'}
              </span>
            </div>
            <p className="text-xs text-gray-400 mt-1">Real-time bi-directional database sync with mobile app.</p>
          </div>
        </div>

        <p className="text-xs text-gray-600 relative z-10">© 2026 Train Z Fitness Enterprise Platform</p>
      </div>

      {/* Right form panel */}
      <div className="flex-1 flex items-center justify-center p-8">
        <div className="w-full max-w-sm">
          {/* Mobile logo */}
          <div className="lg:hidden flex items-center gap-2 mb-8">
            <div className="w-9 h-9 rounded-xl bg-[#4cd2fc] flex items-center justify-center font-black text-gray-950 text-lg">Z</div>
            <span className="font-bold text-xl">Train Z</span>
          </div>

          <div className="mb-6">
            <h2 className="text-2xl font-black text-gray-900">
              {mode === 'login' ? 'Super Admin Portal' : 'Create Super Admin'}
            </h2>
            <p className="text-sm text-gray-500 mt-1">
              {mode === 'login' 
                ? 'Sign in with your master credentials' 
                : 'Register your real Super Admin master account'}
            </p>
          </div>

          {/* Mode Tabs */}
          <div className="grid grid-cols-2 gap-1 p-1 bg-gray-100 rounded-xl mb-6">
            <button
              type="button"
              onClick={() => { setMode('login'); setErrorMsg(''); }}
              className={`py-2 text-xs font-bold rounded-lg transition-all ${
                mode === 'login' ? 'bg-white text-gray-900 shadow-sm' : 'text-gray-500 hover:text-gray-900'
              }`}
            >
              Sign In
            </button>
            <button
              type="button"
              onClick={() => { setMode('register'); setErrorMsg(''); }}
              className={`py-2 text-xs font-bold rounded-lg transition-all ${
                mode === 'register' ? 'bg-white text-gray-900 shadow-sm' : 'text-gray-500 hover:text-gray-900'
              }`}
            >
              Create Account
            </button>
          </div>

          {(errorMsg || externalError) && (
            <div className="mb-5 p-3 rounded-xl bg-red-50 border border-red-100 text-red-600 text-xs flex items-start gap-2 break-words">
              <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" />
              <span>{errorMsg || externalError}</span>
            </div>
          )}

          <form onSubmit={handleSubmit} className="space-y-4">
            {mode === 'register' && (
              <div>
                <label className="block text-xs font-semibold text-gray-700 mb-1.5">Full Name</label>
                <div className="relative">
                  <User className="w-4 h-4 absolute left-3 top-3 text-gray-400" />
                  <input
                    type="text"
                    required
                    value={name}
                    onChange={(e) => setName(e.target.value)}
                    placeholder="e.g. Master Admin"
                    className="w-full border border-gray-200 rounded-xl pl-9 pr-4 py-2.5 text-sm text-gray-900 bg-white placeholder-gray-400 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all"
                  />
                </div>
              </div>
            )}

            <div>
              <label className="block text-xs font-semibold text-gray-700 mb-1.5">
                {mode === 'register' ? 'Email Address' : 'Admin ID or Email'}
              </label>
              <div className="relative">
                <Mail className="w-4 h-4 absolute left-3 top-3 text-gray-400" />
                <input
                  type={mode === 'register' ? 'email' : 'text'}
                  required
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  placeholder={mode === 'register' ? 'admin@trainz.com' : 'admin@trainz.com or admin'}
                  className="w-full border border-gray-200 rounded-xl pl-9 pr-4 py-2.5 text-sm text-gray-900 bg-white placeholder-gray-400 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all"
                />
              </div>
            </div>

            <div>
              <div className="flex items-center justify-between mb-1.5">
                <label className="block text-xs font-semibold text-gray-700">Password</label>
                <button type="button" onClick={() => setShowPassword(!showPassword)} className="text-xs text-gray-400 hover:text-gray-600 flex items-center gap-1">
                  {showPassword ? <EyeOff className="w-3.5 h-3.5" /> : <Eye className="w-3.5 h-3.5" />}
                  {showPassword ? 'Hide' : 'Show'}
                </button>
              </div>
              <div className="relative">
                <Lock className="w-4 h-4 absolute left-3 top-3 text-gray-400" />
                <input
                  type={showPassword ? 'text' : 'password'}
                  required
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  placeholder="••••••••"
                  className="w-full border border-gray-200 rounded-xl pl-9 pr-4 py-2.5 text-sm text-gray-900 bg-white placeholder-gray-400 focus:outline-none focus:border-[#4cd2fc] focus:ring-2 focus:ring-[#4cd2fc]/20 transition-all font-mono"
                />
              </div>
            </div>

            <button
              type="submit"
              disabled={isLoading}
              className="w-full py-2.5 px-4 rounded-xl font-bold text-sm bg-gray-900 hover:bg-gray-800 text-white transition-all flex items-center justify-center gap-2 disabled:opacity-60 mt-2 shadow-sm"
            >
              {isLoading ? (
                <span>Processing...</span>
              ) : mode === 'register' ? (
                <>
                  <Shield className="w-4 h-4" />
                  Create Super Admin Account
                  <ArrowRight className="w-4 h-4" />
                </>
              ) : (
                <>
                  <Shield className="w-4 h-4" />
                  Sign in to Super Admin Portal
                  <ArrowRight className="w-4 h-4" />
                </>
              )}
            </button>
          </form>
        </div>
      </div>
    </div>
  );
};
