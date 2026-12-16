import React, { useEffect, useRef, useState } from 'react';
import {
  Mail,
  Lock,
  Phone,
  User,
  Building2,
  GraduationCap,
  MapPin,
  ArrowLeft,
  ShieldCheck,
  Briefcase,
  School,
  CheckCircle2,
  Copy,
  Check,
} from 'lucide-react';
import type { AuthUser } from '../types';
import { apiRequest, ApiError } from '../lib/api';
import { VoltareWingedLogo } from './VoltareBrand';
import { PWAInstallButton } from './PWAControls';

export const DEMO_ACCOUNTS = [
  {
    role: 'candidate' as const,
    key: 'candidate',
    label: 'Candidate',
    buttonLabel: 'Candidate',
    subtitle: 'Rahul Sharma · B.Tech CSE 2026',
    email: 'rahul.sharma@voltare.demo',
    password: 'Candidate@2026',
    phone: '+919840123456',
    otpCode: '123456',
    icon: Briefcase,
  },
  {
    role: 'college' as const,
    key: 'college_verified',
    label: 'College Representative (Verified)',
    buttonLabel: 'College',
    subtitle: "Dr. Meera Krishnan · St. Xavier's Institute",
    email: 'tpo@stxaviers.edu.demo',
    password: 'College@2026',
    icon: School,
  },
  {
    role: 'college' as const,
    key: 'college_pending',
    label: 'College Representative (Pending Approval)',
    buttonLabel: 'Pending College',
    subtitle: 'Prof. Arvind Deshmukh · Deccan Engineering',
    email: 'placements@deccaneng.edu.demo',
    password: 'Pending@2026',
    icon: Building2,
  },
  {
    role: 'admin' as const,
    key: 'admin',
    label: 'Voltare Admin',
    buttonLabel: 'Admin',
    subtitle: 'Ananya Iyer · Operations & Sync Console',
    email: 'admin@voltare.demo',
    password: 'Admin@2026',
    icon: ShieldCheck,
  },
];

interface AuthViewsProps {
  onAuthenticated: (token: string, user: AuthUser) => void;
}

type AuthScreenMode = 'login' | 'otp' | 'register' | 'forgot';

export function AuthViews({ onAuthenticated }: AuthViewsProps) {
  const [screen, setScreen] = useState<AuthScreenMode>('login');
  const [loginMethod, setLoginMethod] = useState<'email' | 'phone'>('email');
  const [accountType, setAccountType] = useState<'candidate' | 'college'>('candidate');

  // Login inputs
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [phone, setPhone] = useState('+919840123456');

  // OTP state
  const [otpDigits, setOtpDigits] = useState<string[]>(['', '', '', '', '', '']);
  const [otpContact, setOtpContact] = useState('');
  const [otpDemoHint, setOtpDemoHint] = useState<string | undefined>();
  const [resendTimer, setResendTimer] = useState(45);
  const otpRefs = useRef<Array<HTMLInputElement | null>>([]);

  // Registration inputs
  const [regName, setRegName] = useState('');
  const [regEmail, setRegEmail] = useState('');
  const [regPassword, setRegPassword] = useState('');
  const [regPhone, setRegPhone] = useState('');
  const [regCollegeName, setRegCollegeName] = useState('');
  const [regDept, setRegDept] = useState('');
  const [regGradYear, setRegGradYear] = useState('2026');
  const [regDesignation, setRegDesignation] = useState('');
  const [regAddress, setRegAddress] = useState('');

  // Forgot password state
  const [forgotEmail, setForgotEmail] = useState('');
  const [forgotSent, setForgotSent] = useState(false);

  // Feedback
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [copiedRole, setCopiedRole] = useState<string | null>(null);

  useEffect(() => {
    if (screen !== 'otp' || resendTimer <= 0) return;
    const id = window.setInterval(() => setResendTimer((t) => Math.max(0, t - 1)), 1000);
    return () => window.clearInterval(id);
  }, [screen, resendTimer]);

  async function handleEmailLogin(submitEmail: string, submitPassword: string) {
    setError(null);
    setLoading(true);
    try {
      const res = await apiRequest<{ token: string; user: AuthUser }>('/auth/login', {
        method: 'POST',
        body: { email: submitEmail, password: submitPassword },
      });
      onAuthenticated(res.token, res.user);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Unable to sign in. Check credentials.');
    } finally {
      setLoading(false);
    }
  }

  async function handleSendOtp(e: React.FormEvent) {
    e.preventDefault();
    setError(null);
    setLoading(true);
    try {
      const res = await apiRequest<{ sent: boolean; maskedContact: string; demoHint?: string }>(
        '/auth/otp/send',
        { method: 'POST', body: { phone } }
      );
      setOtpContact(res.maskedContact);
      setOtpDemoHint(res.demoHint);
      setOtpDigits(['', '', '', '', '', '']);
      setResendTimer(45);
      setScreen('otp');
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Could not send OTP.');
    } finally {
      setLoading(false);
    }
  }

  async function handleVerifyOtp(e: React.FormEvent) {
    e.preventDefault();
    const code = otpDigits.join('');
    if (code.length !== 6) {
      setError('Enter the complete 6-digit verification code.');
      return;
    }
    setError(null);
    setLoading(true);
    try {
      const res = await apiRequest<{ token: string; user: AuthUser }>('/auth/otp/verify', {
        method: 'POST',
        body: { phone, code },
      });
      onAuthenticated(res.token, res.user);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Invalid or expired OTP.');
    } finally {
      setLoading(false);
    }
  }

  async function handleRegister(e: React.FormEvent) {
    e.preventDefault();
    setError(null);
    setLoading(true);
    try {
      const body =
        accountType === 'candidate'
          ? {
              accountType: 'candidate',
              fullName: regName,
              email: regEmail,
              password: regPassword,
              phone: regPhone,
              collegeName: regCollegeName,
              department: regDept,
              graduationYear: Number(regGradYear) || 2026,
            }
          : {
              accountType: 'college',
              fullName: regName,
              email: regEmail,
              password: regPassword,
              phone: regPhone,
              institutionName: regCollegeName,
              representativeDesignation: regDesignation,
              institutionAddress: regAddress,
            };
      const res = await apiRequest<{ token: string; user: AuthUser }>('/auth/register', {
        method: 'POST',
        body,
      });
      onAuthenticated(res.token, res.user);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Registration failed.');
    } finally {
      setLoading(false);
    }
  }

  function handleOtpBoxChange(index: number, value: string) {
    const clean = value.replace(/\D/g, '');
    if (clean.length > 1) {
      const next = [...otpDigits];
      for (let i = 0; i < 6; i++) next[i] = clean[i] || '';
      setOtpDigits(next);
      otpRefs.current[Math.min(clean.length, 5)]?.focus();
      return;
    }
    const next = [...otpDigits];
    next[index] = clean;
    setOtpDigits(next);
    if (clean && index < 5) otpRefs.current[index + 1]?.focus();
  }

  function handleCopyCredentials(roleKey: string, text: string) {
    navigator.clipboard?.writeText(text).catch(() => {});
    setCopiedRole(roleKey);
    window.setTimeout(() => setCopiedRole(null), 1600);
  }

  return (
    <div className="min-h-screen w-full bg-[#F8F4F0] flex flex-col lg:flex-row">
      {/* Left Editorial Brand Panel (Desktop) */}
      <aside
        className="hidden lg:flex lg:w-[44%] xl:w-[46%] flex-col justify-between p-12 text-white relative overflow-hidden"
        style={{
          background: 'radial-gradient(circle at 20% 18%, #8A1E33 0%, #74182A 55%, #530E1C 100%)',
        }}
      >
        <div className="flex items-center justify-between gap-4">
          <div className="flex items-center gap-3">
            <VoltareWingedLogo className="w-9 h-7" lightOnMaroon />
            <span className="font-serif-brand text-2xl font-bold tracking-[0.14em]">VOLTARE</span>
          </div>
          <PWAInstallButton variant="light" />
        </div>

        <div className="max-w-md space-y-6">
          <p className="font-serif-brand italic text-xl text-white/80">Talent, Elevated</p>
          <h1 className="text-4xl font-extrabold leading-[1.15] tracking-tight text-white">
            Campus recruitment, career discovery, and placement clarity in one unified platform.
          </h1>
          <p className="text-sm leading-relaxed text-white/80">
            Candidates discover live Wix CMS opportunities and track every stage from application to
            offer. Verified colleges monitor student placement outcomes across departments.
          </p>

          <div className="grid grid-cols-3 gap-6 pt-6 border-t border-white/15">
            <div>
              <p className="text-2xl font-bold tabular-nums">7</p>
              <p className="text-xs text-white/75 mt-0.5">Live Roles</p>
            </div>
            <div>
              <p className="text-2xl font-bold tabular-nums">3</p>
              <p className="text-xs text-white/75 mt-0.5">Role Portals</p>
            </div>
            <div>
              <p className="text-2xl font-bold tabular-nums">100%</p>
              <p className="text-xs text-white/75 mt-0.5">Role-Isolated</p>
            </div>
          </div>
        </div>

        <p className="text-xs text-white/65">
          Voltare Recruitment Platform · Candidate, College &amp; Admin Workspaces
        </p>
      </aside>

      {/* Right Interactive Auth + Demo Accounts Column */}
      <main className="flex-1 flex flex-col justify-center px-5 py-8 sm:px-10 lg:px-14 overflow-y-auto">
        <div className="w-full max-w-lg mx-auto">
          {/* Mobile Brand Header */}
          <div className="flex flex-col items-center text-center mb-7 lg:items-start lg:text-left">
            <div className="lg:hidden flex flex-col items-center mb-2">
              <VoltareWingedLogo className="w-16 h-12 mb-1.5" />
              <span className="font-serif-brand text-3xl font-bold tracking-[0.16em] text-[#74182A]">
                VOLTARE
              </span>
              <span className="font-serif-brand italic text-sm text-[#6D6063]">Talent, Elevated</span>
              <div className="mt-3">
                <PWAInstallButton variant="maroon" />
              </div>
            </div>
          </div>

          {error && (
            <div
              role="alert"
              className="mb-5 px-4 py-3 rounded-xl bg-[#FBE9EB] border border-[#A61C2E]/20 text-xs font-medium text-[#A61C2E]"
            >
              {error}
            </div>
          )}

          {/* LOGIN VIEW */}
          {screen === 'login' && (
            <div className="space-y-6">
              <div className="bg-white rounded-2xl border border-[#E9E1DE] p-6 sm:p-7">
                <div className="flex items-center justify-between gap-4 mb-5">
                  <div>
                    <h2 className="text-xl font-extrabold text-[#1E181A]">Sign in to Voltare</h2>
                    <p className="text-xs text-[#6D6063] mt-0.5">
                      Use email credentials, phone OTP, or a demo account below
                    </p>
                  </div>
                </div>

                {/* Method Segmented Control */}
                <div className="grid grid-cols-2 gap-1 p-1 bg-[#F8F4F0] rounded-xl border border-[#E9E1DE] mb-5">
                  <button
                    type="button"
                    onClick={() => {
                      setLoginMethod('email');
                      setError(null);
                    }}
                    className={`min-h-[40px] rounded-lg text-xs font-bold transition-colors whitespace-nowrap ${
                      loginMethod === 'email'
                        ? 'bg-[#74182A] text-white'
                        : 'text-[#6D6063] hover:text-[#1E181A]'
                    }`}
                  >
                    Email &amp; Password
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setLoginMethod('phone');
                      setError(null);
                    }}
                    className={`min-h-[40px] rounded-lg text-xs font-bold transition-colors whitespace-nowrap ${
                      loginMethod === 'phone'
                        ? 'bg-[#74182A] text-white'
                        : 'text-[#6D6063] hover:text-[#1E181A]'
                    }`}
                  >
                    Phone OTP
                  </button>
                </div>

                {loginMethod === 'email' ? (
                  <form
                    onSubmit={(e) => {
                      e.preventDefault();
                      handleEmailLogin(email, password);
                    }}
                    className="space-y-3.5"
                  >
                    <div>
                      <label htmlFor="login-email" className="block text-xs font-semibold text-[#1E181A] mb-1.5">
                        Email Address
                      </label>
                      <div className="relative">
                        <Mail className="w-4 h-4 text-[#74182A] absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none" />
                        <input
                          id="login-email"
                          type="email"
                          required
                          value={email}
                          onChange={(e) => setEmail(e.target.value)}
                          placeholder="name@institution.edu"
                          className="w-full h-11 pl-10 pr-4 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white transition-colors"
                        />
                      </div>
                    </div>

                    <div>
                      <div className="flex items-center justify-between mb-1.5">
                        <label htmlFor="login-password" className="text-xs font-semibold text-[#1E181A]">
                          Password
                        </label>
                        <button
                          type="button"
                          onClick={() => {
                            setForgotEmail(email);
                            setForgotSent(false);
                            setScreen('forgot');
                          }}
                          className="text-xs font-semibold text-[#74182A] hover:underline"
                        >
                          Forgot Password?
                        </button>
                      </div>
                      <div className="relative">
                        <Lock className="w-4 h-4 text-[#74182A] absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none" />
                        <input
                          id="login-password"
                          type="password"
                          required
                          value={password}
                          onChange={(e) => setPassword(e.target.value)}
                          placeholder="Enter your password"
                          className="w-full h-11 pl-10 pr-4 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white transition-colors"
                        />
                      </div>
                    </div>

                    <button
                      type="submit"
                      disabled={loading}
                      className="w-full h-12 mt-2 rounded-full bg-[#74182A] hover:bg-[#5A1120] disabled:opacity-60 text-white text-sm font-bold transition-colors cursor-pointer"
                    >
                      {loading ? 'Signing in...' : 'Sign In'}
                    </button>
                  </form>
                ) : (
                  <form onSubmit={handleSendOtp} className="space-y-4">
                    <div>
                      <label htmlFor="login-phone" className="block text-xs font-semibold text-[#1E181A] mb-1.5">
                        Mobile Number (with country code)
                      </label>
                      <div className="relative">
                        <Phone className="w-4 h-4 text-[#74182A] absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none" />
                        <input
                          id="login-phone"
                          type="tel"
                          required
                          value={phone}
                          onChange={(e) => setPhone(e.target.value)}
                          placeholder="+919840123456"
                          className="w-full h-11 pl-10 pr-4 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white transition-colors tabular-nums"
                        />
                      </div>
                      <p className="text-[11px] text-[#6D6063] mt-1.5">
                        Demo Candidate phone: <span className="font-semibold text-[#1E181A] tabular-nums">+919840123456</span> (OTP: <span className="font-semibold text-[#1E181A] tabular-nums">123456</span>)
                      </p>
                    </div>
                    <button
                      type="submit"
                      disabled={loading}
                      className="w-full h-12 rounded-full bg-[#74182A] hover:bg-[#5A1120] disabled:opacity-60 text-white text-sm font-bold transition-colors cursor-pointer"
                    >
                      {loading ? 'Sending OTP...' : 'Send 6-Digit OTP'}
                    </button>
                  </form>
                )}

                <div className="mt-5 pt-4 border-t border-[#F0E8E5] flex items-center justify-between text-xs">
                  <span className="text-[#6D6063]">New to Voltare?</span>
                  <div className="flex items-center gap-4">
                    <button
                      type="button"
                      onClick={() => {
                        setAccountType('candidate');
                        setError(null);
                        setScreen('register');
                      }}
                      className="font-bold text-[#74182A] hover:underline"
                    >
                      Candidate Sign Up
                    </button>
                    <button
                      type="button"
                      onClick={() => {
                        setAccountType('college');
                        setError(null);
                        setScreen('register');
                      }}
                      className="font-bold text-[#74182A] hover:underline"
                    >
                      Register College
                    </button>
                  </div>
                </div>
              </div>

              {/* Demo Accounts Quick-Access Panel */}
              <div className="bg-white rounded-2xl border border-[#E9E1DE] p-5 sm:p-6">
                <div className="mb-3.5">
                  <h3 className="text-sm font-extrabold text-[#1E181A]">Demo Mode — Instant Role Access</h3>
                  <p className="text-xs text-[#6D6063] mt-0.5">
                    Preloaded with sample jobs, students, campus drives, and applications. Tap any role to test immediately.
                  </p>
                </div>

                <div className="divide-y divide-[#F0E8E5]">
                  {DEMO_ACCOUNTS.map((acct) => {
                    const Icon = acct.icon;
                    return (
                      <div key={acct.key} className="py-3 first:pt-1 last:pb-1 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                        <div className="min-w-0">
                          <div className="flex items-center gap-2">
                            <Icon className="w-4 h-4 text-[#74182A] shrink-0" />
                            <span className="text-sm font-bold text-[#1E181A]">{acct.label}</span>
                          </div>
                          <p className="text-xs text-[#6D6063] mt-0.5">{acct.subtitle}</p>
                          <p className="text-[11px] text-[#6D6063] mt-1 font-mono break-all">
                            {acct.email} · {acct.password}
                          </p>
                        </div>

                        <div className="flex items-center gap-2 shrink-0">
                          <button
                            type="button"
                            onClick={() => handleCopyCredentials(acct.key, `${acct.email} / ${acct.password}`)}
                            aria-label={`Copy ${acct.label} credentials`}
                            className="min-h-[38px] px-2.5 rounded-lg border border-[#E9E1DE] text-[#6D6063] hover:text-[#1E181A] hover:bg-[#F8F4F0] transition-colors inline-flex items-center gap-1 text-xs font-medium cursor-pointer"
                          >
                            {copiedRole === acct.key ? (
                              <>
                                <Check className="w-3.5 h-3.5 text-[#1E6B40]" />
                                <span>Copied</span>
                              </>
                            ) : (
                              <>
                                <Copy className="w-3.5 h-3.5" />
                                <span>Copy</span>
                              </>
                            )}
                          </button>
                          <button
                            type="button"
                            disabled={loading}
                            onClick={() => {
                              setEmail(acct.email);
                              setPassword(acct.password);
                              handleEmailLogin(acct.email, acct.password);
                            }}
                            className="min-h-[38px] px-4 rounded-full bg-[#F3E7E9] hover:bg-[#74182A] text-[#74182A] hover:text-white text-xs font-bold transition-colors whitespace-nowrap cursor-pointer"
                          >
                            Enter as {acct.buttonLabel}
                          </button>
                        </div>
                      </div>
                    );
                  })}
                </div>
              </div>
            </div>
          )}

          {/* OTP VERIFICATION VIEW */}
          {screen === 'otp' && (
            <div className="bg-white rounded-2xl border border-[#E9E1DE] p-6 sm:p-8">
              <button
                type="button"
                onClick={() => {
                  setScreen('login');
                  setError(null);
                }}
                className="inline-flex items-center gap-1.5 text-xs font-semibold text-[#6D6063] hover:text-[#1E181A] mb-5"
              >
                <ArrowLeft className="w-4 h-4" />
                Back to Sign In
              </button>

              <h2 className="text-xl font-extrabold text-[#1E181A]">Verify Your Account</h2>
              <p className="text-xs text-[#6D6063] mt-1">
                Enter the 6-digit verification code sent to{' '}
                <span className="font-semibold text-[#1E181A] tabular-nums">{otpContact}</span>
              </p>
              {otpDemoHint && (
                <p className="text-xs font-semibold text-[#74182A] mt-2">{otpDemoHint}</p>
              )}

              <form onSubmit={handleVerifyOtp} className="mt-6 space-y-6">
                <div className="grid grid-cols-6 gap-2.5">
                  {otpDigits.map((digit, idx) => (
                    <input
                      key={idx}
                      ref={(el) => {
                        otpRefs.current[idx] = el;
                      }}
                      type="text"
                      inputMode="numeric"
                      maxLength={6}
                      value={digit}
                      onChange={(e) => handleOtpBoxChange(idx, e.target.value)}
                      onKeyDown={(e) => {
                        if (e.key === 'Backspace' && !digit && idx > 0) {
                          otpRefs.current[idx - 1]?.focus();
                        }
                      }}
                      aria-label={`OTP digit ${idx + 1}`}
                      className="h-13 text-center text-xl font-extrabold text-[#74182A] bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white tabular-nums"
                    />
                  ))}
                </div>

                <div className="flex items-center justify-between text-xs">
                  <button
                    type="button"
                    onClick={() => setOtpDigits(['1', '2', '3', '4', '5', '6'])}
                    className="font-semibold text-[#74182A] hover:underline"
                  >
                    Fill Demo Code (123456)
                  </button>
                  <span className="text-[#6D6063] tabular-nums">
                    {resendTimer > 0
                      ? `Resend in 00:${String(resendTimer).padStart(2, '0')}`
                      : 'Code ready to resend'}
                  </span>
                </div>

                <button
                  type="submit"
                  disabled={loading}
                  className="w-full h-12 rounded-full bg-[#74182A] hover:bg-[#5A1120] text-white text-sm font-bold transition-colors cursor-pointer"
                >
                  {loading ? 'Verifying...' : 'Verify & Continue'}
                </button>
              </form>
            </div>
          )}

          {/* REGISTRATION VIEW */}
          {screen === 'register' && (
            <div className="bg-white rounded-2xl border border-[#E9E1DE] p-6 sm:p-7">
              <button
                type="button"
                onClick={() => {
                  setScreen('login');
                  setError(null);
                }}
                className="inline-flex items-center gap-1.5 text-xs font-semibold text-[#6D6063] hover:text-[#1E181A] mb-4"
              >
                <ArrowLeft className="w-4 h-4" />
                Back to Sign In
              </button>

              <h2 className="text-xl font-extrabold text-[#1E181A]">
                {accountType === 'candidate' ? 'Candidate Registration' : 'Register Institution'}
              </h2>
              <p className="text-xs text-[#6D6063] mt-1 mb-5">
                {accountType === 'candidate'
                  ? 'Create your Voltare profile to browse and apply to live roles.'
                  : 'Institution accounts require Voltare admin verification before accessing student records.'}
              </p>

              <div className="grid grid-cols-2 gap-1 p-1 bg-[#F8F4F0] rounded-xl border border-[#E9E1DE] mb-5">
                <button
                  type="button"
                  onClick={() => setAccountType('candidate')}
                  className={`min-h-[38px] rounded-lg text-xs font-bold transition-colors ${
                    accountType === 'candidate' ? 'bg-[#74182A] text-white' : 'text-[#6D6063]'
                  }`}
                >
                  Candidate
                </button>
                <button
                  type="button"
                  onClick={() => setAccountType('college')}
                  className={`min-h-[38px] rounded-lg text-xs font-bold transition-colors ${
                    accountType === 'college' ? 'bg-[#74182A] text-white' : 'text-[#6D6063]'
                  }`}
                >
                  College / TPO
                </button>
              </div>

              <form onSubmit={handleRegister} className="space-y-3">
                <div className="relative">
                  <User className="w-4 h-4 text-[#74182A] absolute left-3.5 top-1/2 -translate-y-1/2" />
                  <input
                    type="text"
                    required
                    value={regName}
                    onChange={(e) => setRegName(e.target.value)}
                    placeholder={accountType === 'candidate' ? 'Full Name' : 'Authorized Representative Name'}
                    className="w-full h-11 pl-10 pr-4 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                  />
                </div>

                <div className="relative">
                  <Mail className="w-4 h-4 text-[#74182A] absolute left-3.5 top-1/2 -translate-y-1/2" />
                  <input
                    type="email"
                    required
                    value={regEmail}
                    onChange={(e) => setRegEmail(e.target.value)}
                    placeholder={accountType === 'candidate' ? 'Email Address' : 'Official Institution Email'}
                    className="w-full h-11 pl-10 pr-4 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                  />
                </div>

                <div className="relative">
                  <Lock className="w-4 h-4 text-[#74182A] absolute left-3.5 top-1/2 -translate-y-1/2" />
                  <input
                    type="password"
                    required
                    minLength={6}
                    value={regPassword}
                    onChange={(e) => setRegPassword(e.target.value)}
                    placeholder="Password (min 6 characters)"
                    className="w-full h-11 pl-10 pr-4 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                  />
                </div>

                <div className="relative">
                  <Phone className="w-4 h-4 text-[#74182A] absolute left-3.5 top-1/2 -translate-y-1/2" />
                  <input
                    type="tel"
                    required
                    value={regPhone}
                    onChange={(e) => setRegPhone(e.target.value)}
                    placeholder="Phone Number"
                    className="w-full h-11 pl-10 pr-4 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                  />
                </div>

                <div className="relative">
                  <Building2 className="w-4 h-4 text-[#74182A] absolute left-3.5 top-1/2 -translate-y-1/2" />
                  <input
                    type="text"
                    required
                    value={regCollegeName}
                    onChange={(e) => setRegCollegeName(e.target.value)}
                    placeholder={accountType === 'candidate' ? 'College / University Name' : 'Institution Name'}
                    className="w-full h-11 pl-10 pr-4 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                  />
                </div>

                {accountType === 'candidate' ? (
                  <div className="grid grid-cols-2 gap-3">
                    <div className="relative">
                      <GraduationCap className="w-4 h-4 text-[#74182A] absolute left-3.5 top-1/2 -translate-y-1/2" />
                      <input
                        type="text"
                        required
                        value={regDept}
                        onChange={(e) => setRegDept(e.target.value)}
                        placeholder="Department (e.g. CSE)"
                        className="w-full h-11 pl-10 pr-3 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                      />
                    </div>
                    <input
                      type="number"
                      min={1990}
                      max={2035}
                      value={regGradYear}
                      onChange={(e) => setRegGradYear(e.target.value)}
                      placeholder="Grad Year"
                      className="w-full h-11 px-4 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white tabular-nums"
                    />
                  </div>
                ) : (
                  <>
                    <input
                      type="text"
                      required
                      value={regDesignation}
                      onChange={(e) => setRegDesignation(e.target.value)}
                      placeholder="Representative Designation (e.g. Placement Officer)"
                      className="w-full h-11 px-4 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                    />
                    <div className="relative">
                      <MapPin className="w-4 h-4 text-[#74182A] absolute left-3.5 top-1/2 -translate-y-1/2" />
                      <input
                        type="text"
                        required
                        value={regAddress}
                        onChange={(e) => setRegAddress(e.target.value)}
                        placeholder="Institution Campus Address"
                        className="w-full h-11 pl-10 pr-4 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                      />
                    </div>
                  </>
                )}

                <button
                  type="submit"
                  disabled={loading}
                  className="w-full h-12 mt-2 rounded-full bg-[#74182A] hover:bg-[#5A1120] text-white text-sm font-bold transition-colors cursor-pointer"
                >
                  {loading
                    ? 'Creating account...'
                    : accountType === 'candidate'
                      ? 'Complete Registration'
                      : 'Submit for Admin Verification'}
                </button>
              </form>
            </div>
          )}

          {/* FORGOT PASSWORD VIEW */}
          {screen === 'forgot' && (
            <div className="bg-white rounded-2xl border border-[#E9E1DE] p-6 sm:p-7">
              <button
                type="button"
                onClick={() => setScreen('login')}
                className="inline-flex items-center gap-1.5 text-xs font-semibold text-[#6D6063] hover:text-[#1E181A] mb-4"
              >
                <ArrowLeft className="w-4 h-4" />
                Back to Sign In
              </button>
              <h2 className="text-xl font-extrabold text-[#1E181A]">Reset Password</h2>
              <p className="text-xs text-[#6D6063] mt-1 mb-5">
                Enter your registered email address and we will send password recovery instructions.
              </p>

              {forgotSent ? (
                <div className="py-4 text-center space-y-3">
                  <CheckCircle2 className="w-10 h-10 text-[#1E6B40] mx-auto" />
                  <p className="text-sm font-bold text-[#1E181A]">Recovery link queued</p>
                  <p className="text-xs text-[#6D6063]">
                    If an account exists for <span className="font-semibold">{forgotEmail}</span>, a reset link will arrive shortly.
                  </p>
                  <button
                    type="button"
                    onClick={() => setScreen('login')}
                    className="w-full h-11 rounded-full bg-[#74182A] text-white text-sm font-bold"
                  >
                    Return to Sign In
                  </button>
                </div>
              ) : (
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    setForgotSent(true);
                  }}
                  className="space-y-4"
                >
                  <input
                    type="email"
                    required
                    value={forgotEmail}
                    onChange={(e) => setForgotEmail(e.target.value)}
                    placeholder="Email Address"
                    className="w-full h-11 px-4 text-sm bg-[#FBF9F7] border border-[#E9E1DE] rounded-xl focus:outline-none focus:border-[#74182A] focus:bg-white"
                  />
                  <button
                    type="submit"
                    className="w-full h-12 rounded-full bg-[#74182A] hover:bg-[#5A1120] text-white text-sm font-bold"
                  >
                    Send Reset Link
                  </button>
                </form>
              )}
            </div>
          )}
        </div>
      </main>
    </div>
  );
}
