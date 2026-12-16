import React from 'react';
import { CheckCircle2, Clock, AlertCircle, XCircle, Sparkles } from 'lucide-react';

interface LogoProps {
  className?: string;
  lightOnMaroon?: boolean;
}

/** Exact Voltare winged emblem extracted from the Voltare HTML prototype */
export function VoltareWingedLogo({ className = 'w-12 h-9', lightOnMaroon = false }: LogoProps) {
  return (
    <svg
      viewBox="0 0 120 92"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      aria-hidden="true"
    >
      <path
        d="M60 72L10 14C28 22 44 35 60 54C76 35 92 22 110 14L60 72Z"
        fill={lightOnMaroon ? '#FFFFFF' : '#74182A'}
      />
      <path
        d="M60 50L31 19C42 24 51 31 60 41C69 31 78 24 89 19L60 50Z"
        fill={lightOnMaroon ? '#F4D7DC' : '#A23246'}
      />
      <path
        d="M60 84L26 42C38 49 49 59 60 73C71 59 82 49 94 42L60 84Z"
        fill={lightOnMaroon ? '#FFFFFF' : '#5A1120'}
        fillOpacity={lightOnMaroon ? 0.88 : 1}
      />
    </svg>
  );
}

/** Semantic status readout: clean typographic label paired with an accessible icon (never color alone or heavy pill) */
export function StatusReadout({ status }: { status: string }) {
  const lower = status.toLowerCase();
  let colorClass = 'text-[#74182A]';
  let Icon = Clock;

  if (lower === 'shortlisted' || lower === 'selected' || lower === 'placed' || lower === 'verified' || lower === 'active' || lower === 'success') {
    colorClass = 'text-[#1E6B40]';
    Icon = CheckCircle2;
  } else if (lower === 'under review' || lower === 'interview scheduled' || lower === 'pending' || lower === 'upcoming') {
    colorClass = 'text-[#9A6300]';
    Icon = Clock;
  } else if (lower === 'rejected' || lower === 'failed' || lower === 'closed') {
    colorClass = 'text-[#A61C2E]';
    Icon = XCircle;
  } else if (lower === 'submitted' || lower === 'applied') {
    colorClass = 'text-[#74182A]';
    Icon = Sparkles;
  } else {
    colorClass = 'text-[#6D6063]';
    Icon = AlertCircle;
  }

  return (
    <span className={`inline-flex items-center gap-1.5 text-xs font-semibold whitespace-nowrap ${colorClass}`}>
      <Icon className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
      <span>{status}</span>
    </span>
  );
}

export function formatShortDate(iso: string): string {
  if (!iso) return '—';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return iso.split('T')[0] || iso;
  return d.toLocaleDateString('en-IN', { day: '2-digit', month: 'short', year: 'numeric' });
}
