import React, { useCallback, useEffect, useState } from 'react';
import {
  ClipboardCheck,
  Building2,
  Database,
  RefreshCw,
  LogOut,
  Bell,
  Check,
  X,
  Activity,
  CheckCircle2,
  AlertCircle,
} from 'lucide-react';
import type {
  ApplicationRecord,
  ApplicationStatus,
  AuthUser,
  CollegeOrgRecord,
  NotificationItem,
  SyncDiagnosticsResult,
  SyncLogEvent,
} from '../types';
import { apiRequest } from '../lib/api';
import { StatusReadout, VoltareWingedLogo, formatShortDate } from './VoltareBrand';
import { PWAInstallButton } from './PWAControls';

interface AdminOverviewResponse {
  stats: {
    activeJobs: number;
    totalApplications: number;
    verifiedColleges: number;
    pendingColleges: number;
  };
  applications: ApplicationRecord[];
  colleges: CollegeOrgRecord[];
  sync: {
    wixConnected: boolean;
    wixCollection: string;
    teableEnabled: boolean;
    logs: SyncLogEvent[];
  };
}

interface AdminConsoleProps {
  user: AuthUser;
  notifications: NotificationItem[];
  onOpenNotifications: () => void;
  onLogout: () => void;
}

const ALL_STATUSES: ApplicationStatus[] = [
  'Submitted',
  'Under Review',
  'Shortlisted',
  'Interview Scheduled',
  'Selected',
  'Rejected',
];

export function AdminConsole({
  user,
  notifications,
  onOpenNotifications,
  onLogout,
}: AdminConsoleProps) {
  const [tab, setTab] = useState<'applications' | 'colleges' | 'sync'>('applications');
  const [data, setData] = useState<AdminOverviewResponse | null>(null);
  const [loading, setLoading] = useState(true);
  const [reconciling, setReconciling] = useState(false);
  const [testingConn, setTestingConn] = useState(false);
  const [diagnostics, setDiagnostics] = useState<SyncDiagnosticsResult | null>(null);
  const [feedback, setFeedback] = useState<string | null>(null);

  const loadOverview = useCallback(async () => {
    setLoading(true);
    try {
      const res = await apiRequest<AdminOverviewResponse>('/admin/overview');
      setData(res);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    loadOverview();
  }, [loadOverview]);

  async function updateAppStatus(appId: string, status: ApplicationStatus) {
    setFeedback(null);
    await apiRequest(`/admin/applications/${encodeURIComponent(appId)}/status`, {
      method: 'PATCH',
      body: { status },
    });
    setFeedback(`Updated application ${appId} to "${status}" and notified candidate.`);
    await loadOverview();
  }

  async function updateCollegeVerification(collegeId: string, verificationStatus: 'verified' | 'rejected') {
    setFeedback(null);
    await apiRequest(`/admin/colleges/${encodeURIComponent(collegeId)}/verification`, {
      method: 'PATCH',
      body: { verificationStatus },
    });
    setFeedback(`College verification updated to "${verificationStatus}".`);
    await loadOverview();
  }

  async function triggerReconcile() {
    setReconciling(true);
    setFeedback(null);
    try {
      const res = await apiRequest<{
        summary: {
          jobs: number;
          applications: number;
          colleges: number;
          liveSynced?: number;
          liveFailed?: number;
        };
      }>('/admin/sync/reconcile', { method: 'POST' });
      const livePart =
        typeof res.summary.liveSynced === 'number' && (res.summary.liveSynced > 0 || (res.summary.liveFailed ?? 0) > 0)
          ? ` · Live Teable push: ${res.summary.liveSynced} synced, ${res.summary.liveFailed ?? 0} failed.`
          : '';
      setFeedback(
        `Reconciled ${res.summary.jobs} jobs, ${res.summary.applications} applications, and ${res.summary.colleges} colleges.${livePart}`
      );
      await loadOverview();
    } finally {
      setReconciling(false);
    }
  }

  async function testLiveConnections() {
    setTestingConn(true);
    setFeedback(null);
    try {
      const res = await apiRequest<SyncDiagnosticsResult>('/admin/sync/test-connections', {
        method: 'POST',
      });
      setDiagnostics(res);
    } catch (err) {
      setFeedback(err instanceof Error ? err.message : 'Unable to run live connection diagnostics.');
    } finally {
      setTestingConn(false);
    }
  }

  const unreadCount = notifications.filter((n) => !n.read).length;

  return (
    <div className="min-h-screen bg-[#F8F4F0] flex flex-col lg:flex-row">
      {/* Sidebar */}
      <aside className="hidden lg:flex lg:w-64 lg:shrink-0 flex-col bg-white border-r border-[#E9E1DE] sticky top-0 h-screen">
        <div
          className="px-6 py-5 flex items-center gap-3 text-white"
          style={{ background: 'linear-gradient(180deg, #7A1A2D 0%, #74182A 100%)' }}
        >
          <VoltareWingedLogo className="w-7 h-5" lightOnMaroon />
          <span className="font-serif-brand text-2xl font-bold tracking-[0.12em]">VOLTARE</span>
        </div>

        <nav className="flex-1 p-4 space-y-1">
          {[
            { id: 'applications' as const, label: 'Applications Queue', icon: ClipboardCheck },
            { id: 'colleges' as const, label: 'College Approvals', icon: Building2 },
            { id: 'sync' as const, label: 'CMS & Teable Backup', icon: Database },
          ].map((item) => {
            const Icon = item.icon;
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => setTab(item.id)}
                className={`w-full min-h-[44px] flex items-center gap-3 px-4 rounded-xl text-sm font-semibold transition-colors cursor-pointer whitespace-nowrap ${
                  tab === item.id
                    ? 'bg-[#F3E7E9] text-[#74182A]'
                    : 'text-[#6D6063] hover:bg-[#F8F4F0] hover:text-[#1E181A]'
                }`}
              >
                <Icon className="w-4 h-4 shrink-0" />
                <span>{item.label}</span>
              </button>
            );
          })}
        </nav>

        <div className="p-4 border-t border-[#E9E1DE] space-y-2">
          <div className="px-3 py-2">
            <p className="text-sm font-bold text-[#1E181A]">{user.fullName}</p>
            <p className="text-xs text-[#6D6063]">Voltare Administrator</p>
          </div>
          <PWAInstallButton variant="sidebar" />
          <button
            type="button"
            onClick={onLogout}
            className="w-full min-h-[40px] flex items-center gap-2.5 px-3 rounded-lg text-xs font-semibold text-[#A61C2E] hover:bg-[#FBE9EB] cursor-pointer"
          >
            <LogOut className="w-4 h-4" />
            <span>Sign Out</span>
          </button>
        </div>
      </aside>

      {/* Main Column */}
      <div className="flex-1 flex flex-col min-w-0">
        <header className="sticky top-0 z-30 h-14 px-4 sm:px-6 lg:px-8 flex items-center justify-between gap-4 text-white lg:text-[#1E181A] lg:bg-white lg:border-b lg:border-[#E9E1DE]">
          <div
            className="lg:hidden absolute inset-0 -z-10"
            style={{ background: 'linear-gradient(180deg, #7A1A2D 0%, #74182A 100%)' }}
          />
          <div className="flex items-center gap-2.5">
            <VoltareWingedLogo className="w-6 h-5 lg:hidden" lightOnMaroon />
            <span className="font-serif-brand lg:font-sans text-xl lg:text-base font-bold">
              Voltare Admin Console
            </span>
          </div>

          <div className="flex items-center gap-2">
            <div className="lg:hidden">
              <PWAInstallButton variant="light" />
            </div>
            <button
              type="button"
              onClick={onOpenNotifications}
              aria-label="Open notifications"
              className="relative min-w-[44px] min-h-[44px] flex items-center justify-center rounded-xl hover:bg-white/10 lg:hover:bg-[#F8F4F0] cursor-pointer"
            >
              <Bell className="w-5 h-5" />
              {unreadCount > 0 && (
                <span className="absolute top-2 right-2 min-w-[16px] h-4 px-1 rounded-full bg-[#A61C2E] lg:bg-[#74182A] text-[10px] font-bold text-white flex items-center justify-center tabular-nums">
                  {unreadCount}
                </span>
              )}
            </button>
            <button
              type="button"
              onClick={onLogout}
              className="lg:hidden min-h-[36px] px-3 rounded-lg bg-white/15 text-xs font-semibold"
            >
              Logout
            </button>
          </div>
        </header>

        <main className="flex-1 px-4 sm:px-6 lg:px-8 py-6 max-w-6xl w-full mx-auto space-y-6">
          {/* Mobile Tab Switcher */}
          <div className="lg:hidden grid grid-cols-3 gap-1 p-1 bg-white rounded-xl border border-[#E9E1DE]">
            {[
              { id: 'applications' as const, label: 'Applications' },
              { id: 'colleges' as const, label: 'Colleges' },
              { id: 'sync' as const, label: 'Sync' },
            ].map((item) => (
              <button
                key={item.id}
                type="button"
                onClick={() => setTab(item.id)}
                className={`h-9 rounded-lg text-xs font-bold ${
                  tab === item.id ? 'bg-[#74182A] text-white' : 'text-[#6D6063]'
                }`}
              >
                {item.label}
              </button>
            ))}
          </div>

          {feedback && (
            <div className="px-4 py-3 rounded-xl bg-[#E6F4EC] border border-[#1E6B40]/20 text-xs font-semibold text-[#1E6B40]">
              {feedback}
            </div>
          )}

          {loading || !data ? (
            <div className="h-48 rounded-2xl bg-white border border-[#E9E1DE] animate-pulse" />
          ) : (
            <>
              {/* KPI Strip */}
              <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
                {[
                  { label: 'Active CMS Jobs', value: data.stats.activeJobs },
                  { label: 'Total Applications', value: data.stats.totalApplications },
                  { label: 'Verified Colleges', value: data.stats.verifiedColleges },
                  { label: 'Pending Approvals', value: data.stats.pendingColleges },
                ].map((s) => (
                  <div key={s.label} className="bg-white rounded-2xl border border-[#E9E1DE] p-5">
                    <p className="text-xs text-[#6D6063]">{s.label}</p>
                    <p className="text-2xl font-extrabold text-[#1E181A] mt-1 tabular-nums">{s.value}</p>
                  </div>
                ))}
              </div>

              {tab === 'applications' && (
                <div className="bg-white rounded-2xl border border-[#E9E1DE] overflow-x-auto">
                  <div className="px-6 py-4 border-b border-[#E9E1DE]">
                    <h2 className="text-base font-extrabold text-[#1E181A]">Candidate Applications</h2>
                    <p className="text-xs text-[#6D6063]">
                      Updating a status immediately notifies the candidate and syncs to the backup ledger.
                    </p>
                  </div>
                  <table className="w-full text-left border-collapse">
                    <thead>
                      <tr className="border-b border-[#E9E1DE] text-[11px] font-semibold text-[#6D6063]">
                        <th className="py-3 px-6">Candidate</th>
                        <th className="py-3 px-4">Role &amp; Job ID</th>
                        <th className="py-3 px-4">Submitted</th>
                        <th className="py-3 px-6 text-right">Workflow Stage</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-[#F0E8E5] text-sm">
                      {data.applications.map((app) => (
                        <tr key={app.applicationId}>
                          <td className="py-3.5 px-6">
                            <p className="font-bold text-[#1E181A]">{app.candidateName}</p>
                            <p className="text-xs text-[#6D6063]">{app.candidateEmail}</p>
                          </td>
                          <td className="py-3.5 px-4">
                            <p className="font-semibold text-[#1E181A]">{app.jobTitleSnapshot}</p>
                            <p className="text-xs text-[#6D6063] tabular-nums">
                              {app.jobId} · {app.companyNameSnapshot}
                            </p>
                          </td>
                          <td className="py-3.5 px-4 text-xs text-[#6D6063] tabular-nums">
                            {formatShortDate(app.submittedAt)}
                          </td>
                          <td className="py-3.5 px-6 text-right">
                            <select
                              aria-label={`Update status for ${app.candidateName}`}
                              value={app.applicationStatus}
                              onChange={(e) =>
                                updateAppStatus(app.applicationId, e.target.value as ApplicationStatus)
                              }
                              className="h-9 px-3 text-xs font-semibold bg-[#FBF9F7] border border-[#E9E1DE] rounded-lg focus:outline-none focus:border-[#74182A]"
                            >
                              {ALL_STATUSES.map((st) => (
                                <option key={st} value={st}>
                                  {st}
                                </option>
                              ))}
                            </select>
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}

              {tab === 'colleges' && (
                <div className="bg-white rounded-2xl border border-[#E9E1DE] divide-y divide-[#F0E8E5]">
                  <div className="px-6 py-4">
                    <h2 className="text-base font-extrabold text-[#1E181A]">Institution Verification Queue</h2>
                    <p className="text-xs text-[#6D6063]">
                      Approve verified placement cells to unlock institution-isolated student rosters.
                    </p>
                  </div>
                  {data.colleges.map((col) => (
                    <div
                      key={col.collegeId}
                      className="p-6 flex flex-col sm:flex-row sm:items-center justify-between gap-4"
                    >
                      <div className="space-y-1">
                        <div className="flex items-center gap-3">
                          <h3 className="text-base font-bold text-[#1E181A]">{col.institutionName}</h3>
                          <StatusReadout status={col.verificationStatus} />
                        </div>
                        <p className="text-xs text-[#6D6063]">
                          {col.representativeName} ({col.representativeDesignation}) · {col.officialEmail}
                        </p>
                        <p className="text-xs text-[#988A8D]">{col.institutionAddress}</p>
                      </div>

                      <div className="flex items-center gap-2 shrink-0">
                        {col.verificationStatus !== 'verified' && (
                          <button
                            type="button"
                            onClick={() => updateCollegeVerification(col.collegeId, 'verified')}
                            className="h-9 px-4 rounded-full bg-[#1E6B40] text-white text-xs font-bold inline-flex items-center gap-1.5 cursor-pointer"
                          >
                            <Check className="w-3.5 h-3.5" />
                            Approve
                          </button>
                        )}
                        {col.verificationStatus !== 'rejected' && (
                          <button
                            type="button"
                            onClick={() => updateCollegeVerification(col.collegeId, 'rejected')}
                            className="h-9 px-4 rounded-full border border-[#A61C2E]/30 text-[#A61C2E] text-xs font-bold inline-flex items-center gap-1.5 cursor-pointer"
                          >
                            <X className="w-3.5 h-3.5" />
                            Reject
                          </button>
                        )}
                      </div>
                    </div>
                  ))}
                </div>
              )}

              {tab === 'sync' && (
                <div className="space-y-5">
                  <div className="bg-white rounded-2xl border border-[#E9E1DE] p-6 flex flex-col lg:flex-row lg:items-center justify-between gap-4">
                    <div className="space-y-1">
                      <h2 className="text-base font-extrabold text-[#1E181A]">
                        Wix CMS ({data.sync.wixCollection}) &amp; Teable One-Way Backup
                      </h2>
                      <p className="text-xs text-[#6D6063]">
                        Wix CMS Mode:{' '}
                        <span className="font-semibold text-[#1E181A]">
                          {data.sync.wixConnected
                            ? 'Live Wix Data API v2 (Read-Only)'
                            : 'Demo Catalog Active (ready to switch to live Wix anytime via Secrets)'}
                        </span>
                      </p>
                      <p className="text-xs text-[#6D6063]">
                        Teable Backup:{' '}
                        <span className="font-semibold text-[#1E181A]">
                          {data.sync.teableEnabled
                            ? 'Connected & Active'
                            : 'Demo Backup Journal Active (ready to switch to live Teable anytime via Secrets)'}
                        </span>
                      </p>
                    </div>
                    <div className="flex flex-wrap items-center gap-2.5 shrink-0">
                      <button
                        type="button"
                        disabled={testingConn}
                        onClick={testLiveConnections}
                        className="h-11 px-5 rounded-full border border-[#74182A] text-[#74182A] hover:bg-[#F3E7E9] disabled:opacity-60 text-xs font-bold inline-flex items-center gap-2 cursor-pointer whitespace-nowrap"
                      >
                        <Activity className={`w-3.5 h-3.5 ${testingConn ? 'animate-pulse' : ''}`} />
                        <span>{testingConn ? 'Testing...' : 'Test Live Connections'}</span>
                      </button>
                      <button
                        type="button"
                        disabled={reconciling}
                        onClick={triggerReconcile}
                        className="h-11 px-6 rounded-full bg-[#74182A] hover:bg-[#5A1120] disabled:opacity-60 text-white text-xs font-bold inline-flex items-center gap-2 cursor-pointer whitespace-nowrap"
                      >
                        <RefreshCw className={`w-3.5 h-3.5 ${reconciling ? 'animate-spin' : ''}`} />
                        <span>{reconciling ? 'Reconciling...' : 'Trigger Reconciliation'}</span>
                      </button>
                    </div>
                  </div>

                  {diagnostics && (
                    <div className="space-y-4">
                      <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                        <div className="bg-white rounded-2xl border border-[#E9E1DE] p-5 space-y-2">
                          <div className="flex items-center justify-between gap-2">
                            <h3 className="text-sm font-extrabold text-[#1E181A]">
                              Wix CMS ({data.sync.wixCollection})
                            </h3>
                            <span
                              className={`inline-flex items-center gap-1 text-xs font-bold ${
                                diagnostics.wix.ok ? 'text-[#1E6B40]' : 'text-[#A61C2E]'
                              }`}
                            >
                              {diagnostics.wix.ok ? (
                                <CheckCircle2 className="w-3.5 h-3.5" />
                              ) : (
                                <AlertCircle className="w-3.5 h-3.5" />
                              )}
                              <span>
                                {diagnostics.wix.mode === 'live'
                                  ? diagnostics.wix.ok
                                    ? 'Live Connected'
                                    : 'Connection Failed'
                                  : 'Fallback Catalog'}
                              </span>
                            </span>
                          </div>
                          <p className="text-xs text-[#6D6063] leading-relaxed">
                            {diagnostics.wix.message}
                          </p>
                          <p className="text-[11px] text-[#988A8D] tabular-nums">
                            Records: {diagnostics.wix.recordCount} · Latency: {diagnostics.wix.latencyMs} ms
                          </p>
                        </div>

                        <div className="bg-white rounded-2xl border border-[#E9E1DE] p-5 space-y-2">
                          <div className="flex items-center justify-between gap-2">
                            <h3 className="text-sm font-extrabold text-[#1E181A]">
                              Teable One-Way Backup
                            </h3>
                            <span
                              className={`inline-flex items-center gap-1 text-xs font-bold ${
                                diagnostics.teable.ok ? 'text-[#1E6B40]' : 'text-[#A61C2E]'
                              }`}
                            >
                              {diagnostics.teable.ok ? (
                                <CheckCircle2 className="w-3.5 h-3.5" />
                              ) : (
                                <AlertCircle className="w-3.5 h-3.5" />
                              )}
                              <span>
                                {diagnostics.teable.mode === 'live'
                                  ? diagnostics.teable.ok
                                    ? 'Live Connected'
                                    : 'Connection Failed'
                                  : 'Backup Journal'}
                              </span>
                            </span>
                          </div>
                          <p className="text-xs text-[#6D6063] leading-relaxed">
                            {diagnostics.teable.message}
                          </p>
                          <p className="text-[11px] text-[#988A8D] tabular-nums">
                            Latency: {diagnostics.teable.latencyMs} ms · Checked {formatShortDate(diagnostics.checkedAt)}
                          </p>
                        </div>
                      </div>

                      <div className="bg-white rounded-2xl border border-[#E9E1DE] p-5">
                        <h3 className="text-xs font-extrabold text-[#1E181A] mb-3">
                          Server Environment Secrets Checklist (values never exposed)
                        </h3>
                        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-x-6 gap-y-2 text-xs">
                          {(
                            Object.entries(diagnostics.secretsStatus) as Array<[string, boolean]>
                          ).map(([key, configured]) => (
                            <div
                              key={key}
                              className="flex items-center justify-between py-1 border-b border-[#F0E8E5] last:border-b-0"
                            >
                              <span className="font-mono text-[11px] text-[#6D6063]">{key}</span>
                              <span
                                className={`font-bold ${
                                  configured ? 'text-[#1E6B40]' : 'text-[#988A8D]'
                                }`}
                              >
                                {configured ? 'Configured' : 'Not Set'}
                              </span>
                            </div>
                          ))}
                        </div>
                      </div>
                    </div>
                  )}

                  <div className="bg-white rounded-2xl border border-[#E9E1DE] overflow-x-auto">
                    <table className="w-full text-left border-collapse">
                      <thead>
                        <tr className="border-b border-[#E9E1DE] text-[11px] font-semibold text-[#6D6063]">
                          <th className="py-3 px-6">Collection</th>
                          <th className="py-3 px-4">Operation</th>
                          <th className="py-3 px-4">Details</th>
                          <th className="py-3 px-4">Timestamp</th>
                          <th className="py-3 px-6 text-right">Status</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-[#F0E8E5] text-xs">
                        {data.sync.logs.map((log) => (
                          <tr key={log.id}>
                            <td className="py-3 px-6 font-bold text-[#1E181A]">{log.collectionName}</td>
                            <td className="py-3 px-4 font-mono text-[#6D6063]">{log.operation}</td>
                            <td className="py-3 px-4 text-[#6D6063]">{log.detail}</td>
                            <td className="py-3 px-4 text-[#6D6063] tabular-nums">
                              {formatShortDate(log.attemptedAt)}
                            </td>
                            <td className="py-3 px-6 text-right">
                              <StatusReadout status={log.status} />
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>
              )}
            </>
          )}
        </main>
      </div>
    </div>
  );
}
