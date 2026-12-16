import React, { useCallback, useEffect, useState } from 'react';
import {
  Home,
  Briefcase,
  ClipboardList,
  User as UserIcon,
  Search,
  Bell,
  ChevronRight,
  ArrowLeft,
  Upload,
  FileText,
  Download,
  Trash2,
  ExternalLink,
  CheckCircle2,
  RefreshCw,
  LogOut,
  SlidersHorizontal,
  X,
  WifiOff,
} from 'lucide-react';
import type { ApplicationRecord, AuthUser, JobRecord, NotificationItem } from '../types';
import { apiRequest, ApiError, downloadProtectedResume } from '../lib/api';
import { StatusReadout, VoltareWingedLogo, formatShortDate } from './VoltareBrand';
import { PWAInstallButton } from './PWAControls';
import { useOnlineStatus } from '../hooks/useOnlineStatus';

type CandidateTab = 'home' | 'jobs' | 'applications' | 'profile';

interface CandidateWorkspaceProps {
  user: AuthUser;
  notifications: NotificationItem[];
  onOpenNotifications: () => void;
  onUserUpdated: (user: AuthUser) => void;
  onRefreshNotifications: () => void;
  onLogout: () => void;
  externalNavTarget?: string | null;
  onClearExternalNav?: () => void;
}

export function CandidateWorkspace({
  user,
  notifications,
  onOpenNotifications,
  onUserUpdated,
  onRefreshNotifications,
  onLogout,
  externalNavTarget,
  onClearExternalNav,
}: CandidateWorkspaceProps) {
  const isOnline = useOnlineStatus();
  const [wasOffline, setWasOffline] = useState(false);
  const [activeTab, setActiveTab] = useState<CandidateTab>('home');
  const [jobs, setJobs] = useState<JobRecord[]>([]);
  const [jobsTotal, setJobsTotal] = useState(0);
  const [jobsLoading, setJobsLoading] = useState(true);
  const [jobsError, setJobsError] = useState<string | null>(null);

  // Filters
  const [query, setQuery] = useState('');
  const [domain, setDomain] = useState('');
  const [location, setLocation] = useState('');
  const [jobType, setJobType] = useState('');
  const [filterOptions, setFilterOptions] = useState<{
    domains: string[];
    locations: string[];
    jobTypes: string[];
  }>({ domains: [], locations: [], jobTypes: [] });

  // Selected job & apply workflow
  const [selectedJob, setSelectedJob] = useState<JobRecord | null>(null);
  const [showApplyModal, setShowApplyModal] = useState(false);
  const [applySuccessJob, setApplySuccessJob] = useState<JobRecord | null>(null);
  const [applySubmitting, setApplySubmitting] = useState(false);
  const [applyError, setApplyError] = useState<string | null>(null);

  // Applications
  const [applications, setApplications] = useState<ApplicationRecord[]>([]);
  const [appsLoading, setAppsLoading] = useState(true);
  const [appStatusFilter, setAppStatusFilter] = useState<string>('All');
  const [selectedApp, setSelectedApp] = useState<ApplicationRecord | null>(null);

  // Profile edit & resume upload
  const [editName, setEditName] = useState(user.fullName);
  const [editPhone, setEditPhone] = useState(user.phone || '');
  const [editCollege, setEditCollege] = useState(user.collegeName || '');
  const [editDept, setEditDept] = useState(user.department || '');
  const [editGradYear, setEditGradYear] = useState(String(user.graduationYear || 2026));
  const [editLinkedin, setEditLinkedin] = useState(user.linkedinUrl || '');
  const [profileSaving, setProfileSaving] = useState(false);
  const [profileMsg, setProfileMsg] = useState<string | null>(null);
  const [uploadingResume, setUploadingResume] = useState(false);
  const [resumeMsg, setResumeMsg] = useState<string | null>(null);
  const [notifPrefs, setNotifPrefs] = useState({
    newJobs: true,
    statusUpdates: true,
    campusDrives: true,
  });

  useEffect(() => {
    if (externalNavTarget === 'applications') {
      setActiveTab('applications');
      setSelectedJob(null);
      onClearExternalNav?.();
    } else if (externalNavTarget === 'jobs') {
      setActiveTab('jobs');
      setSelectedJob(null);
      onClearExternalNav?.();
    }
  }, [externalNavTarget, onClearExternalNav]);

  const loadJobs = useCallback(
    async (opts?: { refresh?: boolean }) => {
      setJobsLoading(true);
      setJobsError(null);
      try {
        const params = new URLSearchParams();
        if (query.trim()) params.set('q', query.trim());
        if (domain) params.set('domain', domain);
        if (location) params.set('location', location);
        if (jobType) params.set('jobType', jobType);
        if (opts?.refresh) params.set('refresh', 'true');
        const qs = params.toString();
        const res = await apiRequest<{ items: JobRecord[]; total: number }>(
          `/jobs${qs ? `?${qs}` : ''}`
        );
        setJobs(res.items);
        setJobsTotal(res.total);
      } catch (err) {
        setJobsError(err instanceof Error ? err.message : 'Unable to fetch jobs.');
      } finally {
        setJobsLoading(false);
      }
    },
    [query, domain, location, jobType]
  );

  const loadApplications = useCallback(async () => {
    setAppsLoading(true);
    try {
      const res = await apiRequest<{ items: ApplicationRecord[] }>('/applications/me');
      setApplications(res.items);
    } finally {
      setAppsLoading(false);
    }
  }, []);

  useEffect(() => {
    apiRequest<{ domains: string[]; locations: string[]; jobTypes: string[] }>('/jobs/filters')
      .then(setFilterOptions)
      .catch(() => {});
    loadApplications();
  }, [loadApplications]);

  useEffect(() => {
    const id = window.setTimeout(() => {
      loadJobs();
    }, 180);
    return () => window.clearTimeout(id);
  }, [loadJobs]);

  useEffect(() => {
    if (!isOnline) {
      setWasOffline(true);
    } else if (wasOffline) {
      setWasOffline(false);
      loadJobs({ refresh: true });
      loadApplications();
    }
  }, [isOnline, wasOffline, loadJobs, loadApplications]);

  async function handleResumeFileUpload(file: File | undefined) {
    if (!file) return;
    setResumeMsg(null);
    if (!isOnline) {
      setResumeMsg('An internet connection is required to upload your resume.');
      return;
    }
    const ext = file.name.split('.').pop()?.toLowerCase();
    if (ext !== 'pdf' && ext !== 'docx') {
      setResumeMsg('Only PDF or DOCX files are supported.');
      return;
    }
    if (file.size > 5 * 1024 * 1024) {
      setResumeMsg('Resume file must be under 5 MB.');
      return;
    }

    setUploadingResume(true);
    try {
      const base64 = await new Promise<string>((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => {
          const result = String(reader.result || '');
          const commaIdx = result.indexOf(',');
          resolve(commaIdx >= 0 ? result.slice(commaIdx + 1) : result);
        };
        reader.onerror = () => reject(new Error('Could not read file.'));
        reader.readAsDataURL(file);
      });

      const res = await apiRequest<{ user: AuthUser }>('/resumes/upload', {
        method: 'POST',
        body: {
          fileName: file.name,
          mimeType: file.type,
          contentBase64: base64,
        },
      });
      onUserUpdated(res.user);
      setResumeMsg(`Uploaded ${file.name} successfully.`);
    } catch (err) {
      setResumeMsg(err instanceof ApiError ? err.message : 'Resume upload failed.');
    } finally {
      setUploadingResume(false);
    }
  }

  async function handleDeleteResume() {
    if (!user.resumeId) return;
    setResumeMsg(null);
    if (!isOnline) {
      setResumeMsg('An internet connection is required to remove your resume.');
      return;
    }
    try {
      const res = await apiRequest<{ user: AuthUser }>(`/resumes/${encodeURIComponent(user.resumeId)}`, {
        method: 'DELETE',
      });
      onUserUpdated(res.user);
      setResumeMsg('Resume removed from profile.');
    } catch (err) {
      setResumeMsg(err instanceof Error ? err.message : 'Could not delete resume.');
    }
  }

  async function handleSubmitApplication() {
    if (!selectedJob) return;
    setApplyError(null);
    if (!isOnline) {
      setApplyError('An internet connection is required to submit applications.');
      return;
    }
    if (!user.resumeName) {
      setApplyError('Please upload a PDF or DOCX resume before submitting.');
      return;
    }
    setApplySubmitting(true);
    try {
      await apiRequest<{ application: ApplicationRecord }>('/applications', {
        method: 'POST',
        body: {
          wixJobRecordId: selectedJob.wixRecordId,
          resumeId: user.resumeId,
          resumeName: user.resumeName,
          submissionSource: 'native',
        },
      });
      setShowApplyModal(false);
      setApplySuccessJob(selectedJob);
      await loadApplications();
      onRefreshNotifications();
    } catch (err) {
      setApplyError(err instanceof ApiError ? err.message : 'Submission failed.');
    } finally {
      setApplySubmitting(false);
    }
  }

  async function handleSaveProfile(e: React.FormEvent) {
    e.preventDefault();
    if (!isOnline) {
      setProfileMsg('An internet connection is required to save profile changes.');
      return;
    }
    setProfileSaving(true);
    setProfileMsg(null);
    try {
      const res = await apiRequest<{ user: AuthUser }>('/profile', {
        method: 'PATCH',
        body: {
          fullName: editName,
          phone: editPhone,
          collegeName: editCollege,
          department: editDept,
          graduationYear: Number(editGradYear) || 2026,
          linkedinUrl: editLinkedin,
        },
      });
      onUserUpdated(res.user);
      setProfileMsg('Profile saved.');
    } catch (err) {
      setProfileMsg(err instanceof ApiError ? err.message : 'Could not save profile.');
    } finally {
      setProfileSaving(false);
    }
  }

  const unreadCount = notifications.filter((n) => !n.read).length;
  const appliedJobIds = new Set(applications.map((a) => a.wixJobRecordId));
  const firstName = user.fullName.split(' ')[0] || 'Candidate';
  const shortlistedCount = applications.filter((a) =>
    ['Shortlisted', 'Interview Scheduled', 'Selected'].includes(a.applicationStatus)
  ).length;

  const navItems: Array<{ id: CandidateTab; label: string; icon: typeof Home }> = [
    { id: 'home', label: 'Home', icon: Home },
    { id: 'jobs', label: 'Jobs', icon: Briefcase },
    { id: 'applications', label: 'Applications', icon: ClipboardList },
    { id: 'profile', label: 'Profile', icon: UserIcon },
  ];

  const appFilterTabs = [
    'All',
    'Submitted',
    'Under Review',
    'Shortlisted',
    'Interview Scheduled',
    'Selected',
    'Rejected',
  ];

  const filteredApplications =
    appStatusFilter === 'All'
      ? applications
      : applications.filter((a) => a.applicationStatus === appStatusFilter);

  return (
    <div className="min-h-screen bg-[#F8F4F0] flex flex-col lg:flex-row">
      {/* Desktop Sidebar */}
      <aside className="hidden lg:flex lg:w-64 lg:shrink-0 flex-col bg-white border-r border-[#E9E1DE] sticky top-0 h-screen">
        <div
          className="px-6 py-5 flex items-center gap-3 text-white"
          style={{ background: 'linear-gradient(180deg, #7A1A2D 0%, #74182A 100%)' }}
        >
          <VoltareWingedLogo className="w-7 h-5" lightOnMaroon />
          <span className="font-serif-brand text-2xl font-bold tracking-[0.12em]">VOLTARE</span>
        </div>

        <nav className="flex-1 p-4 space-y-1" aria-label="Candidate navigation">
          {navItems.map((item) => {
            const Icon = item.icon;
            const active = activeTab === item.id && !selectedJob;
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => {
                  setActiveTab(item.id);
                  setSelectedJob(null);
                  setApplySuccessJob(null);
                }}
                className={`w-full min-h-[44px] flex items-center gap-3 px-4 rounded-xl text-sm font-semibold transition-colors cursor-pointer whitespace-nowrap ${
                  active
                    ? 'bg-[#F3E7E9] text-[#74182A]'
                    : 'text-[#6D6063] hover:bg-[#F8F4F0] hover:text-[#1E181A]'
                }`}
              >
                <Icon className="w-4 h-4 shrink-0" />
                <span>{item.label}</span>
                {item.id === 'jobs' && (
                  <span className="ml-auto text-xs text-[#6D6063] tabular-nums">{jobsTotal}</span>
                )}
                {item.id === 'applications' && applications.length > 0 && (
                  <span className="ml-auto text-xs text-[#6D6063] tabular-nums">
                    {applications.length}
                  </span>
                )}
              </button>
            );
          })}
        </nav>

        <div className="p-4 border-t border-[#E9E1DE] space-y-2">
          <div className="px-3 py-2">
            <p className="text-sm font-bold text-[#1E181A] truncate">{user.fullName}</p>
            <p className="text-xs text-[#6D6063] truncate">{user.department || 'Candidate'}</p>
          </div>
          <PWAInstallButton variant="sidebar" />
          <button
            type="button"
            onClick={onLogout}
            className="w-full min-h-[40px] flex items-center gap-2.5 px-3 rounded-lg text-xs font-semibold text-[#A61C2E] hover:bg-[#FBE9EB] transition-colors cursor-pointer"
          >
            <LogOut className="w-4 h-4" />
            <span>Sign Out</span>
          </button>
        </div>
      </aside>

      {/* Main Column */}
      <div className="flex-1 flex flex-col min-w-0 pb-20 lg:pb-0">
        {/* Top Bar */}
        <header
          className="sticky top-0 z-30 h-14 px-4 sm:px-6 lg:px-8 flex items-center justify-between gap-4 text-white lg:text-[#1E181A] lg:bg-white lg:border-b lg:border-[#E9E1DE]"
          style={{}}
        >
          <div
            className="lg:hidden absolute inset-0 -z-10"
            style={{ background: 'linear-gradient(180deg, #7A1A2D 0%, #74182A 100%)' }}
          />
          <div className="flex items-center gap-2.5 min-w-0">
            {selectedJob ? (
              <button
                type="button"
                onClick={() => setSelectedJob(null)}
                className="min-w-[40px] min-h-[40px] -ml-2 flex items-center justify-center rounded-lg hover:bg-white/10 lg:hover:bg-[#F8F4F0]"
                aria-label="Back to jobs"
              >
                <ArrowLeft className="w-5 h-5" />
              </button>
            ) : (
              <VoltareWingedLogo className="w-6 h-5 lg:hidden shrink-0" lightOnMaroon />
            )}
            <span className="font-serif-brand lg:font-sans text-xl lg:text-base font-bold tracking-[0.1em] lg:tracking-normal truncate">
              {selectedJob
                ? selectedJob.jobTitle
                : activeTab === 'home'
                  ? 'VOLTARE'
                  : activeTab === 'jobs'
                    ? 'Jobs'
                    : activeTab === 'applications'
                      ? 'My Applications'
                      : 'My Profile'}
            </span>
          </div>

          <div className="flex items-center gap-2 shrink-0">
            <div className="lg:hidden">
              <PWAInstallButton variant="light" />
            </div>
            <button
              type="button"
              onClick={onOpenNotifications}
              aria-label="Open notifications"
              className="relative min-w-[44px] min-h-[44px] flex items-center justify-center rounded-xl hover:bg-white/10 lg:hover:bg-[#F8F4F0] transition-colors cursor-pointer"
            >
              <Bell className="w-5 h-5" />
              {unreadCount > 0 && (
                <span className="absolute top-2 right-2 min-w-[16px] h-4 px-1 rounded-full bg-[#A61C2E] lg:bg-[#74182A] text-[10px] font-bold text-white flex items-center justify-center tabular-nums">
                  {unreadCount}
                </span>
              )}
            </button>
          </div>
        </header>

        {/* Scrollable Content */}
        <main className="flex-1 px-4 sm:px-6 lg:px-8 py-6 max-w-6xl w-full mx-auto">
          {/* APPLICATION SUCCESS SCREEN */}
          {applySuccessJob ? (
            <div className="max-w-md mx-auto my-8 bg-white rounded-2xl border border-[#E9E1DE] p-8 text-center">
              <div className="w-20 h-20 rounded-full bg-[#74182A] text-white flex items-center justify-center mx-auto mb-5">
                <CheckCircle2 className="w-10 h-10" />
              </div>
              <h1 className="text-2xl font-extrabold text-[#1E181A]">Application Submitted</h1>
              <p className="text-sm text-[#6D6063] mt-2 leading-relaxed">
                Your application for <span className="font-semibold text-[#1E181A]">{applySuccessJob.jobTitle}</span>{' '}
                at {applySuccessJob.companyName} ({applySuccessJob.jobId}) has been recorded.
              </p>
              <div className="mt-7 space-y-2.5">
                <button
                  type="button"
                  onClick={() => {
                    setApplySuccessJob(null);
                    setSelectedJob(null);
                    setActiveTab('applications');
                  }}
                  className="w-full h-12 rounded-full bg-[#74182A] hover:bg-[#5A1120] text-white text-sm font-bold transition-colors cursor-pointer"
                >
                  View My Applications
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setApplySuccessJob(null);
                    setSelectedJob(null);
                    setActiveTab('jobs');
                  }}
                  className="w-full h-11 rounded-full text-[#74182A] hover:bg-[#F3E7E9] text-sm font-bold transition-colors cursor-pointer"
                >
                  Browse More Jobs
                </button>
              </div>
            </div>
          ) : selectedJob ? (
            /* JOB DETAILS VIEW */
            <div className="max-w-3xl mx-auto space-y-6">
              <div className="bg-white rounded-2xl border border-[#E9E1DE] p-6 sm:p-8">
                <p className="text-xs font-semibold text-[#74182A] tabular-nums">
                  {selectedJob.jobId} · {selectedJob.domain} · {selectedJob.jobType}
                </p>
                <h1 className="text-2xl sm:text-3xl font-extrabold text-[#1E181A] mt-2">
                  {selectedJob.jobTitle}
                </h1>
                <p className="text-sm font-medium text-[#6D6063] mt-1.5">
                  {selectedJob.companyName} · {selectedJob.location}
                  {selectedJob.compensation ? ` · ${selectedJob.compensation}` : ''}
                </p>

                <div className="grid grid-cols-2 sm:grid-cols-3 gap-4 mt-6 pt-5 border-t border-[#F0E8E5] text-xs">
                  <div>
                    <p className="text-[#988A8D]">Experience</p>
                    <p className="font-semibold text-[#1E181A] mt-0.5">
                      {selectedJob.experience || 'Entry Level / Freshers'}
                    </p>
                  </div>
                  <div>
                    <p className="text-[#988A8D]">Closing Date</p>
                    <p className="font-semibold text-[#1E181A] mt-0.5 tabular-nums">
                      {formatShortDate(selectedJob.closingDate)}
                    </p>
                  </div>
                  <div>
                    <p className="text-[#988A8D]">Status</p>
                    <div className="mt-0.5">
                      <StatusReadout status={selectedJob.isOpen ? 'Active' : 'Closed'} />
                    </div>
                  </div>
                </div>

                <div className="mt-6 pt-6 border-t border-[#F0E8E5] space-y-5">
                  {selectedJob.sections.map((sec, idx) => (
                    <section key={idx} className="space-y-2">
                      <h2 className="text-base font-bold text-[#1E181A]">{sec.heading}</h2>
                      {sec.paragraphs?.map((p, pIdx) => (
                        <p key={pIdx} className="text-sm text-[#6D6063] leading-relaxed">
                          {p}
                        </p>
                      ))}
                      {sec.bullets && (
                        <ul className="list-disc pl-5 space-y-1.5 text-sm text-[#6D6063] leading-relaxed">
                          {sec.bullets.map((b, bIdx) => (
                            <li key={bIdx}>{b}</li>
                          ))}
                        </ul>
                      )}
                    </section>
                  ))}
                </div>

                <div className="mt-8 pt-6 border-t border-[#F0E8E5] flex flex-col sm:flex-row items-stretch sm:items-center gap-3">
                  {appliedJobIds.has(selectedJob.wixRecordId) ? (
                    <button
                      type="button"
                      onClick={() => {
                        setSelectedJob(null);
                        setActiveTab('applications');
                      }}
                      className="h-12 px-6 rounded-full bg-[#E6F4EC] text-[#1E6B40] text-sm font-bold inline-flex items-center justify-center gap-2 cursor-pointer"
                    >
                      <CheckCircle2 className="w-4 h-4" />
                      Already Applied — Track Status
                    </button>
                  ) : (
                    <button
                      type="button"
                      disabled={!selectedJob.isOpen}
                      onClick={() => {
                        setApplyError(null);
                        setShowApplyModal(true);
                      }}
                      className="h-12 px-8 rounded-full bg-[#74182A] hover:bg-[#5A1120] disabled:bg-[#988A8D] text-white text-sm font-bold transition-colors cursor-pointer"
                    >
                      {selectedJob.isOpen ? 'Apply Now' : 'Applications Closed'}
                    </button>
                  )}

                  {selectedJob.isApplyLinkValid && selectedJob.applyLink && (
                    <a
                      href={selectedJob.applyLink}
                      target="_blank"
                      rel="noopener noreferrer"
                      className="h-12 px-6 rounded-full border border-[#E9E1DE] hover:border-[#74182A] text-sm font-semibold text-[#1E181A] inline-flex items-center justify-center gap-2 transition-colors"
                    >
                      <span>Open External Form</span>
                      <ExternalLink className="w-4 h-4 text-[#74182A]" />
                    </a>
                  )}
                </div>
              </div>
            </div>
          ) : activeTab === 'home' ? (
            /* CANDIDATE HOME TAB */
            <div className="space-y-7">
              <div className="flex flex-col sm:flex-row sm:items-end justify-between gap-4">
                <div>
                  <h1 className="text-2xl sm:text-3xl font-extrabold text-[#1E181A]">
                    Hello, {firstName}
                  </h1>
                  <p className="text-sm text-[#6D6063] mt-1">
                    Explore the latest curated job opportunities from Voltare CMS.
                  </p>
                </div>

                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    setActiveTab('jobs');
                  }}
                  className="relative w-full sm:w-80"
                >
                  <Search className="w-4 h-4 text-[#988A8D] absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none" />
                  <input
                    type="search"
                    value={query}
                    onChange={(e) => setQuery(e.target.value)}
                    placeholder="Search roles, cities, or Job IDs..."
                    className="w-full h-11 pl-10 pr-4 text-sm bg-white border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A]"
                  />
                </form>
              </div>

              {/* Hero Banner */}
              <div
                className="rounded-2xl p-6 sm:p-8 flex flex-col sm:flex-row sm:items-center justify-between gap-6 border border-[#74182A]/10"
                style={{
                  background: 'linear-gradient(110deg, #F4E4E7 0%, #EAD6DC 55%, #DFC5CE 100%)',
                }}
              >
                <div className="max-w-xl">
                  <p className="font-serif-brand italic text-base text-[#74182A] font-semibold">
                    Voltare Career Portal
                  </p>
                  <h2 className="text-2xl sm:text-3xl font-extrabold text-[#2B1218] mt-1 leading-tight">
                    Build Your Career with Voltare
                  </h2>
                  <p className="text-sm text-[#573A42] mt-2">
                    Apply directly with your verified profile and track every stage from review to selection.
                  </p>
                </div>
                <button
                  type="button"
                  onClick={() => setActiveTab('jobs')}
                  className="h-12 px-6 rounded-full bg-[#74182A] hover:bg-[#5A1120] text-white text-sm font-bold inline-flex items-center justify-center gap-2 shrink-0 transition-colors cursor-pointer whitespace-nowrap"
                >
                  <span>Explore All Jobs</span>
                  <ChevronRight className="w-4 h-4" />
                </button>
              </div>

              {/* Compact Summary Metrics Strip */}
              <div className="grid grid-cols-3 gap-4 bg-white rounded-2xl border border-[#E9E1DE] p-5">
                <div>
                  <p className="text-xs text-[#6D6063]">Open Positions</p>
                  <p className="text-2xl font-extrabold text-[#1E181A] mt-1 tabular-nums">{jobsTotal}</p>
                </div>
                <div className="border-l border-[#F0E8E5] pl-4">
                  <p className="text-xs text-[#6D6063]">Applications Sent</p>
                  <p className="text-2xl font-extrabold text-[#1E181A] mt-1 tabular-nums">
                    {applications.length}
                  </p>
                </div>
                <div className="border-l border-[#F0E8E5] pl-4">
                  <p className="text-xs text-[#6D6063]">Shortlisted</p>
                  <p className="text-2xl font-extrabold text-[#1E6B40] mt-1 tabular-nums">
                    {shortlistedCount}
                  </p>
                </div>
              </div>

              {/* Latest Jobs */}
              <section className="space-y-4">
                <div className="flex items-center justify-between">
                  <h2 className="text-lg font-extrabold text-[#1E181A]">Latest Jobs</h2>
                  <button
                    type="button"
                    onClick={() => setActiveTab('jobs')}
                    className="text-xs font-bold text-[#74182A] hover:underline cursor-pointer"
                  >
                    View All →
                  </button>
                </div>

                {jobsLoading ? (
                  <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                    {[1, 2, 3, 4].map((n) => (
                      <div key={n} className="h-40 rounded-2xl bg-white border border-[#E9E1DE] animate-pulse" />
                    ))}
                  </div>
                ) : (
                  <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                    {jobs.slice(0, 4).map((job) => (
                      <JobCard
                        key={job.wixRecordId}
                        job={job}
                        applied={appliedJobIds.has(job.wixRecordId)}
                        onSelect={() => setSelectedJob(job)}
                      />
                    ))}
                  </div>
                )}
              </section>
            </div>
          ) : activeTab === 'jobs' ? (
            /* CANDIDATE JOBS TAB */
            <div className="space-y-5">
              <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                <div>
                  <h1 className="text-2xl font-extrabold text-[#1E181A]">
                    Open Opportunities <span className="text-[#6D6063] font-semibold text-base tabular-nums">({jobsTotal})</span>
                  </h1>
                  <p className="text-xs text-[#6D6063] mt-0.5">
                    Dynamically synced from Voltare CMS · Search by title, Job ID, domain, or city
                  </p>
                </div>
                <button
                  type="button"
                  disabled={!isOnline}
                  onClick={() => loadJobs({ refresh: true })}
                  className="min-h-[40px] px-4 rounded-xl bg-white border border-[#E9E1DE] hover:border-[#74182A] disabled:opacity-50 text-xs font-semibold text-[#1E181A] inline-flex items-center gap-2 self-start sm:self-auto cursor-pointer whitespace-nowrap"
                >
                  <RefreshCw className={`w-3.5 h-3.5 text-[#74182A] ${jobsLoading ? 'animate-spin' : ''}`} />
                  <span>Refresh Jobs</span>
                </button>
              </div>

              {!isOnline && (
                <div className="px-4 py-3 rounded-xl bg-[#FDF6E7] border border-[#9A6300]/25 text-xs font-medium text-[#7A4E00] flex items-center gap-2.5">
                  <WifiOff className="w-4 h-4 shrink-0" />
                  <span>
                    You are offline. Viewing recently cached job listings — reconnect to apply or refresh live CMS openings.
                  </span>
                </div>
              )}

              {/* Search & Dynamic Filters */}
              <div className="bg-white rounded-2xl border border-[#E9E1DE] p-4 flex flex-col md:flex-row gap-3">
                <div className="relative flex-1">
                  <Search className="w-4 h-4 text-[#988A8D] absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none" />
                  <input
                    type="search"
                    value={query}
                    onChange={(e) => setQuery(e.target.value)}
                    placeholder="Search title, company, Job ID..."
                    className="w-full h-11 pl-10 pr-4 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                  />
                </div>

                <div className="grid grid-cols-3 md:flex items-center gap-2">
                  <select
                    aria-label="Filter by domain"
                    value={domain}
                    onChange={(e) => setDomain(e.target.value)}
                    className="h-11 px-3 text-xs font-semibold bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl text-[#1E181A] focus:outline-none focus:border-[#74182A]"
                  >
                    <option value="">All Domains</option>
                    {filterOptions.domains.map((d) => (
                      <option key={d} value={d}>
                        {d}
                      </option>
                    ))}
                  </select>

                  <select
                    aria-label="Filter by location"
                    value={location}
                    onChange={(e) => setLocation(e.target.value)}
                    className="h-11 px-3 text-xs font-semibold bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl text-[#1E181A] focus:outline-none focus:border-[#74182A]"
                  >
                    <option value="">All Locations</option>
                    {filterOptions.locations.map((loc) => (
                      <option key={loc} value={loc}>
                        {loc}
                      </option>
                    ))}
                  </select>

                  <select
                    aria-label="Filter by job type"
                    value={jobType}
                    onChange={(e) => setJobType(e.target.value)}
                    className="h-11 px-3 text-xs font-semibold bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl text-[#1E181A] focus:outline-none focus:border-[#74182A]"
                  >
                    <option value="">All Types</option>
                    {filterOptions.jobTypes.map((jt) => (
                      <option key={jt} value={jt}>
                        {jt}
                      </option>
                    ))}
                  </select>

                  {(query || domain || location || jobType) && (
                    <button
                      type="button"
                      onClick={() => {
                        setQuery('');
                        setDomain('');
                        setLocation('');
                        setJobType('');
                      }}
                      className="h-11 px-3 text-xs font-bold text-[#74182A] hover:bg-[#F3E7E9] rounded-xl whitespace-nowrap cursor-pointer"
                    >
                      Clear
                    </button>
                  )}
                </div>
              </div>

              {jobsError ? (
                <div className="bg-white rounded-2xl border border-[#E9E1DE] p-8 text-center">
                  <p className="text-sm font-semibold text-[#A61C2E]">{jobsError}</p>
                  <button
                    type="button"
                    onClick={() => loadJobs({ refresh: true })}
                    className="mt-4 h-10 px-5 rounded-full bg-[#74182A] text-white text-xs font-bold"
                  >
                    Retry
                  </button>
                </div>
              ) : jobsLoading ? (
                <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                  {[1, 2, 3, 4].map((n) => (
                    <div key={n} className="h-44 rounded-2xl bg-white border border-[#E9E1DE] animate-pulse" />
                  ))}
                </div>
              ) : jobs.length === 0 ? (
                <div className="bg-white rounded-2xl border border-[#E9E1DE] p-10 text-center">
                  <SlidersHorizontal className="w-8 h-8 text-[#988A8D] mx-auto mb-3" />
                  <p className="text-sm font-bold text-[#1E181A]">No matching jobs found</p>
                  <p className="text-xs text-[#6D6063] mt-1">
                    Try clearing one of your active filters to view all available positions.
                  </p>
                  <button
                    type="button"
                    onClick={() => {
                      setQuery('');
                      setDomain('');
                      setLocation('');
                      setJobType('');
                    }}
                    className="mt-4 h-10 px-5 rounded-full bg-[#74182A] text-white text-xs font-bold cursor-pointer"
                  >
                    Reset Filters
                  </button>
                </div>
              ) : (
                <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                  {jobs.map((job) => (
                    <JobCard
                      key={job.wixRecordId}
                      job={job}
                      applied={appliedJobIds.has(job.wixRecordId)}
                      onSelect={() => setSelectedJob(job)}
                    />
                  ))}
                </div>
              )}
            </div>
          ) : activeTab === 'applications' ? (
            /* CANDIDATE APPLICATIONS TAB */
            <div className="space-y-5">
              <div>
                <h1 className="text-2xl font-extrabold text-[#1E181A]">My Applications</h1>
                <p className="text-xs text-[#6D6063] mt-0.5">
                  Real-time application tracking across all submitted Voltare roles
                </p>
              </div>

              <div className="flex items-center gap-1.5 overflow-x-auto pb-1">
                {appFilterTabs.map((tab) => (
                  <button
                    key={tab}
                    type="button"
                    onClick={() => setAppStatusFilter(tab)}
                    className={`min-h-[36px] px-3.5 rounded-lg text-xs font-semibold transition-colors whitespace-nowrap shrink-0 cursor-pointer ${
                      appStatusFilter === tab
                        ? 'bg-[#74182A] text-white'
                        : 'bg-white border border-[#E9E1DE] text-[#6D6063] hover:text-[#1E181A]'
                    }`}
                  >
                    {tab}
                  </button>
                ))}
              </div>

              {appsLoading ? (
                <div className="space-y-3">
                  {[1, 2].map((n) => (
                    <div key={n} className="h-24 rounded-2xl bg-white border border-[#E9E1DE] animate-pulse" />
                  ))}
                </div>
              ) : filteredApplications.length === 0 ? (
                <div className="bg-white rounded-2xl border border-[#E9E1DE] p-10 text-center">
                  <p className="text-sm font-bold text-[#1E181A]">No applications in this category</p>
                  <p className="text-xs text-[#6D6063] mt-1">
                    Explore open roles in the Jobs tab to submit your next application.
                  </p>
                  <button
                    type="button"
                    onClick={() => setActiveTab('jobs')}
                    className="mt-4 h-10 px-5 rounded-full bg-[#74182A] text-white text-xs font-bold cursor-pointer"
                  >
                    Browse Jobs
                  </button>
                </div>
              ) : (
                <div className="bg-white rounded-2xl border border-[#E9E1DE] divide-y divide-[#F0E8E5]">
                  {filteredApplications.map((app) => (
                    <button
                      key={app.applicationId}
                      type="button"
                      onClick={() => setSelectedApp(app)}
                      className="w-full text-left p-5 hover:bg-[#FBF9F7] transition-colors flex flex-col sm:flex-row sm:items-center justify-between gap-3 cursor-pointer"
                    >
                      <div className="min-w-0">
                        <p className="text-xs font-semibold text-[#74182A] tabular-nums">
                          {app.jobId} · {app.companyNameSnapshot}
                        </p>
                        <h3 className="text-base font-bold text-[#1E181A] mt-0.5 truncate">
                          {app.jobTitleSnapshot}
                        </h3>
                        <p className="text-xs text-[#6D6063] mt-1 tabular-nums">
                          Submitted {formatShortDate(app.submittedAt)} · Resume: {app.resumeName}
                        </p>
                      </div>
                      <div className="flex items-center gap-4 shrink-0">
                        <StatusReadout status={app.applicationStatus} />
                        <ChevronRight className="w-4 h-4 text-[#988A8D]" />
                      </div>
                    </button>
                  ))}
                </div>
              )}
            </div>
          ) : (
            /* CANDIDATE PROFILE & RESUME MANAGEMENT TAB */
            <div className="grid grid-cols-1 lg:grid-cols-3 gap-6">
              <form
                onSubmit={handleSaveProfile}
                className="lg:col-span-2 bg-white rounded-2xl border border-[#E9E1DE] p-6 space-y-4"
              >
                <div>
                  <h1 className="text-xl font-extrabold text-[#1E181A]">Candidate Profile</h1>
                  <p className="text-xs text-[#6D6063] mt-0.5">
                    Keep your academic and contact details up to date for one-tap applications.
                  </p>
                </div>

                {profileMsg && (
                  <p className="text-xs font-semibold text-[#1E6B40]">{profileMsg}</p>
                )}

                <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                  <div>
                    <label className="block text-xs font-semibold text-[#1E181A] mb-1">Full Name</label>
                    <input
                      type="text"
                      required
                      value={editName}
                      onChange={(e) => setEditName(e.target.value)}
                      className="w-full h-11 px-3.5 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                    />
                  </div>
                  <div>
                    <label className="block text-xs font-semibold text-[#1E181A] mb-1">Email</label>
                    <input
                      type="email"
                      disabled
                      value={user.email}
                      className="w-full h-11 px-3.5 text-sm bg-[#F3EFEC] border border-[#E9E1DE] rounded-xl text-[#6D6063]"
                    />
                  </div>
                  <div>
                    <label className="block text-xs font-semibold text-[#1E181A] mb-1">Phone Number</label>
                    <input
                      type="tel"
                      value={editPhone}
                      onChange={(e) => setEditPhone(e.target.value)}
                      className="w-full h-11 px-3.5 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white tabular-nums"
                    />
                  </div>
                  <div>
                    <label className="block text-xs font-semibold text-[#1E181A] mb-1">Institution</label>
                    <input
                      type="text"
                      value={editCollege}
                      onChange={(e) => setEditCollege(e.target.value)}
                      className="w-full h-11 px-3.5 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                    />
                  </div>
                  <div>
                    <label className="block text-xs font-semibold text-[#1E181A] mb-1">Department</label>
                    <input
                      type="text"
                      value={editDept}
                      onChange={(e) => setEditDept(e.target.value)}
                      className="w-full h-11 px-3.5 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                    />
                  </div>
                  <div>
                    <label className="block text-xs font-semibold text-[#1E181A] mb-1">Graduation Year</label>
                    <input
                      type="number"
                      min={1990}
                      max={2035}
                      value={editGradYear}
                      onChange={(e) => setEditGradYear(e.target.value)}
                      className="w-full h-11 px-3.5 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white tabular-nums"
                    />
                  </div>
                </div>

                <div>
                  <label className="block text-xs font-semibold text-[#1E181A] mb-1">LinkedIn URL</label>
                  <input
                    type="url"
                    value={editLinkedin}
                    onChange={(e) => setEditLinkedin(e.target.value)}
                    placeholder="https://linkedin.com/in/your-profile"
                    className="w-full h-11 px-3.5 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                  />
                </div>

                <div className="pt-2">
                  <button
                    type="submit"
                    disabled={profileSaving}
                    className="h-11 px-7 rounded-full bg-[#74182A] hover:bg-[#5A1120] text-white text-sm font-bold transition-colors cursor-pointer"
                  >
                    {profileSaving ? 'Saving...' : 'Save Changes'}
                  </button>
                </div>
              </form>

              <div className="space-y-6">
                {/* Resume Vault */}
                <div className="bg-white rounded-2xl border border-[#E9E1DE] p-6 space-y-4">
                  <div>
                    <h2 className="text-base font-extrabold text-[#1E181A]">Resume Management</h2>
                    <p className="text-xs text-[#6D6063] mt-0.5">
                      Private document storage · PDF or DOCX up to 5 MB
                    </p>
                  </div>

                  {resumeMsg && (
                    <p className="text-xs font-semibold text-[#74182A]">{resumeMsg}</p>
                  )}

                  {user.resumeId && user.resumeName ? (
                    <div className="p-3.5 rounded-xl bg-[#F8F4F0] border border-[#E9E1DE] space-y-3">
                      <div className="flex items-start gap-2.5">
                        <FileText className="w-5 h-5 text-[#74182A] shrink-0 mt-0.5" />
                        <div className="min-w-0">
                          <p className="text-xs font-bold text-[#1E181A] truncate">{user.resumeName}</p>
                          <p className="text-[11px] text-[#1E6B40] font-medium">Active default resume</p>
                        </div>
                      </div>
                      <div className="flex items-center gap-2">
                        <button
                          type="button"
                          onClick={() => downloadProtectedResume(user.resumeId!, user.resumeName!)}
                          className="flex-1 h-9 rounded-lg bg-white border border-[#E9E1DE] hover:border-[#74182A] text-xs font-semibold text-[#1E181A] inline-flex items-center justify-center gap-1.5 cursor-pointer"
                        >
                          <Download className="w-3.5 h-3.5 text-[#74182A]" />
                          Download
                        </button>
                        <button
                          type="button"
                          onClick={handleDeleteResume}
                          aria-label="Remove resume"
                          className="h-9 px-3 rounded-lg bg-white border border-[#E9E1DE] hover:border-[#A61C2E] text-[#A61C2E] cursor-pointer"
                        >
                          <Trash2 className="w-3.5 h-3.5" />
                        </button>
                      </div>
                    </div>
                  ) : (
                    <p className="text-xs text-[#6D6063]">No resume uploaded yet.</p>
                  )}

                  <label className="w-full h-11 rounded-full bg-[#F3E7E9] hover:bg-[#74182A] text-[#74182A] hover:text-white text-xs font-bold inline-flex items-center justify-center gap-2 transition-colors cursor-pointer">
                    <Upload className="w-4 h-4" />
                    <span>{uploadingResume ? 'Uploading...' : user.resumeId ? 'Replace Resume' : 'Upload Resume'}</span>
                    <input
                      type="file"
                      accept=".pdf,.docx,application/pdf,application/vnd.openxmlformats-officedocument.wordprocessingml.document"
                      className="sr-only"
                      disabled={uploadingResume}
                      onChange={(e) => handleResumeFileUpload(e.target.files?.[0])}
                    />
                  </label>
                </div>

                {/* Notification Preferences */}
                <div className="bg-white rounded-2xl border border-[#E9E1DE] p-6 space-y-3">
                  <h2 className="text-base font-extrabold text-[#1E181A]">Notification Preferences</h2>
                  {[
                    { key: 'newJobs' as const, label: 'New Job Alerts' },
                    { key: 'statusUpdates' as const, label: 'Application Status Updates' },
                    { key: 'campusDrives' as const, label: 'Campus Drive Announcements' },
                  ].map((pref) => (
                    <label
                      key={pref.key}
                      className="flex items-center justify-between py-1.5 text-xs font-medium text-[#1E181A] cursor-pointer"
                    >
                      <span>{pref.label}</span>
                      <input
                        type="checkbox"
                        checked={notifPrefs[pref.key]}
                        onChange={(e) =>
                          setNotifPrefs((prev) => ({ ...prev, [pref.key]: e.target.checked }))
                        }
                        className="w-4 h-4 accent-[#74182A]"
                      />
                    </label>
                  ))}

                  <div className="pt-3 border-t border-[#F0E8E5] lg:hidden">
                    <button
                      type="button"
                      onClick={onLogout}
                      className="w-full h-10 rounded-full border border-[#A61C2E]/30 text-[#A61C2E] text-xs font-bold"
                    >
                      Sign Out
                    </button>
                  </div>
                </div>
              </div>
            </div>
          )}
        </main>
      </div>

      {/* Mobile 4-Tab Bottom Navigation: Home | Jobs | Applications | Profile */}
      <nav
        aria-label="Mobile candidate navigation"
        className="lg:hidden fixed bottom-0 left-0 right-0 z-40 h-16 bg-white/95 backdrop-blur-md border-t border-[#E9E1DE] grid grid-cols-4 items-center"
      >
        {navItems.map((item) => {
          const Icon = item.icon;
          const active = activeTab === item.id;
          return (
            <button
              key={item.id}
              type="button"
              onClick={() => {
                setActiveTab(item.id);
                setSelectedJob(null);
                setApplySuccessJob(null);
              }}
              className={`min-h-[48px] flex flex-col items-center justify-center gap-1 text-[11px] font-semibold transition-colors ${
                active ? 'text-[#74182A]' : 'text-[#988A8D]'
              }`}
            >
              <Icon className="w-5 h-5" />
              <span>{item.label}</span>
            </button>
          );
        })}
      </nav>

      {/* Apply Now Modal */}
      {showApplyModal && selectedJob && (
        <div
          className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/45 backdrop-blur-[2px]"
          role="dialog"
          aria-modal="true"
          aria-label="Submit Application"
        >
          <div className="bg-white rounded-2xl border border-[#E9E1DE] w-full max-w-md p-6 space-y-4">
            <div className="flex items-start justify-between gap-3">
              <div>
                <p className="text-xs font-semibold text-[#74182A]">{selectedJob.jobId}</p>
                <h2 className="text-lg font-extrabold text-[#1E181A] mt-0.5">
                  Apply to {selectedJob.jobTitle}
                </h2>
                <p className="text-xs text-[#6D6063]">{selectedJob.companyName}</p>
              </div>
              <button
                type="button"
                onClick={() => setShowApplyModal(false)}
                aria-label="Close"
                className="min-w-[36px] min-h-[36px] flex items-center justify-center rounded-lg text-[#6D6063] hover:bg-[#F8F4F0]"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            {applyError && (
              <div className="p-3 rounded-xl bg-[#FBE9EB] text-xs font-medium text-[#A61C2E]">
                {applyError}
              </div>
            )}

            <div className="space-y-2.5 text-xs bg-[#F8F4F0] rounded-xl p-4 border border-[#E9E1DE]">
              <div className="flex justify-between gap-2">
                <span className="text-[#6D6063]">Candidate</span>
                <span className="font-semibold text-[#1E181A]">{user.fullName}</span>
              </div>
              <div className="flex justify-between gap-2">
                <span className="text-[#6D6063]">Email</span>
                <span className="font-semibold text-[#1E181A]">{user.email}</span>
              </div>
              <div className="flex justify-between gap-2">
                <span className="text-[#6D6063]">Department</span>
                <span className="font-semibold text-[#1E181A]">
                  {user.department || 'General'} ({user.graduationYear || 2026})
                </span>
              </div>
            </div>

            <div className="space-y-2">
              <p className="text-xs font-semibold text-[#1E181A]">Attached Resume (PDF or DOCX)</p>
              {user.resumeName ? (
                <div className="flex items-center justify-between p-3 rounded-xl bg-[#EEF8F2] border border-[#1E6B40]/25 text-xs">
                  <span className="font-semibold text-[#1E6B40] truncate">{user.resumeName}</span>
                  <label className="text-[#74182A] font-bold hover:underline cursor-pointer shrink-0 ml-2">
                    Change
                    <input
                      type="file"
                      accept=".pdf,.docx"
                      className="sr-only"
                      onChange={(e) => handleResumeFileUpload(e.target.files?.[0])}
                    />
                  </label>
                </div>
              ) : (
                <label className="w-full py-5 rounded-xl border border-dashed border-[#C7A4AC] flex flex-col items-center justify-center gap-1 text-xs font-semibold text-[#74182A] cursor-pointer hover:bg-[#FBF6F7]">
                  <Upload className="w-5 h-5" />
                  <span>{uploadingResume ? 'Uploading...' : 'Tap to upload PDF or DOCX (max 5 MB)'}</span>
                  <input
                    type="file"
                    accept=".pdf,.docx"
                    className="sr-only"
                    onChange={(e) => handleResumeFileUpload(e.target.files?.[0])}
                  />
                </label>
              )}
            </div>

            <div className="flex items-center gap-3 pt-2">
              <button
                type="button"
                onClick={() => setShowApplyModal(false)}
                className="flex-1 h-11 rounded-full border border-[#E9E1DE] text-xs font-bold text-[#6D6063] hover:text-[#1E181A] cursor-pointer"
              >
                Cancel
              </button>
              <button
                type="button"
                disabled={applySubmitting || uploadingResume || !isOnline}
                onClick={handleSubmitApplication}
                className="flex-1 h-11 rounded-full bg-[#74182A] hover:bg-[#5A1120] disabled:opacity-60 text-white text-xs font-bold cursor-pointer"
              >
                {!isOnline
                  ? 'Reconnect to Submit'
                  : applySubmitting
                    ? 'Submitting...'
                    : 'Submit Application'}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Application Detail Modal */}
      {selectedApp && (
        <div
          className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/45 backdrop-blur-[2px]"
          role="dialog"
          aria-modal="true"
          aria-label="Application Details"
        >
          <div className="bg-white rounded-2xl border border-[#E9E1DE] w-full max-w-md p-6 space-y-4">
            <div className="flex items-start justify-between gap-3">
              <div>
                <p className="text-xs font-semibold text-[#74182A]">{selectedApp.jobId}</p>
                <h2 className="text-lg font-extrabold text-[#1E181A] mt-0.5">
                  {selectedApp.jobTitleSnapshot}
                </h2>
                <p className="text-xs text-[#6D6063]">{selectedApp.companyNameSnapshot}</p>
              </div>
              <button
                type="button"
                onClick={() => setSelectedApp(null)}
                aria-label="Close"
                className="min-w-[36px] min-h-[36px] flex items-center justify-center rounded-lg text-[#6D6063] hover:bg-[#F8F4F0]"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="py-3 border-y border-[#F0E8E5] space-y-2 text-xs">
              <div className="flex items-center justify-between">
                <span className="text-[#6D6063]">Current Status</span>
                <StatusReadout status={selectedApp.applicationStatus} />
              </div>
              <div className="flex items-center justify-between">
                <span className="text-[#6D6063]">Submitted</span>
                <span className="font-semibold text-[#1E181A] tabular-nums">
                  {formatShortDate(selectedApp.submittedAt)}
                </span>
              </div>
              <div className="flex items-center justify-between">
                <span className="text-[#6D6063]">Last Updated</span>
                <span className="font-semibold text-[#1E181A] tabular-nums">
                  {formatShortDate(selectedApp.updatedAt)}
                </span>
              </div>
              <div className="flex items-center justify-between">
                <span className="text-[#6D6063]">Submitted Resume</span>
                <span className="font-semibold text-[#1E181A] truncate max-w-[200px]">
                  {selectedApp.resumeName}
                </span>
              </div>
            </div>

            <div className="flex items-center gap-3">
              {selectedApp.resumeId && (
                <button
                  type="button"
                  onClick={() =>
                    downloadProtectedResume(selectedApp.resumeId!, selectedApp.resumeName)
                  }
                  className="flex-1 h-11 rounded-full border border-[#74182A] text-[#74182A] text-xs font-bold inline-flex items-center justify-center gap-1.5 cursor-pointer"
                >
                  <Download className="w-3.5 h-3.5" />
                  Download Resume
                </button>
              )}
              <button
                type="button"
                onClick={() => setSelectedApp(null)}
                className="flex-1 h-11 rounded-full bg-[#74182A] text-white text-xs font-bold cursor-pointer"
              >
                Close
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

function JobCard({
  job,
  applied,
  onSelect,
}: {
  job: JobRecord;
  applied: boolean;
  onSelect: () => void;
}) {
  return (
    <article className="bg-white rounded-2xl border border-[#E9E1DE] hover:border-[#74182A]/45 transition-colors p-5 flex flex-col justify-between gap-4">
      <div>
        <div className="flex items-center justify-between gap-2 text-xs">
          <span className="font-semibold text-[#74182A] tabular-nums">
            {job.jobId} · {job.domain}
          </span>
          {applied ? (
            <StatusReadout status="Submitted" />
          ) : (
            <span className="text-[#988A8D] tabular-nums">{job.jobType}</span>
          )}
        </div>
        <h3 className="text-base font-extrabold text-[#1E181A] mt-2 leading-snug">
          {job.jobTitle}
        </h3>
        <p className="text-xs text-[#6D6063] mt-1">
          {job.companyName} · {job.location}
          {job.compensation ? ` · ${job.compensation}` : ''}
        </p>
        <p className="text-xs text-[#6D6063] mt-2.5 line-clamp-2 leading-relaxed">{job.summary}</p>
      </div>

      <div className="pt-3 border-t border-[#F3ECE9] flex items-center justify-between gap-3">
        <span className="text-[11px] text-[#988A8D] tabular-nums">
          Closes {formatShortDate(job.closingDate)}
        </span>
        <button
          type="button"
          onClick={onSelect}
          className="h-9 px-4 rounded-full bg-[#74182A] hover:bg-[#5A1120] text-white text-xs font-bold transition-colors whitespace-nowrap cursor-pointer"
        >
          View Job
        </button>
      </div>
    </article>
  );
}
