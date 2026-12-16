import React, { useCallback, useEffect, useState } from 'react';
import {
  Home,
  Users,
  BarChart3,
  Building2,
  Bell,
  Search,
  Download,
  Calendar,
  LogOut,
  ChevronRight,
  ShieldAlert,
  X,
} from 'lucide-react';
import type { AuthUser, CollegeDashboardData, NotificationItem, StudentRecord } from '../types';
import { apiRequest } from '../lib/api';
import { StatusReadout, VoltareWingedLogo, formatShortDate } from './VoltareBrand';
import { PWAInstallButton } from './PWAControls';

type CollegeTab = 'home' | 'students' | 'reports' | 'profile';

interface CollegeWorkspaceProps {
  user: AuthUser;
  notifications: NotificationItem[];
  onOpenNotifications: () => void;
  onRefreshSession: () => void;
  onLogout: () => void;
}

export function CollegeWorkspace({
  user,
  notifications,
  onOpenNotifications,
  onRefreshSession,
  onLogout,
}: CollegeWorkspaceProps) {
  const [activeTab, setActiveTab] = useState<CollegeTab>('home');
  const [dashboard, setDashboard] = useState<CollegeDashboardData | null>(null);
  const [students, setStudents] = useState<StudentRecord[]>([]);
  const [loading, setLoading] = useState(true);
  const [studentQuery, setStudentQuery] = useState('');
  const [deptFilter, setDeptFilter] = useState('');
  const [statusFilter, setStatusFilter] = useState('');
  const [selectedStudent, setSelectedStudent] = useState<StudentRecord | null>(null);
  const [showDrivesModal, setShowDrivesModal] = useState(false);

  const loadData = useCallback(async () => {
    if (!user.collegeVerified) {
      setLoading(false);
      return;
    }
    setLoading(true);
    try {
      const [dashRes, stuRes] = await Promise.all([
        apiRequest<CollegeDashboardData>('/college/dashboard'),
        apiRequest<{ items: StudentRecord[] }>('/college/students'),
      ]);
      setDashboard(dashRes);
      setStudents(stuRes.items);
    } finally {
      setLoading(false);
    }
  }, [user.collegeVerified]);

  useEffect(() => {
    loadData();
  }, [loadData]);

  // Pending college verification gate
  if (!user.collegeVerified) {
    return (
      <div className="min-h-screen bg-[#F8F4F0] flex items-center justify-center p-6">
        <div className="bg-white rounded-2xl border border-[#E9E1DE] max-w-md w-full p-8 text-center space-y-4">
          <div className="w-16 h-16 rounded-full bg-[#F3E7E9] text-[#74182A] flex items-center justify-center mx-auto">
            <ShieldAlert className="w-8 h-8" />
          </div>
          <h1 className="text-xl font-extrabold text-[#1E181A]">Institution Verification Pending</h1>
          <p className="text-sm text-[#6D6063] leading-relaxed">
            <span className="font-semibold text-[#1E181A]">{user.collegeName}</span> is awaiting
            Voltare administrator approval before private student records and placement analytics can
            be accessed.
          </p>
          <div className="pt-3 space-y-2.5">
            <button
              type="button"
              onClick={onRefreshSession}
              className="w-full h-11 rounded-full bg-[#74182A] hover:bg-[#5A1120] text-white text-sm font-bold cursor-pointer"
            >
              Check Verification Status
            </button>
            <button
              type="button"
              onClick={onLogout}
              className="w-full h-10 rounded-full text-xs font-bold text-[#74182A] hover:bg-[#F3E7E9] cursor-pointer"
            >
              Sign Out
            </button>
          </div>
        </div>
      </div>
    );
  }

  function exportPlacementCsv() {
    if (!dashboard) return;
    const headers = ['Department', 'Registered', 'Applicants', 'Shortlisted', 'Selected', 'Placement %'];
    const rows = dashboard.departmentStats.map((d) => [
      d.department,
      d.registeredStudents,
      d.applicants,
      d.shortlistedStudents,
      d.selectedStudents,
      `${d.placementPercentage}%`,
    ]);
    const csv = [headers.join(','), ...rows.map((r) => r.join(','))].join('\n');
    const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `voltare_placement_report_${dashboard.college.collegeId}.csv`;
    document.body.appendChild(a);
    a.click();
    a.remove();
    URL.revokeObjectURL(url);
  }

  const unreadCount = notifications.filter((n) => !n.read).length;
  const departments = Array.from(new Set(students.map((s) => s.department))).sort();
  const filteredStudents = students.filter((s) => {
    if (deptFilter && s.department !== deptFilter) return false;
    if (statusFilter && s.placementStatus !== statusFilter) return false;
    if (studentQuery.trim()) {
      const q = studentQuery.toLowerCase();
      if (
        !`${s.fullName} ${s.email} ${s.department} ${s.placedCompany || ''}`.toLowerCase().includes(q)
      ) {
        return false;
      }
    }
    return true;
  });

  const navItems: Array<{ id: CollegeTab; label: string; icon: typeof Home }> = [
    { id: 'home', label: 'Home', icon: Home },
    { id: 'students', label: 'Students', icon: Users },
    { id: 'reports', label: 'Reports', icon: BarChart3 },
    { id: 'profile', label: 'Profile', icon: Building2 },
  ];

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

        <nav className="flex-1 p-4 space-y-1" aria-label="College navigation">
          {navItems.map((item) => {
            const Icon = item.icon;
            const active = activeTab === item.id;
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => setActiveTab(item.id)}
                className={`w-full min-h-[44px] flex items-center gap-3 px-4 rounded-xl text-sm font-semibold transition-colors cursor-pointer whitespace-nowrap ${
                  active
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
            <p className="text-sm font-bold text-[#1E181A] truncate">{user.collegeName}</p>
            <p className="text-xs text-[#6D6063] truncate">{user.fullName}</p>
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
      <div className="flex-1 flex flex-col min-w-0 pb-20 lg:pb-0">
        <header className="sticky top-0 z-30 h-14 px-4 sm:px-6 lg:px-8 flex items-center justify-between gap-4 text-white lg:text-[#1E181A] lg:bg-white lg:border-b lg:border-[#E9E1DE]">
          <div
            className="lg:hidden absolute inset-0 -z-10"
            style={{ background: 'linear-gradient(180deg, #7A1A2D 0%, #74182A 100%)' }}
          />
          <div className="flex items-center gap-2.5 min-w-0">
            <VoltareWingedLogo className="w-6 h-5 lg:hidden shrink-0" lightOnMaroon />
            <span className="font-serif-brand lg:font-sans text-xl lg:text-base font-bold tracking-[0.1em] lg:tracking-normal truncate">
              {activeTab === 'home'
                ? 'College Placement Portal'
                : activeTab === 'students'
                  ? `Student Roster (${students.length})`
                  : activeTab === 'reports'
                    ? 'Placement Reports'
                    : 'Institution Profile'}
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
              className="relative min-w-[44px] min-h-[44px] flex items-center justify-center rounded-xl hover:bg-white/10 lg:hover:bg-[#F8F4F0] cursor-pointer"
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

        <main className="flex-1 px-4 sm:px-6 lg:px-8 py-6 max-w-6xl w-full mx-auto">
          {loading || !dashboard ? (
            <div className="space-y-4">
              <div className="h-36 rounded-2xl bg-white border border-[#E9E1DE] animate-pulse" />
              <div className="h-48 rounded-2xl bg-white border border-[#E9E1DE] animate-pulse" />
            </div>
          ) : activeTab === 'home' ? (
            <div className="space-y-7">
              <div>
                <h1 className="text-2xl sm:text-3xl font-extrabold text-[#1E181A]">
                  {dashboard.college.institutionName}
                </h1>
                <p className="text-sm text-[#6D6063] mt-1">
                  Manage campus recruitment drives, student eligibility, and verified placement outcomes.
                </p>
              </div>

              {/* Campus Drive Hero */}
              <div
                className="rounded-2xl p-6 sm:p-8 flex flex-col sm:flex-row sm:items-center justify-between gap-5 border border-[#74182A]/10"
                style={{
                  background: 'linear-gradient(110deg, #F5E6E1 0%, #ECDAD4 55%, #E3C9C2 100%)',
                }}
              >
                <div>
                  <p className="font-serif-brand italic text-base text-[#74182A] font-semibold">
                    Campus Recruitment Cycle
                  </p>
                  <h2 className="text-2xl font-extrabold text-[#2B1218] mt-1">
                    Campus Drive 2026–27
                  </h2>
                  <p className="text-sm text-[#573A42] mt-1.5">
                    {dashboard.summary.activeDrives} active drive open for CSE, IT, and ECE graduating cohorts.
                  </p>
                </div>
                <button
                  type="button"
                  onClick={() => setShowDrivesModal(true)}
                  className="h-11 px-6 rounded-full bg-[#74182A] hover:bg-[#5A1120] text-white text-sm font-bold inline-flex items-center justify-center gap-2 shrink-0 cursor-pointer whitespace-nowrap"
                >
                  <span>View All Drives</span>
                  <ChevronRight className="w-4 h-4" />
                </button>
              </div>

              {/* Statistics Grid */}
              <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
                {[
                  { label: 'Registered Students', value: dashboard.summary.registeredStudents },
                  { label: 'Students Selected', value: dashboard.summary.selectedStudents },
                  { label: 'Active Drives', value: dashboard.summary.activeDrives },
                  {
                    label: 'Placement Rate',
                    value: `${dashboard.summary.overallPlacementPercentage}%`,
                  },
                ].map((stat) => (
                  <div
                    key={stat.label}
                    className="bg-white rounded-2xl border border-[#E9E1DE] p-5"
                  >
                    <p className="text-xs text-[#6D6063]">{stat.label}</p>
                    <p className="text-2xl font-extrabold text-[#1E181A] mt-1.5 tabular-nums">
                      {stat.value}
                    </p>
                  </div>
                ))}
              </div>

              {/* Active Campus Drives List */}
              <section className="space-y-3">
                <div className="flex items-center justify-between">
                  <h2 className="text-lg font-extrabold text-[#1E181A]">Scheduled Campus Drives</h2>
                  <button
                    type="button"
                    onClick={() => setActiveTab('reports')}
                    className="text-xs font-bold text-[#74182A] hover:underline cursor-pointer"
                  >
                    Placement Reports →
                  </button>
                </div>
                <div className="bg-white rounded-2xl border border-[#E9E1DE] divide-y divide-[#F0E8E5]">
                  {dashboard.drives.map((drive) => (
                    <div
                      key={drive.driveId}
                      className="p-5 flex flex-col sm:flex-row sm:items-center justify-between gap-3"
                    >
                      <div className="space-y-1">
                        <div className="flex items-center gap-3 text-xs text-[#6D6063]">
                          <span className="font-semibold text-[#74182A]">{drive.companyPartner}</span>
                          <span>·</span>
                          <span className="tabular-nums">Drive Date: {formatShortDate(drive.driveDate)}</span>
                        </div>
                        <h3 className="text-base font-bold text-[#1E181A]">{drive.driveTitle}</h3>
                        <p className="text-xs text-[#6D6063]">{drive.description}</p>
                        <p className="text-[11px] text-[#988A8D] tabular-nums">
                          Eligible: {drive.eligibleDepartments.join(', ')} · {drive.registeredCount} registered
                        </p>
                      </div>
                      <div className="shrink-0">
                        <StatusReadout status={drive.driveStatus} />
                      </div>
                    </div>
                  ))}
                </div>
              </section>
            </div>
          ) : activeTab === 'students' ? (
            /* COLLEGE STUDENTS ROSTER */
            <div className="space-y-5">
              <div className="bg-white rounded-2xl border border-[#E9E1DE] p-4 flex flex-col sm:flex-row gap-3">
                <div className="relative flex-1">
                  <Search className="w-4 h-4 text-[#988A8D] absolute left-3.5 top-1/2 -translate-y-1/2" />
                  <input
                    type="search"
                    value={studentQuery}
                    onChange={(e) => setStudentQuery(e.target.value)}
                    placeholder="Search student name, email, or placed company..."
                    className="w-full h-11 pl-10 pr-4 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                  />
                </div>
                <select
                  aria-label="Filter by department"
                  value={deptFilter}
                  onChange={(e) => setDeptFilter(e.target.value)}
                  className="h-11 px-3 text-xs font-semibold bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl"
                >
                  <option value="">All Departments</option>
                  {departments.map((d) => (
                    <option key={d} value={d}>
                      {d}
                    </option>
                  ))}
                </select>
                <select
                  aria-label="Filter by placement status"
                  value={statusFilter}
                  onChange={(e) => setStatusFilter(e.target.value)}
                  className="h-11 px-3 text-xs font-semibold bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl"
                >
                  <option value="">All Statuses</option>
                  <option value="Placed">Placed</option>
                  <option value="Shortlisted">Shortlisted</option>
                  <option value="Applied">Applied</option>
                </select>
              </div>

              <div className="bg-white rounded-2xl border border-[#E9E1DE] overflow-x-auto">
                <table className="w-full text-left border-collapse">
                  <thead>
                    <tr className="border-b border-[#E9E1DE] text-[11px] font-semibold text-[#6D6063]">
                      <th className="py-3.5 px-5">Student</th>
                      <th className="py-3.5 px-4">Department</th>
                      <th className="py-3.5 px-4 text-right">CGPA</th>
                      <th className="py-3.5 px-4 text-right">Applications</th>
                      <th className="py-3.5 px-5 text-right">Status</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-[#F0E8E5] text-sm">
                    {filteredStudents.map((s) => (
                      <tr
                        key={s.studentId}
                        onClick={() => setSelectedStudent(s)}
                        className="hover:bg-[#FBF9F7] cursor-pointer transition-colors"
                      >
                        <td className="py-3.5 px-5">
                          <p className="font-bold text-[#1E181A]">{s.fullName}</p>
                          <p className="text-xs text-[#6D6063]">{s.email}</p>
                        </td>
                        <td className="py-3.5 px-4 text-xs text-[#6D6063]">
                          {s.department} · {s.graduationYear}
                        </td>
                        <td className="py-3.5 px-4 text-xs font-semibold text-right tabular-nums">
                          {s.cgpa}
                        </td>
                        <td className="py-3.5 px-4 text-xs font-semibold text-right tabular-nums">
                          {s.applicationsCount}
                        </td>
                        <td className="py-3.5 px-5 text-right">
                          <StatusReadout status={s.placementStatus} />
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
          ) : activeTab === 'reports' ? (
            /* COLLEGE PLACEMENT REPORTS */
            <div className="space-y-6">
              <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                <div>
                  <h1 className="text-2xl font-extrabold text-[#1E181A]">Placement Conversion Reports</h1>
                  <p className="text-xs text-[#6D6063] mt-0.5">
                    Deduplicated department-wise student conversion for {dashboard.college.institutionName}
                  </p>
                </div>
                <button
                  type="button"
                  onClick={exportPlacementCsv}
                  className="h-10 px-5 rounded-full bg-[#74182A] hover:bg-[#5A1120] text-white text-xs font-bold inline-flex items-center gap-2 self-start sm:self-auto cursor-pointer whitespace-nowrap"
                >
                  <Download className="w-3.5 h-3.5" />
                  <span>Download CSV</span>
                </button>
              </div>

              <div className="bg-white rounded-2xl border border-[#E9E1DE] p-6 space-y-5">
                <h2 className="text-base font-extrabold text-[#1E181A]">By Department</h2>
                <div className="space-y-4">
                  {dashboard.departmentStats.map((d) => (
                    <div key={d.department} className="space-y-1.5">
                      <div className="flex items-center justify-between text-xs">
                        <span className="font-bold text-[#1E181A]">
                          {d.department}{' '}
                          <span className="font-normal text-[#6D6063] tabular-nums">
                            ({d.selectedStudents} placed of {d.registeredStudents} registered · {d.shortlistedStudents} shortlisted)
                          </span>
                        </span>
                        <span className="font-extrabold text-[#74182A] tabular-nums">
                          {d.placementPercentage}%
                        </span>
                      </div>
                      <div className="h-2.5 w-full bg-[#F3E7E9] rounded-full overflow-hidden">
                        <div
                          className="h-full bg-[#74182A] rounded-full transition-all"
                          style={{ width: `${Math.min(100, d.placementPercentage)}%` }}
                        />
                      </div>
                    </div>
                  ))}
                </div>
              </div>
            </div>
          ) : (
            /* INSTITUTION PROFILE */
            <div className="max-w-2xl bg-white rounded-2xl border border-[#E9E1DE] p-6 sm:p-8 space-y-5">
              <div className="flex items-start justify-between gap-4">
                <div>
                  <h1 className="text-xl font-extrabold text-[#1E181A]">
                    {dashboard.college.institutionName}
                  </h1>
                  <p className="text-xs text-[#6D6063] mt-1">{dashboard.college.officialEmail}</p>
                </div>
                <StatusReadout status="Verified" />
              </div>

              <div className="border-t border-[#F0E8E5] pt-4 space-y-3 text-sm">
                <div>
                  <p className="text-xs text-[#988A8D]">Authorized Representative</p>
                  <p className="font-semibold text-[#1E181A]">
                    {dashboard.college.representativeName} · {dashboard.college.representativeDesignation}
                  </p>
                </div>
                <div>
                  <p className="text-xs text-[#988A8D]">Campus Address</p>
                  <p className="font-medium text-[#1E181A]">{dashboard.college.institutionAddress}</p>
                </div>
              </div>

              <div className="pt-4 border-t border-[#F0E8E5]">
                <button
                  type="button"
                  onClick={onLogout}
                  className="h-10 px-5 rounded-full border border-[#A61C2E]/30 text-[#A61C2E] text-xs font-bold cursor-pointer"
                >
                  Sign Out
                </button>
              </div>
            </div>
          )}
        </main>
      </div>

      {/* Mobile 4-Tab Bottom Navigation */}
      <nav
        aria-label="Mobile college navigation"
        className="lg:hidden fixed bottom-0 left-0 right-0 z-40 h-16 bg-white/95 backdrop-blur-md border-t border-[#E9E1DE] grid grid-cols-4 items-center"
      >
        {navItems.map((item) => {
          const Icon = item.icon;
          const active = activeTab === item.id;
          return (
            <button
              key={item.id}
              type="button"
              onClick={() => setActiveTab(item.id)}
              className={`min-h-[48px] flex flex-col items-center justify-center gap-1 text-[11px] font-semibold ${
                active ? 'text-[#74182A]' : 'text-[#988A8D]'
              }`}
            >
              <Icon className="w-5 h-5" />
              <span>{item.label}</span>
            </button>
          );
        })}
      </nav>

      {/* Student Detail Modal */}
      {selectedStudent && (
        <div
          className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/45 backdrop-blur-[2px]"
          role="dialog"
          aria-modal="true"
        >
          <div className="bg-white rounded-2xl border border-[#E9E1DE] max-w-md w-full p-6 space-y-4">
            <div className="flex items-start justify-between">
              <div>
                <h2 className="text-lg font-extrabold text-[#1E181A]">{selectedStudent.fullName}</h2>
                <p className="text-xs text-[#6D6063]">{selectedStudent.email}</p>
              </div>
              <button
                type="button"
                onClick={() => setSelectedStudent(null)}
                className="min-w-[36px] min-h-[36px] flex items-center justify-center rounded-lg text-[#6D6063]"
              >
                <X className="w-5 h-5" />
              </button>
            </div>
            <div className="border-y border-[#F0E8E5] py-3 space-y-2 text-xs">
              <div className="flex justify-between">
                <span className="text-[#6D6063]">Department</span>
                <span className="font-semibold">
                  {selectedStudent.department} (Batch {selectedStudent.graduationYear})
                </span>
              </div>
              <div className="flex justify-between">
                <span className="text-[#6D6063]">CGPA</span>
                <span className="font-semibold tabular-nums">{selectedStudent.cgpa}</span>
              </div>
              <div className="flex justify-between">
                <span className="text-[#6D6063]">Placement Status</span>
                <StatusReadout status={selectedStudent.placementStatus} />
              </div>
              {selectedStudent.placedCompany && (
                <div className="flex justify-between">
                  <span className="text-[#6D6063]">Offer Company</span>
                  <span className="font-semibold text-[#1E6B40]">{selectedStudent.placedCompany}</span>
                </div>
              )}
            </div>
            <button
              type="button"
              onClick={() => setSelectedStudent(null)}
              className="w-full h-10 rounded-full bg-[#74182A] text-white text-xs font-bold cursor-pointer"
            >
              Close
            </button>
          </div>
        </div>
      )}

      {/* Drives Modal */}
      {showDrivesModal && dashboard && (
        <div
          className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/45 backdrop-blur-[2px]"
          role="dialog"
          aria-modal="true"
        >
          <div className="bg-white rounded-2xl border border-[#E9E1DE] max-w-lg w-full max-h-[85vh] flex flex-col">
            <div className="px-6 py-4 border-b border-[#E9E1DE] flex items-center justify-between">
              <div className="flex items-center gap-2">
                <Calendar className="w-4 h-4 text-[#74182A]" />
                <h2 className="text-base font-extrabold text-[#1E181A]">Campus Recruitment Drives</h2>
              </div>
              <button
                type="button"
                onClick={() => setShowDrivesModal(false)}
                className="min-w-[36px] min-h-[36px] flex items-center justify-center rounded-lg text-[#6D6063]"
              >
                <X className="w-5 h-5" />
              </button>
            </div>
            <div className="p-6 overflow-y-auto space-y-4">
              {dashboard.drives.map((d) => (
                <div key={d.driveId} className="pb-4 border-b border-[#F0E8E5] last:border-0 last:pb-0 space-y-1.5">
                  <div className="flex items-center justify-between gap-2">
                    <h3 className="text-sm font-bold text-[#1E181A]">{d.driveTitle}</h3>
                    <StatusReadout status={d.driveStatus} />
                  </div>
                  <p className="text-xs text-[#74182A] font-semibold">{d.companyPartner}</p>
                  <p className="text-xs text-[#6D6063]">{d.description}</p>
                  <p className="text-[11px] text-[#988A8D] tabular-nums">
                    Date: {formatShortDate(d.driveDate)} · Registration closes {formatShortDate(d.registrationDeadline)}
                  </p>
                </div>
              ))}
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
