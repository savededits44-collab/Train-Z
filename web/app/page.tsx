'use client';

import React, { Suspense } from 'react';
import { AppProvider } from '@/context/AppContext';
import { SuperAdminDashboard } from '@/components/SuperAdminDashboard';

export default function Home() {
  return (
    <AppProvider>
      <Suspense fallback={<div className="min-h-screen bg-gray-50" />}>
        <SuperAdminDashboard />
      </Suspense>
    </AppProvider>
  );
}
