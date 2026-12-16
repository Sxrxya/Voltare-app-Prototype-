import 'dotenv/config';
import crypto from 'node:crypto';
import http from 'node:http';
import path from 'node:path';
import express, { Request, Response, NextFunction } from 'express';
import { createServer as createViteServer } from 'vite';
import type {
  ApplicationRecord,
  ApplicationStatus,
  AuthUser,
  CampusDrive,
  CollegeOrgRecord,
  JobRecord,
  NotificationItem,
  ResumeMetadata,
  StudentRecord,
  SyncLogEvent,
  UserRole,
} from './src/types';

// ---------------------------------------------------------------------------
// Security & Environment Configuration
// ---------------------------------------------------------------------------
const PORT = Number(process.env.PORT ?? 3000);
const SESSION_SECRET = process.env.SESSION_SECRET || crypto.randomBytes(32).toString('hex');
const WIX_API_KEY = process.env.WIX_API_KEY || '';
const WIX_SITE_ID = process.env.WIX_SITE_ID || '';
const WIX_ACCOUNT_ID = process.env.WIX_ACCOUNT_ID || '';
const WIX_JOBS_COLLECTION = process.env.WIX_JOBS_COLLECTION || 'Jobswebsite';
const TEABLE_ENABLED = process.env.TEABLE_ENABLED === 'true';
const TEABLE_BASE_URL = process.env.TEABLE_BASE_URL || 'https://app.teable.io';
const TEABLE_API_TOKEN = process.env.TEABLE_API_TOKEN || '';
const ALLOWED_APPLY_DOMAINS = (
  process.env.ALLOWED_APPLY_DOMAINS || 'forms.fillout.com,voltare.in,www.voltare.in'
)
  .split(',')
  .map((d) => d.trim().toLowerCase())
  .filter(Boolean);

const APPLICATION_STATUSES: ApplicationStatus[] = [
  'Submitted',
  'Under Review',
  'Shortlisted',
  'Interview Scheduled',
  'Selected',
  'Rejected',
];

function hashPassword(password: string, salt = crypto.randomBytes(16).toString('hex')): string {
  const derived = crypto.scryptSync(password, salt, 64).toString('hex');
  return `${salt}:${derived}`;
}

function verifyPassword(password: string, storedHash: string): boolean {
  const [salt, keyHex] = storedHash.split(':');
  if (!salt || !keyHex) return false;
  const derived = crypto.scryptSync(password, salt, 64);
  const keyBuf = Buffer.from(keyHex, 'hex');
  if (derived.length !== keyBuf.length) return false;
  return crypto.timingSafeEqual(derived, keyBuf);
}

interface TokenPayload {
  uid: string;
  role: UserRole;
  exp: number;
}

function signSessionToken(uid: string, role: UserRole): string {
  const payload: TokenPayload = {
    uid,
    role,
    exp: Date.now() + 1000 * 60 * 60 * 12, // 12 hours
  };
  const encoded = Buffer.from(JSON.stringify(payload), 'utf8').toString('base64url');
  const sig = crypto.createHmac('sha256', SESSION_SECRET).update(encoded).digest('base64url');
  return `${encoded}.${sig}`;
}

function verifySessionToken(token: string): TokenPayload | null {
  const parts = token.split('.');
  if (parts.length !== 2) return null;
  const [encoded, sig] = parts;
  const expected = crypto.createHmac('sha256', SESSION_SECRET).update(encoded).digest('base64url');
  const sigBuf = Buffer.from(sig);
  const expectedBuf = Buffer.from(expected);
  if (sigBuf.length !== expectedBuf.length || !crypto.timingSafeEqual(sigBuf, expectedBuf)) {
    return null;
  }
  try {
    const parsed = JSON.parse(Buffer.from(encoded, 'base64url').toString('utf8')) as TokenPayload;
    if (!parsed.uid || !parsed.role || parsed.exp < Date.now()) return null;
    return parsed;
  } catch {
    return null;
  }
}

function isSafeHttpsUrl(raw: string, allowlist?: string[]): boolean {
  if (!raw.trim()) return false;
  try {
    const parsed = new URL(raw.trim());
    if (parsed.protocol !== 'https:') return false;
    if (!allowlist || allowlist.length === 0) return true;
    const host = parsed.hostname.toLowerCase();
    return allowlist.some((domain) => host === domain || host.endsWith(`.${domain}`));
  } catch {
    return false;
  }
}

function stripHtmlTags(raw: unknown): string {
  if (typeof raw !== 'string') return '';
  return raw
    .replace(/<script[\s\S]*?<\/script>/gi, '')
    .replace(/<style[\s\S]*?<\/style>/gi, '')
    .replace(/<[^>]+>/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

// ---------------------------------------------------------------------------
// In-Memory Authoritative Store (Demo + Live Runtime Persistence)
// ---------------------------------------------------------------------------
interface StoredUser extends AuthUser {
  passwordHash: string;
}

interface StoredResume extends ResumeMetadata {
  contentBase64: string;
}

const collegesStore: CollegeOrgRecord[] = [
  {
    collegeId: 'col_stxaviers',
    institutionName: "St. Xavier's Institute of Technology",
    officialEmail: 'tpo@stxaviers.edu.demo',
    contactNumber: '+91 44 2817 4400',
    representativeName: 'Dr. Meera Krishnan',
    representativeDesignation: 'Dean — Training & Placement',
    institutionAddress: '14 Cathedral Road, Gopalapuram, Chennai, Tamil Nadu 600086',
    verificationStatus: 'verified',
    createdAt: '2026-01-12T09:00:00.000Z',
  },
  {
    collegeId: 'col_veltech',
    institutionName: 'Deccan College of Engineering & Design',
    officialEmail: 'placements@deccaneng.edu.demo',
    contactNumber: '+91 40 2341 9920',
    representativeName: 'Prof. Arvind Deshmukh',
    representativeDesignation: 'Placement Officer',
    institutionAddress: 'Banjara Hills Road No. 12, Hyderabad, Telangana 500034',
    verificationStatus: 'pending',
    createdAt: '2026-12-08T11:30:00.000Z',
  },
];

const adminPasswordInitial = process.env.ADMIN_PASSCODE || 'Admin@2026';

const usersStore: StoredUser[] = [
  {
    id: 'usr_cand_rahul',
    email: 'rahul.sharma@voltare.demo',
    phone: '+919840123456',
    role: 'candidate',
    fullName: 'Rahul Sharma',
    collegeId: 'col_stxaviers',
    collegeName: "St. Xavier's Institute of Technology",
    department: 'Computer Science (CSE)',
    graduationYear: 2026,
    linkedinUrl: 'https://linkedin.com/in/rahul-sharma-voltare',
    resumeId: 'res_rahul_default',
    resumeName: 'Rahul_Sharma_SWE_2026.pdf',
    passwordHash: hashPassword('Candidate@2026'),
  },
  {
    id: 'usr_col_meera',
    email: 'tpo@stxaviers.edu.demo',
    phone: '+914428174400',
    role: 'college',
    fullName: 'Dr. Meera Krishnan',
    collegeId: 'col_stxaviers',
    collegeName: "St. Xavier's Institute of Technology",
    collegeVerified: true,
    passwordHash: hashPassword('College@2026'),
  },
  {
    id: 'usr_col_pending',
    email: 'placements@deccaneng.edu.demo',
    phone: '+914023419920',
    role: 'college',
    fullName: 'Prof. Arvind Deshmukh',
    collegeId: 'col_veltech',
    collegeName: 'Deccan College of Engineering & Design',
    collegeVerified: false,
    passwordHash: hashPassword('Pending@2026'),
  },
  {
    id: 'usr_admin_voltare',
    email: 'admin@voltare.demo',
    phone: '+919800000001',
    role: 'admin',
    fullName: 'Ananya Iyer',
    passwordHash: hashPassword(adminPasswordInitial),
  },
];

const resumesStore = new Map<string, StoredResume>([
  [
    'res_rahul_default',
    {
      resumeId: 'res_rahul_default',
      ownerId: 'usr_cand_rahul',
      fileName: 'Rahul_Sharma_SWE_2026.pdf',
      mimeType: 'application/pdf',
      sizeBytes: 248320,
      uploadedAt: '2026-12-01T10:15:00.000Z',
      contentBase64: Buffer.from(
        '%PDF-1.4\n1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n% Voltare Demo Resume — Rahul Sharma (CSE 2026)\n%%EOF',
        'utf8'
      ).toString('base64'),
    },
  ],
]);

const seedJobsCatalog: JobRecord[] = [
  {
    wixRecordId: 'wix_job_101',
    jobId: 'VOL-2026-101',
    jobTitle: 'Software Development Engineer — Full Stack',
    companyName: 'Aurelia FinTech Systems',
    domain: 'Engineering',
    location: 'Chennai',
    jobType: 'Full-time',
    compensation: '₹10 – ₹14 LPA',
    experience: '0–2 Years (2025/2026 Graduates)',
    summary:
      'Build resilient banking APIs and responsive customer applications powering cross-border treasury settlements.',
    sections: [
      {
        heading: 'Role Overview',
        paragraphs: [
          'As a Full Stack Software Engineer at Aurelia FinTech Systems, you will partner directly with product architects to ship low-latency payment workflows and real-time analytics dashboards.',
        ],
      },
      {
        heading: 'Key Responsibilities',
        bullets: [
          'Design and maintain TypeScript/Node.js REST services with strict input validation and observability.',
          'Build accessible, mobile-first React interfaces with predictable state transitions.',
          'Write automated integration tests and participate in peer architecture reviews.',
        ],
      },
      {
        heading: 'Eligibility & Skills',
        bullets: [
          'B.E. / B.Tech in CSE, IT, or related discipline (2025 or 2026 batch).',
          'Strong grasp of TypeScript, SQL/NoSQL modeling, Git workflows, and HTTP security fundamentals.',
        ],
      },
    ],
    applyLink: 'https://forms.fillout.com/t/voltare-sde-101',
    isApplyLinkValid: true,
    isOpen: true,
    closingDate: '2027-01-20',
    postedAt: '2026-12-10T08:00:00.000Z',
    source: 'seed_catalog',
  },
  {
    wixRecordId: 'wix_job_102',
    jobId: 'VOL-2026-102',
    jobTitle: 'Product Design Associate (UI/UX)',
    companyName: 'Kora Mobility Studio',
    domain: 'Design',
    location: 'Bengaluru',
    jobType: 'Full-time',
    compensation: '₹8.5 – ₹11 LPA',
    experience: '0–1 Years',
    summary:
      'Craft intuitive EV fleet telemetry dashboards and driver mobile experiences from research to production handoff.',
    sections: [
      {
        heading: 'What You Will Craft',
        paragraphs: [
          'You will own component libraries, usability testing sessions, and high-contrast outdoor-legible mobile interfaces for electric commercial fleets across South India.',
        ],
      },
      {
        heading: 'Requirements',
        bullets: [
          'Portfolio demonstrating end-to-end UX case studies, typography discipline, and interactive Figma prototypes.',
          'Familiarity with WCAG AA accessibility standards and responsive web/mobile layouts.',
        ],
      },
    ],
    applyLink: '',
    isApplyLinkValid: false,
    isOpen: true,
    closingDate: '2027-01-28',
    postedAt: '2026-12-11T09:30:00.000Z',
    source: 'seed_catalog',
  },
  {
    wixRecordId: 'wix_job_103',
    jobId: 'VOL-2026-103',
    jobTitle: 'Data & Decision Analyst',
    companyName: 'Meridian Health Analytics',
    domain: 'Data & Analytics',
    location: 'Hyderabad',
    jobType: 'Full-time',
    compensation: '₹9 – ₹12 LPA',
    experience: 'Freshers & 1 Year',
    summary:
      'Transform clinical operations datasets into executive forecasting models and automated hospital throughput reports.',
    sections: [
      {
        heading: 'Core Impact',
        bullets: [
          'Build clean SQL transformation pipelines and reproducible Python notebooks.',
          'Partner with hospital leadership to analyze patient wait-time bottlenecks and resource utilization.',
          'Present clear, non-technical narratives supported by tabular financial & operational metrics.',
        ],
      },
      {
        heading: 'Qualifications',
        bullets: [
          'Strong SQL fluency, Python (pandas/scikit-learn), and statistical reasoning.',
          'Degree in Engineering, Statistics, Mathematics, or Economics.',
        ],
      },
    ],
    applyLink: 'https://forms.fillout.com/t/voltare-data-103',
    isApplyLinkValid: true,
    isOpen: true,
    closingDate: '2027-02-05',
    postedAt: '2026-12-12T07:45:00.000Z',
    source: 'seed_catalog',
  },
  {
    wixRecordId: 'wix_job_104',
    jobId: 'VOL-2026-104',
    jobTitle: 'Cloud Infrastructure & DevOps Intern',
    companyName: 'Stratos Grid Technologies',
    domain: 'Engineering',
    location: 'Remote (India)',
    jobType: 'Internship',
    compensation: '₹35,000 / month + PPO',
    experience: 'Final Year Students',
    summary:
      'Automate containerized deployments, Terraform modules, and zero-downtime release pipelines on Google Cloud.',
    sections: [
      {
        heading: 'Internship Scope',
        bullets: [
          'Maintain Docker build pipelines and Cloud Run deployment templates.',
          'Implement structured logging, alerting thresholds, and secret rotation hygiene.',
          'High-performing interns receive pre-placement offers (PPO) within 16 weeks.',
        ],
      },
    ],
    applyLink: '',
    isApplyLinkValid: false,
    isOpen: true,
    closingDate: '2027-01-15',
    postedAt: '2026-12-13T10:00:00.000Z',
    source: 'seed_catalog',
  },
  {
    wixRecordId: 'wix_job_105',
    jobId: 'VOL-2026-105',
    jobTitle: 'Embedded Firmware Engineer',
    companyName: 'Vayu Robotics',
    domain: 'Hardware & IoT',
    location: 'Chennai',
    jobType: 'Full-time',
    compensation: '₹9.5 – ₹13 LPA',
    experience: '0–2 Years',
    summary:
      'Develop deterministic C/C++ RTOS firmware for autonomous warehouse inspection drones and sensor fusion nodes.',
    sections: [
      {
        heading: 'Technical Focus',
        bullets: [
          'Write low-level drivers over SPI, I2C, CAN, and UART interfaces on ARM Cortex-M microcontrollers.',
          'Benchmark power budgets and real-time control loops on hardware-in-the-loop rigs.',
        ],
      },
    ],
    applyLink: '',
    isApplyLinkValid: false,
    isOpen: true,
    closingDate: '2027-02-10',
    postedAt: '2026-12-13T14:20:00.000Z',
    source: 'seed_catalog',
  },
  {
    wixRecordId: 'wix_job_106',
    jobId: 'VOL-2026-106',
    jobTitle: 'Business Operations & Strategy Analyst',
    companyName: 'Veridian Supply Chain',
    domain: 'Operations',
    location: 'Mumbai',
    jobType: 'Full-time',
    compensation: '₹8 – ₹10.5 LPA',
    experience: '0–1 Years',
    summary:
      'Optimize regional cold-chain dispatch networks and vendor SLA governance across western India hubs.',
    sections: [
      {
        heading: 'What You Will Own',
        bullets: [
          'Analyze daily hub fulfillment variance and publish weekly corrective action plans.',
          'Coordinate with engineering and city operations teams to roll out route optimization SOPs.',
        ],
      },
    ],
    applyLink: '',
    isApplyLinkValid: false,
    isOpen: true,
    closingDate: '2027-01-30',
    postedAt: '2026-12-14T06:00:00.000Z',
    source: 'seed_catalog',
  },
  {
    wixRecordId: 'wix_job_107',
    jobId: 'VOL-2026-107',
    jobTitle: 'Investment & Treasury Associate',
    companyName: 'Sovereign Capital Advisory',
    domain: 'Finance',
    location: 'Mumbai',
    jobType: 'Full-time',
    compensation: '₹11 – ₹15 LPA',
    experience: '0–2 Years',
    summary:
      'Support corporate debt structuring, DCF valuation models, and institutional quarterly portfolio reviews.',
    sections: [
      {
        heading: 'Role Scope',
        bullets: [
          'Construct audited 3-statement financial models and sensitivity tables.',
          'Draft concise investment committee memos backed by verified market filings.',
        ],
      },
    ],
    applyLink: '',
    isApplyLinkValid: false,
    isOpen: true,
    closingDate: '2027-02-18',
    postedAt: '2026-12-14T11:15:00.000Z',
    source: 'seed_catalog',
  },
];

const applicationsStore: ApplicationRecord[] = [
  {
    applicationId: 'app_demo_001',
    candidateId: 'usr_cand_rahul',
    candidateName: 'Rahul Sharma',
    candidateEmail: 'rahul.sharma@voltare.demo',
    wixJobRecordId: 'wix_job_101',
    jobId: 'VOL-2026-101',
    jobTitleSnapshot: 'Software Development Engineer — Full Stack',
    companyNameSnapshot: 'Aurelia FinTech Systems',
    collegeId: 'col_stxaviers',
    resumeId: 'res_rahul_default',
    resumeName: 'Rahul_Sharma_SWE_2026.pdf',
    applicationStatus: 'Shortlisted',
    submissionSource: 'native',
    submittedAt: '2026-12-11T10:20:00.000Z',
    updatedAt: '2026-12-13T15:40:00.000Z',
  },
  {
    applicationId: 'app_demo_002',
    candidateId: 'usr_cand_rahul',
    candidateName: 'Rahul Sharma',
    candidateEmail: 'rahul.sharma@voltare.demo',
    wixJobRecordId: 'wix_job_103',
    jobId: 'VOL-2026-103',
    jobTitleSnapshot: 'Data & Decision Analyst',
    companyNameSnapshot: 'Meridian Health Analytics',
    collegeId: 'col_stxaviers',
    resumeId: 'res_rahul_default',
    resumeName: 'Rahul_Sharma_SWE_2026.pdf',
    applicationStatus: 'Under Review',
    submissionSource: 'native',
    submittedAt: '2026-12-13T09:10:00.000Z',
    updatedAt: '2026-12-14T08:05:00.000Z',
  },
];

const studentsStore: StudentRecord[] = [
  {
    studentId: 'stu_01',
    candidateId: 'usr_cand_rahul',
    collegeId: 'col_stxaviers',
    fullName: 'Rahul Sharma',
    email: 'rahul.sharma@voltare.demo',
    department: 'CSE',
    graduationYear: 2026,
    cgpa: '8.92',
    placementStatus: 'Shortlisted',
    applicationsCount: 2,
  },
  {
    studentId: 'stu_02',
    candidateId: 'cand_priya',
    collegeId: 'col_stxaviers',
    fullName: 'Priya Nair',
    email: 'priya.nair@stxaviers.edu.demo',
    department: 'CSE',
    graduationYear: 2026,
    cgpa: '9.34',
    placementStatus: 'Placed',
    applicationsCount: 3,
    placedCompany: 'Aurelia FinTech Systems',
  },
  {
    studentId: 'stu_03',
    candidateId: 'cand_karthik',
    collegeId: 'col_stxaviers',
    fullName: 'Karthik Subramanian',
    email: 'karthik.s@stxaviers.edu.demo',
    department: 'ECE',
    graduationYear: 2026,
    cgpa: '8.75',
    placementStatus: 'Placed',
    applicationsCount: 2,
    placedCompany: 'Vayu Robotics',
  },
  {
    studentId: 'stu_04',
    candidateId: 'cand_divya',
    collegeId: 'col_stxaviers',
    fullName: 'Divya Menon',
    email: 'divya.m@stxaviers.edu.demo',
    department: 'IT',
    graduationYear: 2026,
    cgpa: '9.10',
    placementStatus: 'Placed',
    applicationsCount: 4,
    placedCompany: 'Meridian Health Analytics',
  },
  {
    studentId: 'stu_05',
    candidateId: 'cand_rohan',
    collegeId: 'col_stxaviers',
    fullName: 'Rohan Kulkarni',
    email: 'rohan.k@stxaviers.edu.demo',
    department: 'CSE',
    graduationYear: 2026,
    cgpa: '8.48',
    placementStatus: 'Placed',
    applicationsCount: 3,
    placedCompany: 'Stratos Grid Technologies',
  },
  {
    studentId: 'stu_06',
    candidateId: 'cand_sneha',
    collegeId: 'col_stxaviers',
    fullName: 'Sneha Sundaram',
    email: 'sneha.s@stxaviers.edu.demo',
    department: 'ECE',
    graduationYear: 2026,
    cgpa: '8.61',
    placementStatus: 'Shortlisted',
    applicationsCount: 2,
  },
  {
    studentId: 'stu_07',
    candidateId: 'cand_aditya',
    collegeId: 'col_stxaviers',
    fullName: 'Aditya Venkatesh',
    email: 'aditya.v@stxaviers.edu.demo',
    department: 'Mechanical',
    graduationYear: 2026,
    cgpa: '8.20',
    placementStatus: 'Applied',
    applicationsCount: 1,
  },
  {
    studentId: 'stu_08',
    candidateId: 'cand_nisha',
    collegeId: 'col_stxaviers',
    fullName: 'Nisha Ramanathan',
    email: 'nisha.r@stxaviers.edu.demo',
    department: 'IT',
    graduationYear: 2026,
    cgpa: '8.85',
    placementStatus: 'Shortlisted',
    applicationsCount: 2,
  },
  {
    studentId: 'stu_09',
    candidateId: 'cand_vikram',
    collegeId: 'col_stxaviers',
    fullName: 'Vikramjit Das',
    email: 'vikram.d@stxaviers.edu.demo',
    department: 'Mechanical',
    graduationYear: 2026,
    cgpa: '8.55',
    placementStatus: 'Placed',
    applicationsCount: 2,
    placedCompany: 'Veridian Supply Chain',
  },
];

const drivesStore: CampusDrive[] = [
  {
    driveId: 'drv_2026_01',
    driveTitle: 'Voltare Winter Engineering Drive 2026',
    collegeId: 'col_stxaviers',
    companyPartner: 'Aurelia FinTech & Stratos Grid',
    eligibleDepartments: ['CSE', 'IT', 'ECE'],
    driveDate: '2027-01-12',
    registrationDeadline: '2027-01-05',
    driveStatus: 'Active',
    associatedJobIds: ['VOL-2026-101', 'VOL-2026-104'],
    registeredCount: 84,
    description:
      'On-campus technical assessment and panel interviews for 2026 graduating software and cloud engineering cohorts.',
  },
  {
    driveId: 'drv_2026_02',
    driveTitle: 'Robotics & Hardware Core Placement Day',
    collegeId: 'col_stxaviers',
    companyPartner: 'Vayu Robotics',
    eligibleDepartments: ['ECE', 'Mechanical', 'CSE'],
    driveDate: '2027-01-24',
    registrationDeadline: '2027-01-18',
    driveStatus: 'Upcoming',
    associatedJobIds: ['VOL-2026-105'],
    registeredCount: 52,
    description:
      'Core embedded firmware and mechatronics hiring drive featuring practical debugging rounds.',
  },
  {
    driveId: 'drv_2026_03',
    driveTitle: 'Analytics & Product Consulting Cohort',
    collegeId: 'col_stxaviers',
    companyPartner: 'Meridian Health & Veridian',
    eligibleDepartments: ['CSE', 'IT', 'Mechanical'],
    driveDate: '2026-11-28',
    registrationDeadline: '2026-11-20',
    driveStatus: 'Completed',
    associatedJobIds: ['VOL-2026-103', 'VOL-2026-106'],
    registeredCount: 68,
    description:
      'Completed fall hiring cycle resulting in 14 final offers across data analytics and business operations.',
  },
];

const notificationsStore: NotificationItem[] = [
  {
    id: 'notif_1',
    recipientUserId: 'usr_cand_rahul',
    type: 'STATUS_UPDATE',
    title: 'Shortlisted — Aurelia FinTech Systems',
    message: 'Your application for Software Development Engineer (VOL-2026-101) has been shortlisted.',
    relatedRoute: 'applications',
    read: false,
    createdAt: '2026-12-13T15:40:00.000Z',
  },
  {
    id: 'notif_2',
    recipientUserId: 'usr_cand_rahul',
    type: 'NEW_JOB',
    title: 'New Role in Chennai',
    message: 'Vayu Robotics posted Embedded Firmware Engineer (VOL-2026-105).',
    relatedRoute: 'jobs',
    read: false,
    createdAt: '2026-12-13T14:25:00.000Z',
  },
  {
    id: 'notif_3',
    recipientUserId: 'usr_col_meera',
    type: 'CAMPUS_DRIVE',
    title: '84 Students Registered for Winter Drive',
    message: 'Voltare Winter Engineering Drive 2026 registrations close on Jan 5, 2027.',
    relatedRoute: 'drives',
    read: false,
    createdAt: '2026-12-14T08:30:00.000Z',
  },
  {
    id: 'notif_4',
    recipientUserId: 'usr_admin_voltare',
    type: 'COLLEGE_VERIFICATION',
    title: 'Institution Approval Pending',
    message: 'Deccan College of Engineering & Design submitted verification credentials.',
    relatedRoute: 'colleges',
    read: false,
    createdAt: '2026-12-08T11:32:00.000Z',
  },
];

const syncLogsStore: SyncLogEvent[] = [
  {
    id: 'sync_001',
    collectionName: 'Applications',
    sourceRecordId: 'app_demo_001',
    operation: 'UPSERT',
    status: 'SUCCESS',
    attemptedAt: '2026-12-13T15:40:05.000Z',
    detail: 'Mirrored application status update to backup ledger.',
  },
  {
    id: 'sync_002',
    collectionName: 'Jobswebsite',
    sourceRecordId: 'wix_job_107',
    operation: 'RECONCILE',
    status: 'SUCCESS',
    attemptedAt: '2026-12-14T11:20:00.000Z',
    detail: 'Verified read-only snapshot of active job postings.',
  },
];

// Active OTP challenges (phone -> { code, expiresAt, userId })
const otpChallenges = new Map<string, { code: string; expiresAt: number; userId: string }>();

// ---------------------------------------------------------------------------
// Wix CMS (`Jobswebsite`) Read-Only Connector + Teable Non-Blocking Backup
// ---------------------------------------------------------------------------
let wixJobsCache: { items: JobRecord[]; expiresAt: number; lastSyncedAt: string } | null = null;

function parsePlainJdToSections(raw: unknown): { summary: string; sections: Array<{ heading: string; paragraphs?: string[]; bullets?: string[] }> } {
  const plain = stripHtmlTags(raw);
  if (!plain) {
    return {
      summary: 'Explore this active opportunity published via Voltare CMS.',
      sections: [{ heading: 'Job Description', paragraphs: ['Full description available via apply portal.'] }],
    };
  }
  const chunks = plain
    .split(/(?:\.\s+(?=[A-Z]))/)
    .map((s) => s.trim())
    .filter(Boolean);
  const paragraphs: string[] = [];
  for (let i = 0; i < chunks.length; i += 2) {
    const joined = chunks.slice(i, i + 2).join('. ');
    paragraphs.push(joined.endsWith('.') ? joined : `${joined}.`);
  }
  return {
    summary: plain.slice(0, 180) + (plain.length > 180 ? '...' : ''),
    sections: [{ heading: 'Job Description', paragraphs: paragraphs.slice(0, 6) }],
  };
}

function buildWixHeaders(): Record<string, string> {
  const headers: Record<string, string> = {
    'Content-Type': 'application/json',
    Authorization: WIX_API_KEY,
    'wix-site-id': WIX_SITE_ID,
  };
  if (WIX_ACCOUNT_ID) headers['wix-account-id'] = WIX_ACCOUNT_ID;
  return headers;
}

async function fetchActiveJobs(forceRefresh = false): Promise<JobRecord[]> {
  if (!WIX_API_KEY || !WIX_SITE_ID) {
    return seedJobsCatalog;
  }
  if (!forceRefresh && wixJobsCache && wixJobsCache.expiresAt > Date.now()) {
    return wixJobsCache.items;
  }
  try {
    const collected: JobRecord[] = [];
    let offset = 0;
    const limit = 100;
    let hasNext = true;
    let pageGuard = 0;

    while (hasNext && pageGuard < 3) {
      pageGuard++;
      const response = await fetch('https://www.wixapis.com/wix-data/v2/items/query', {
        method: 'POST',
        headers: buildWixHeaders(),
        body: JSON.stringify({
          dataCollectionId: WIX_JOBS_COLLECTION,
          query: { paging: { limit, offset } },
          returnTotalCount: true,
        }),
      });
      if (!response.ok) throw new Error(`Wix status ${response.status}`);
      const payload = (await response.json()) as {
        dataItems?: Array<{ id: string; data: Record<string, unknown>; updatedDate?: string }>;
        pagingMetadata?: { hasNext?: boolean; count?: number };
      };
      const items = payload.dataItems || [];
      for (const item of items) {
        const d = item.data;
        const rawLink = typeof d.applyLink === 'string' ? d.applyLink.trim() : '';
        const statusStr = String(d.status ?? d.job_status ?? 'open').toLowerCase();
        const closingDate = typeof d.closing_date === 'string' ? d.closing_date : '2027-02-28';
        const isClosedByDate =
          typeof d.closing_date === 'string' && !Number.isNaN(Date.parse(d.closing_date))
            ? Date.parse(d.closing_date) < Date.now()
            : false;
        const jd = parsePlainJdToSections(d.full_jd_display);
        collected.push({
          wixRecordId: item.id,
          jobId: String(d.job_id ?? item.id),
          jobTitle: String(d.job_title ?? 'Open Position'),
          companyName: typeof d.company_name === 'string' ? d.company_name : 'Voltare Partner',
          domain: String(d.domain ?? 'General'),
          location: String(d.location ?? 'India'),
          jobType: String(d.job_type ?? 'Full-time'),
          compensation: typeof d.compensation === 'string' ? d.compensation : undefined,
          experience: typeof d.experience === 'string' ? d.experience : undefined,
          summary: jd.summary,
          sections: jd.sections,
          applyLink: isSafeHttpsUrl(rawLink, ALLOWED_APPLY_DOMAINS) ? rawLink : '',
          isApplyLinkValid: isSafeHttpsUrl(rawLink, ALLOWED_APPLY_DOMAINS),
          isOpen: !['closed', 'inactive', 'archived', 'draft'].includes(statusStr) && !isClosedByDate,
          closingDate,
          postedAt: item.updatedDate || new Date().toISOString(),
          source: 'wix_cms',
        });
      }
      offset += items.length;
      hasNext = Boolean(payload.pagingMetadata?.hasNext) && items.length === limit;
    }

    if (collected.length > 0) {
      wixJobsCache = {
        items: collected,
        expiresAt: Date.now() + 60_000,
        lastSyncedAt: new Date().toISOString(),
      };
      return collected;
    }
    return seedJobsCatalog;
  } catch {
    return wixJobsCache?.items || seedJobsCatalog;
  }
}

function getTeableTableId(collectionName: string): string | undefined {
  if (collectionName === 'Jobswebsite' || collectionName === 'Jobs') return process.env.TEABLE_TABLE_JOBS;
  if (collectionName === 'Applications') return process.env.TEABLE_TABLE_APPLICATIONS;
  if (collectionName === 'Candidates') return process.env.TEABLE_TABLE_CANDIDATES;
  if (collectionName === 'Colleges') return process.env.TEABLE_TABLE_COLLEGES;
  return undefined;
}

async function teableUpsertWithRetry(
  tableId: string,
  sourceRecordId: string,
  fields: Record<string, unknown>
): Promise<{ ok: boolean; detail: string }> {
  const cleanBase = TEABLE_BASE_URL.replace(/\/+$/, '');
  const headers = {
    'Content-Type': 'application/json',
    Authorization: `Bearer ${TEABLE_API_TOKEN}`,
  };
  const payloadFields = {
    ...fields,
    source_record_id: sourceRecordId,
    synced_at: new Date().toISOString(),
  };

  let lastError = 'Unknown Teable error';
  for (let attempt = 1; attempt <= 3; attempt++) {
    try {
      const filterJson = JSON.stringify({
        conjunction: 'and',
        filterSet: [{ fieldId: 'source_record_id', operator: 'is', value: sourceRecordId }],
      });
      const lookupRes = await fetch(
        `${cleanBase}/api/table/${encodeURIComponent(tableId)}/record?filter=${encodeURIComponent(filterJson)}`,
        { headers }
      );
      const lookupData = lookupRes.ok
        ? ((await lookupRes.json()) as { records?: Array<{ id: string }> })
        : { records: [] };
      const existingId = lookupData.records?.[0]?.id;

      const writeRes = existingId
        ? await fetch(
            `${cleanBase}/api/table/${encodeURIComponent(tableId)}/record/${encodeURIComponent(existingId)}`,
            {
              method: 'PATCH',
              headers,
              body: JSON.stringify({ fieldKeyType: 'name', record: { fields: payloadFields } }),
            }
          )
        : await fetch(`${cleanBase}/api/table/${encodeURIComponent(tableId)}/record`, {
            method: 'POST',
            headers,
            body: JSON.stringify({ fieldKeyType: 'name', records: [{ fields: payloadFields }] }),
          });

      if (writeRes.ok) {
        return {
          ok: true,
          detail: existingId
            ? `Updated Teable record (${existingId}).`
            : 'Created new Teable backup record.',
        };
      }
      lastError = `Teable HTTP ${writeRes.status}`;
    } catch (err) {
      lastError = err instanceof Error ? err.message : 'Teable network error';
    }
    if (attempt < 3) {
      await new Promise((r) => setTimeout(r, 200 * Math.pow(2, attempt)));
    }
  }
  return { ok: false, detail: `${lastError} (after 3 attempts, non-blocking)` };
}

async function mirrorToTeable(
  collectionName: string,
  sourceRecordId: string,
  fields: Record<string, unknown>
): Promise<boolean> {
  const attemptedAt = new Date().toISOString();
  if (!TEABLE_ENABLED || !TEABLE_API_TOKEN) {
    syncLogsStore.unshift({
      id: `sync_${crypto.randomBytes(4).toString('hex')}`,
      collectionName,
      sourceRecordId,
      operation: 'UPSERT',
      status: 'SUCCESS',
      attemptedAt,
      detail: 'Recorded in local backup journal (configure TEABLE_ENABLED=true & TEABLE_API_TOKEN for live push).',
    });
    return true;
  }

  const tableId = getTeableTableId(collectionName);
  if (!tableId) {
    syncLogsStore.unshift({
      id: `sync_${crypto.randomBytes(4).toString('hex')}`,
      collectionName,
      sourceRecordId,
      operation: 'UPSERT',
      status: 'QUEUED',
      attemptedAt,
      detail: `Skipped live push: set TEABLE_TABLE_${collectionName.toUpperCase()} in Secrets.`,
    });
    return false;
  }

  const result = await teableUpsertWithRetry(tableId, sourceRecordId, fields);
  syncLogsStore.unshift({
    id: `sync_${crypto.randomBytes(4).toString('hex')}`,
    collectionName,
    sourceRecordId,
    operation: 'UPSERT',
    status: result.ok ? 'SUCCESS' : 'FAILED',
    attemptedAt,
    detail: result.detail,
  });
  return result.ok;
}

function toPublicUser(u: StoredUser): AuthUser {
  const { passwordHash: _ignored, ...rest } = u;
  if (rest.role === 'college' && rest.collegeId) {
    const org = collegesStore.find((c) => c.collegeId === rest.collegeId);
    if (org) {
      return {
        ...rest,
        collegeName: org.institutionName,
        collegeVerified: org.verificationStatus === 'verified',
      };
    }
  }
  return rest;
}

// ---------------------------------------------------------------------------
// Express App & Middleware
// ---------------------------------------------------------------------------
interface AuthedRequest extends Request {
  auth?: StoredUser;
}

function requireAuth(req: AuthedRequest, res: Response, next: NextFunction): void {
  const header = req.headers.authorization || '';
  if (!header.startsWith('Bearer ')) {
    res.status(401).json({ error: 'UNAUTHORIZED', message: 'Sign-in required.' });
    return;
  }
  const token = header.slice('Bearer '.length).trim();
  const decoded = verifySessionToken(token);
  if (!decoded) {
    res.status(401).json({ error: 'INVALID_TOKEN', message: 'Session expired. Please sign in again.' });
    return;
  }
  const user = usersStore.find((u) => u.id === decoded.uid);
  if (!user) {
    res.status(401).json({ error: 'USER_NOT_FOUND', message: 'Account not found.' });
    return;
  }
  req.auth = user;
  next();
}

function requireRole(...roles: UserRole[]) {
  return (req: AuthedRequest, res: Response, next: NextFunction): void => {
    if (!req.auth) {
      res.status(401).json({ error: 'UNAUTHORIZED' });
      return;
    }
    if (!roles.includes(req.auth.role)) {
      res.status(403).json({ error: 'FORBIDDEN', message: 'You do not have permission for this resource.' });
      return;
    }
    if (req.auth.role === 'college') {
      const org = collegesStore.find((c) => c.collegeId === req.auth!.collegeId);
      if (!org || org.verificationStatus !== 'verified') {
        res.status(403).json({
          error: 'COLLEGE_UNVERIFIED',
          message: 'Institution verification by a Voltare administrator is pending.',
        });
        return;
      }
    }
    next();
  };
}

// Simple per-IP rate limiter for auth endpoints
const authAttempts = new Map<string, { count: number; resetAt: number }>();
function rateLimitAuth(req: Request, res: Response, next: NextFunction): void {
  const key = req.ip || 'unknown';
  const now = Date.now();
  const entry = authAttempts.get(key);
  if (!entry || entry.resetAt < now) {
    authAttempts.set(key, { count: 1, resetAt: now + 60_000 });
    next();
    return;
  }
  entry.count++;
  if (entry.count > 40) {
    res.status(429).json({ error: 'RATE_LIMITED', message: 'Too many sign-in attempts. Please retry in a minute.' });
    return;
  }
  next();
}

async function startServer() {
  const app = express();
  const httpServer = http.createServer(app);

  app.use(express.json({ limit: '8mb' }));

  // Basic security headers (avoid X-Frame-Options so AI Studio preview iframe works seamlessly)
  app.use((_req, res, next) => {
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Referrer-Policy', 'strict-origin-when-cross-origin');
    next();
  });

  // -------------------------------------------------------------------------
  // Health & Integrations Status
  // -------------------------------------------------------------------------
  app.get('/api/health', (_req, res) => {
    res.json({
      status: 'ok',
      service: 'voltare-api',
      wixConnected: Boolean(WIX_API_KEY && WIX_SITE_ID),
      teableConnected: Boolean(TEABLE_ENABLED && TEABLE_API_TOKEN),
      timestamp: new Date().toISOString(),
    });
  });

  // -------------------------------------------------------------------------
  // Authentication & Registration Routes
  // -------------------------------------------------------------------------
  app.post('/api/auth/login', rateLimitAuth, (req, res) => {
    const email = typeof req.body?.email === 'string' ? req.body.email.trim().toLowerCase() : '';
    const password = typeof req.body?.password === 'string' ? req.body.password : '';
    if (!email || !password) {
      res.status(400).json({ error: 'VALIDATION_ERROR', message: 'Email and password are required.' });
      return;
    }
    const user = usersStore.find((u) => u.email.toLowerCase() === email);
    if (!user || !verifyPassword(password, user.passwordHash)) {
      res.status(401).json({ error: 'INVALID_CREDENTIALS', message: 'Invalid email or password.' });
      return;
    }
    const token = signSessionToken(user.id, user.role);
    res.json({ token, user: toPublicUser(user) });
  });

  app.post('/api/auth/otp/send', rateLimitAuth, (req, res) => {
    const rawPhone = typeof req.body?.phone === 'string' ? req.body.phone.replace(/\s+/g, '') : '';
    if (rawPhone.length < 10) {
      res.status(400).json({ error: 'VALIDATION_ERROR', message: 'Enter a valid phone number with country code.' });
      return;
    }
    const matched = usersStore.find((u) => (u.phone || '').replace(/\s+/g, '') === rawPhone);
    if (!matched) {
      res.status(404).json({
        error: 'PHONE_NOT_REGISTERED',
        message: 'No account found for that phone number. Try the Candidate demo number +91 98401 23456.',
      });
      return;
    }
    const code = rawPhone === '+919840123456' ? '123456' : String(Math.floor(100000 + Math.random() * 900000));
    otpChallenges.set(rawPhone, {
      code,
      expiresAt: Date.now() + 5 * 60_000,
      userId: matched.id,
    });
    res.json({
      sent: true,
      maskedContact: rawPhone.slice(0, 4) + ' ••••• ' + rawPhone.slice(-3),
      demoHint: rawPhone === '+919840123456' ? 'Use demo verification code 123456' : undefined,
    });
  });

  app.post('/api/auth/otp/verify', rateLimitAuth, (req, res) => {
    const rawPhone = typeof req.body?.phone === 'string' ? req.body.phone.replace(/\s+/g, '') : '';
    const code = typeof req.body?.code === 'string' ? req.body.code.trim() : '';
    const challenge = otpChallenges.get(rawPhone);
    if (!challenge || challenge.expiresAt < Date.now() || challenge.code !== code) {
      res.status(401).json({ error: 'INVALID_OTP', message: 'Invalid or expired 6-digit OTP code.' });
      return;
    }
    otpChallenges.delete(rawPhone);
    const user = usersStore.find((u) => u.id === challenge.userId);
    if (!user) {
      res.status(401).json({ error: 'USER_NOT_FOUND' });
      return;
    }
    const token = signSessionToken(user.id, user.role);
    res.json({ token, user: toPublicUser(user) });
  });

  app.post('/api/auth/register', rateLimitAuth, (req, res) => {
    const accountType = req.body?.accountType === 'college' ? 'college' : 'candidate';
    const email = typeof req.body?.email === 'string' ? req.body.email.trim().toLowerCase() : '';
    const password = typeof req.body?.password === 'string' ? req.body.password : '';
    const fullName = typeof req.body?.fullName === 'string' ? req.body.fullName.trim() : '';
    const phone = typeof req.body?.phone === 'string' ? req.body.phone.trim() : '';

    if (!email.includes('@') || password.length < 6 || fullName.length < 2) {
      res.status(400).json({
        error: 'VALIDATION_ERROR',
        message: 'Provide a valid name, email address, and password (minimum 6 characters).',
      });
      return;
    }
    if (usersStore.some((u) => u.email.toLowerCase() === email)) {
      res.status(409).json({ error: 'EMAIL_EXISTS', message: 'An account with this email already exists.' });
      return;
    }

    const uid = `usr_${crypto.randomBytes(6).toString('hex')}`;
    if (accountType === 'candidate') {
      const collegeName = typeof req.body?.collegeName === 'string' ? req.body.collegeName.trim() : "St. Xavier's Institute of Technology";
      const department = typeof req.body?.department === 'string' ? req.body.department.trim() : 'CSE';
      const graduationYear = Number(req.body?.graduationYear) || 2026;
      const linkedinRaw = typeof req.body?.linkedinUrl === 'string' ? req.body.linkedinUrl.trim() : '';
      const linkedinUrl = isSafeHttpsUrl(linkedinRaw) ? linkedinRaw : '';

      const newUser: StoredUser = {
        id: uid,
        email,
        phone,
        role: 'candidate',
        fullName,
        collegeId: 'col_stxaviers',
        collegeName,
        department,
        graduationYear,
        linkedinUrl,
        passwordHash: hashPassword(password),
      };
      usersStore.push(newUser);
      void mirrorToTeable('Candidates', uid, { full_name: fullName, email, department, graduation_year: graduationYear });
      const token = signSessionToken(newUser.id, newUser.role);
      res.status(201).json({ token, user: toPublicUser(newUser) });
      return;
    }

    // College registration -> starts pending admin verification
    const institutionName = typeof req.body?.institutionName === 'string' ? req.body.institutionName.trim() : '';
    const designation = typeof req.body?.representativeDesignation === 'string' ? req.body.representativeDesignation.trim() : 'Placement Officer';
    const address = typeof req.body?.institutionAddress === 'string' ? req.body.institutionAddress.trim() : '';
    if (institutionName.length < 2) {
      res.status(400).json({ error: 'VALIDATION_ERROR', message: 'Institution name is required.' });
      return;
    }
    const collegeId = `col_${crypto.randomBytes(5).toString('hex')}`;
    const org: CollegeOrgRecord = {
      collegeId,
      institutionName,
      officialEmail: email,
      contactNumber: phone,
      representativeName: fullName,
      representativeDesignation: designation,
      institutionAddress: address || 'Campus Address Provided',
      verificationStatus: 'pending',
      createdAt: new Date().toISOString(),
    };
    collegesStore.unshift(org);

    const newCollegeUser: StoredUser = {
      id: uid,
      email,
      phone,
      role: 'college',
      fullName,
      collegeId,
      collegeName: institutionName,
      collegeVerified: false,
      passwordHash: hashPassword(password),
    };
    usersStore.push(newCollegeUser);

    notificationsStore.unshift({
      id: `notif_${crypto.randomBytes(4).toString('hex')}`,
      recipientUserId: 'usr_admin_voltare',
      type: 'COLLEGE_VERIFICATION',
      title: 'New College Verification Request',
      message: `${institutionName} registered and is awaiting verification.`,
      relatedRoute: 'colleges',
      read: false,
      createdAt: new Date().toISOString(),
    });
    void mirrorToTeable('Colleges', collegeId, { institution_name: institutionName, verification_status: 'pending' });

    const token = signSessionToken(newCollegeUser.id, newCollegeUser.role);
    res.status(201).json({ token, user: toPublicUser(newCollegeUser) });
  });

  app.get('/api/auth/me', requireAuth, (req: AuthedRequest, res) => {
    res.json({ user: toPublicUser(req.auth!) });
  });

  // -------------------------------------------------------------------------
  // Profile & Resume Management
  // -------------------------------------------------------------------------
  app.patch('/api/profile', requireAuth, (req: AuthedRequest, res) => {
    const user = req.auth!;
    const fullName = typeof req.body?.fullName === 'string' ? req.body.fullName.trim() : undefined;
    const phone = typeof req.body?.phone === 'string' ? req.body.phone.trim() : undefined;
    const department = typeof req.body?.department === 'string' ? req.body.department.trim() : undefined;
    const collegeName = typeof req.body?.collegeName === 'string' ? req.body.collegeName.trim() : undefined;
    const graduationYear = req.body?.graduationYear ? Number(req.body.graduationYear) : undefined;
    const linkedinRaw = typeof req.body?.linkedinUrl === 'string' ? req.body.linkedinUrl.trim() : undefined;

    if (fullName && fullName.length >= 2) user.fullName = fullName;
    if (phone !== undefined) user.phone = phone;
    if (department) user.department = department;
    if (collegeName) user.collegeName = collegeName;
    if (graduationYear && graduationYear >= 1990 && graduationYear <= 2035) {
      user.graduationYear = graduationYear;
    }
    if (linkedinRaw !== undefined) {
      if (linkedinRaw === '' || isSafeHttpsUrl(linkedinRaw)) {
        user.linkedinUrl = linkedinRaw;
      } else {
        res.status(400).json({ error: 'INVALID_URL', message: 'LinkedIn URL must start with https://' });
        return;
      }
    }

    void mirrorToTeable('Candidates', user.id, { full_name: user.fullName, department: user.department });
    res.json({ user: toPublicUser(user) });
  });

  app.post('/api/resumes/upload', requireAuth, (req: AuthedRequest, res) => {
    const user = req.auth!;
    const fileNameRaw = typeof req.body?.fileName === 'string' ? req.body.fileName.trim() : '';
    const mimeType = typeof req.body?.mimeType === 'string' ? req.body.mimeType.trim() : '';
    const contentBase64 = typeof req.body?.contentBase64 === 'string' ? req.body.contentBase64 : '';

    const ext = path.extname(fileNameRaw).toLowerCase();
    const allowedExt = ext === '.pdf' || ext === '.docx';
    const allowedMime =
      mimeType === 'application/pdf' ||
      mimeType === 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' ||
      mimeType === '';

    if (!fileNameRaw || !allowedExt || !allowedMime) {
      res.status(400).json({ error: 'INVALID_FILE', message: 'Only PDF and DOCX resume files are supported.' });
      return;
    }

    const byteLength = Buffer.from(contentBase64, 'base64').byteLength;
    if (byteLength === 0 || byteLength > 5 * 1024 * 1024) {
      res.status(400).json({ error: 'FILE_TOO_LARGE', message: 'Resume file must be under 5 MB.' });
      return;
    }

    const safeFileName = path.basename(fileNameRaw).replace(/[^a-zA-Z0-9._-]/g, '_');
    const resumeId = `res_${crypto.randomBytes(6).toString('hex')}`;
    const stored: StoredResume = {
      resumeId,
      ownerId: user.id,
      fileName: safeFileName,
      mimeType: ext === '.pdf' ? 'application/pdf' : 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      sizeBytes: byteLength,
      uploadedAt: new Date().toISOString(),
      contentBase64,
    };
    resumesStore.set(resumeId, stored);
    user.resumeId = resumeId;
    user.resumeName = safeFileName;

    res.status(201).json({
      resume: {
        resumeId: stored.resumeId,
        ownerId: stored.ownerId,
        fileName: stored.fileName,
        mimeType: stored.mimeType,
        sizeBytes: stored.sizeBytes,
        uploadedAt: stored.uploadedAt,
      },
      user: toPublicUser(user),
    });
  });

  app.get('/api/resumes/:id/download', requireAuth, (req: AuthedRequest, res) => {
    const resume = resumesStore.get(req.params.id);
    if (!resume) {
      res.status(404).json({ error: 'NOT_FOUND', message: 'Resume not found.' });
      return;
    }
    if (resume.ownerId !== req.auth!.id && req.auth!.role !== 'admin') {
      res.status(403).json({ error: 'FORBIDDEN', message: 'Unauthorized resume access.' });
      return;
    }
    const buf = Buffer.from(resume.contentBase64, 'base64');
    res.setHeader('Content-Type', resume.mimeType);
    res.setHeader('Content-Disposition', `attachment; filename="${resume.fileName}"`);
    res.send(buf);
  });

  app.delete('/api/resumes/:id', requireAuth, (req: AuthedRequest, res) => {
    const resume = resumesStore.get(req.params.id);
    if (!resume) {
      res.status(404).json({ error: 'NOT_FOUND' });
      return;
    }
    if (resume.ownerId !== req.auth!.id && req.auth!.role !== 'admin') {
      res.status(403).json({ error: 'FORBIDDEN' });
      return;
    }
    resumesStore.delete(req.params.id);
    if (req.auth!.resumeId === req.params.id) {
      req.auth!.resumeId = undefined;
      req.auth!.resumeName = undefined;
    }
    res.json({ deleted: true, user: toPublicUser(req.auth!) });
  });

  // -------------------------------------------------------------------------
  // Jobs (Single Source of Truth: Wix CMS `Jobswebsite` / Seeded Catalog)
  // -------------------------------------------------------------------------
  app.get('/api/jobs/filters', async (_req, res) => {
    const jobs = (await fetchActiveJobs()).filter((j) => j.isOpen);
    const unique = (vals: string[]) => Array.from(new Set(vals.filter(Boolean))).sort();
    res.json({
      domains: unique(jobs.map((j) => j.domain)),
      locations: unique(jobs.map((j) => j.location)),
      jobTypes: unique(jobs.map((j) => j.jobType)),
    });
  });

  app.get('/api/jobs', async (req, res) => {
    const forceRefresh = req.query.refresh === 'true';
    const q = typeof req.query.q === 'string' ? req.query.q.trim().toLowerCase() : '';
    const domain = typeof req.query.domain === 'string' ? req.query.domain.trim() : '';
    const location = typeof req.query.location === 'string' ? req.query.location.trim() : '';
    const jobType = typeof req.query.jobType === 'string' ? req.query.jobType.trim() : '';
    const page = Math.max(1, Number(req.query.page ?? 1));
    const limit = Math.min(50, Math.max(1, Number(req.query.limit ?? 20)));

    const all = await fetchActiveJobs(forceRefresh);
    const filtered = all.filter((job) => {
      if (!job.isOpen) return false;
      if (domain && job.domain.toLowerCase() !== domain.toLowerCase()) return false;
      if (location && job.location.toLowerCase() !== location.toLowerCase()) return false;
      if (jobType && job.jobType.toLowerCase() !== jobType.toLowerCase()) return false;
      if (q) {
        const hay = `${job.jobId} ${job.jobTitle} ${job.companyName} ${job.domain} ${job.location} ${job.jobType}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });

    const start = (page - 1) * limit;
    const items = filtered.slice(start, start + limit);
    res.json({
      items,
      total: filtered.length,
      page,
      limit,
      hasNext: start + items.length < filtered.length,
      cmsMode: WIX_API_KEY && WIX_SITE_ID ? 'live_wix' : 'demo_catalog',
    });
  });

  app.get('/api/jobs/:id', async (req, res) => {
    const all = await fetchActiveJobs();
    const job = all.find((j) => j.wixRecordId === req.params.id || j.jobId === req.params.id);
    if (!job) {
      res.status(404).json({ error: 'JOB_NOT_FOUND', message: 'Job posting not found.' });
      return;
    }
    res.json({ job });
  });

  // -------------------------------------------------------------------------
  // Applications (Candidate + Duplicate Prevention)
  // -------------------------------------------------------------------------
  app.get('/api/applications/me', requireAuth, (req: AuthedRequest, res) => {
    const mine = applicationsStore
      .filter((a) => a.candidateId === req.auth!.id)
      .sort((a, b) => b.submittedAt.localeCompare(a.submittedAt));
    res.json({ items: mine });
  });

  app.post('/api/applications', requireAuth, requireRole('candidate'), async (req: AuthedRequest, res) => {
    const user = req.auth!;
    const wixJobRecordId = typeof req.body?.wixJobRecordId === 'string' ? req.body.wixJobRecordId.trim() : '';
    const resumeId = typeof req.body?.resumeId === 'string' ? req.body.resumeId.trim() : user.resumeId;
    const resumeName = typeof req.body?.resumeName === 'string' ? req.body.resumeName.trim() : user.resumeName || '';

    const allJobs = await fetchActiveJobs();
    const job = allJobs.find((j) => j.wixRecordId === wixJobRecordId);
    if (!job) {
      res.status(404).json({ error: 'JOB_NOT_FOUND', message: 'Job listing no longer exists.' });
      return;
    }
    if (!job.isOpen) {
      res.status(409).json({ error: 'JOB_CLOSED', message: 'This job is closed and not accepting applications.' });
      return;
    }

    const duplicate = applicationsStore.find(
      (a) => a.candidateId === user.id && a.wixJobRecordId === job.wixRecordId
    );
    if (duplicate) {
      res.status(409).json({ error: 'DUPLICATE_APPLICATION', message: 'You have already applied to this role.' });
      return;
    }

    if (!resumeName) {
      res.status(400).json({ error: 'RESUME_REQUIRED', message: 'Please attach a PDF or DOCX resume before submitting.' });
      return;
    }

    const now = new Date().toISOString();
    const appRecord: ApplicationRecord = {
      applicationId: `app_${crypto.randomBytes(5).toString('hex')}`,
      candidateId: user.id,
      candidateName: user.fullName,
      candidateEmail: user.email,
      wixJobRecordId: job.wixRecordId,
      jobId: job.jobId,
      jobTitleSnapshot: job.jobTitle,
      companyNameSnapshot: job.companyName,
      collegeId: user.collegeId,
      resumeId,
      resumeName,
      applicationStatus: 'Submitted',
      submissionSource: req.body?.submissionSource === 'external_confirmed' ? 'external_confirmed' : 'native',
      submittedAt: now,
      updatedAt: now,
    };
    applicationsStore.unshift(appRecord);

    // Update student application count if present in college roster
    const stu = studentsStore.find((s) => s.candidateId === user.id);
    if (stu) stu.applicationsCount++;

    notificationsStore.unshift({
      id: `notif_${crypto.randomBytes(4).toString('hex')}`,
      recipientUserId: user.id,
      type: 'APPLICATION_SUBMITTED',
      title: 'Application Submitted',
      message: `Your application for ${job.jobTitle} (${job.jobId}) at ${job.companyName} was received.`,
      relatedRoute: 'applications',
      read: false,
      createdAt: now,
    });

    void mirrorToTeable('Applications', appRecord.applicationId, {
      job_id: job.jobId,
      candidate_email: user.email,
      status: 'Submitted',
    });

    res.status(201).json({ application: appRecord });
  });

  // -------------------------------------------------------------------------
  // College Institution-Isolated Endpoints
  // -------------------------------------------------------------------------
  app.get('/api/college/dashboard', requireAuth, requireRole('college'), (req: AuthedRequest, res) => {
    const collegeId = req.auth!.collegeId!;
    const org = collegesStore.find((c) => c.collegeId === collegeId)!;
    const students = studentsStore.filter((s) => s.collegeId === collegeId);
    const apps = applicationsStore.filter((a) => a.collegeId === collegeId);
    const drives = drivesStore.filter((d) => d.collegeId === collegeId);

    const deptMap = new Map<string, { reg: number; apps: number; short: number; sel: number }>();
    for (const s of students) {
      const b = deptMap.get(s.department) || { reg: 0, apps: 0, short: 0, sel: 0 };
      b.reg++;
      if (s.applicationsCount > 0) b.apps++;
      if (s.placementStatus === 'Shortlisted' || s.placementStatus === 'Placed') b.short++;
      if (s.placementStatus === 'Placed') b.sel++;
      deptMap.set(s.department, b);
    }

    const departmentStats = Array.from(deptMap.entries()).map(([department, b]) => ({
      department,
      registeredStudents: b.reg,
      applicants: b.apps,
      shortlistedStudents: b.short,
      selectedStudents: b.sel,
      placementPercentage: b.reg > 0 ? Math.round((b.sel / b.reg) * 100) : 0,
    }));

    const selectedStudents = students.filter((s) => s.placementStatus === 'Placed').length;
    res.json({
      college: org,
      summary: {
        registeredStudents: students.length,
        totalApplications: apps.length + students.reduce((acc, s) => acc + s.applicationsCount, 0),
        selectedStudents,
        activeDrives: drives.filter((d) => d.driveStatus === 'Active').length,
        overallPlacementPercentage:
          students.length > 0 ? Math.round((selectedStudents / students.length) * 100) : 0,
      },
      departmentStats,
      drives,
    });
  });

  app.get('/api/college/students', requireAuth, requireRole('college'), (req: AuthedRequest, res) => {
    const collegeId = req.auth!.collegeId!;
    const q = typeof req.query.q === 'string' ? req.query.q.trim().toLowerCase() : '';
    const dept = typeof req.query.department === 'string' ? req.query.department.trim() : '';
    const status = typeof req.query.status === 'string' ? req.query.status.trim() : '';

    const items = studentsStore.filter((s) => {
      if (s.collegeId !== collegeId) return false;
      if (dept && s.department.toLowerCase() !== dept.toLowerCase()) return false;
      if (status && s.placementStatus.toLowerCase() !== status.toLowerCase()) return false;
      if (q) {
        const hay = `${s.fullName} ${s.email} ${s.department} ${s.placedCompany || ''}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
    res.json({ items, total: items.length });
  });

  // -------------------------------------------------------------------------
  // Notifications
  // -------------------------------------------------------------------------
  app.get('/api/notifications', requireAuth, (req: AuthedRequest, res) => {
    const items = notificationsStore
      .filter((n) => n.recipientUserId === req.auth!.id)
      .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    res.json({ items });
  });

  app.patch('/api/notifications/:id/read', requireAuth, (req: AuthedRequest, res) => {
    const item = notificationsStore.find(
      (n) => n.id === req.params.id && n.recipientUserId === req.auth!.id
    );
    if (!item) {
      res.status(404).json({ error: 'NOT_FOUND' });
      return;
    }
    item.read = true;
    res.json({ item });
  });

  app.post('/api/notifications/read-all', requireAuth, (req: AuthedRequest, res) => {
    for (const n of notificationsStore) {
      if (n.recipientUserId === req.auth!.id) n.read = true;
    }
    res.json({ success: true });
  });

  // -------------------------------------------------------------------------
  // Admin Console Endpoints (Strict Admin Role)
  // -------------------------------------------------------------------------
  app.get('/api/admin/overview', requireAuth, requireRole('admin'), async (_req, res) => {
    const jobs = await fetchActiveJobs();
    res.json({
      stats: {
        activeJobs: jobs.filter((j) => j.isOpen).length,
        totalApplications: applicationsStore.length,
        verifiedColleges: collegesStore.filter((c) => c.verificationStatus === 'verified').length,
        pendingColleges: collegesStore.filter((c) => c.verificationStatus === 'pending').length,
      },
      applications: applicationsStore,
      colleges: collegesStore,
      sync: {
        wixConnected: Boolean(WIX_API_KEY && WIX_SITE_ID),
        wixCollection: WIX_JOBS_COLLECTION,
        teableEnabled: TEABLE_ENABLED && Boolean(TEABLE_API_TOKEN),
        logs: syncLogsStore.slice(0, 25),
      },
    });
  });

  app.patch('/api/admin/applications/:id/status', requireAuth, requireRole('admin'), (req: AuthedRequest, res) => {
    const status = req.body?.status as ApplicationStatus;
    if (!APPLICATION_STATUSES.includes(status)) {
      res.status(400).json({ error: 'INVALID_STATUS', message: 'Invalid application status value.' });
      return;
    }
    const appRec = applicationsStore.find((a) => a.applicationId === req.params.id);
    if (!appRec) {
      res.status(404).json({ error: 'APPLICATION_NOT_FOUND' });
      return;
    }
    appRec.applicationStatus = status;
    appRec.updatedAt = new Date().toISOString();

    // Update student placement status when Selected
    const stu = studentsStore.find((s) => s.candidateId === appRec.candidateId);
    if (stu) {
      if (status === 'Selected') {
        stu.placementStatus = 'Placed';
        stu.placedCompany = appRec.companyNameSnapshot;
      } else if (status === 'Shortlisted' || status === 'Interview Scheduled') {
        if (stu.placementStatus !== 'Placed') stu.placementStatus = 'Shortlisted';
      }
    }

    notificationsStore.unshift({
      id: `notif_${crypto.randomBytes(4).toString('hex')}`,
      recipientUserId: appRec.candidateId,
      type: 'STATUS_UPDATE',
      title: `Status Updated: ${status}`,
      message: `Your application for ${appRec.jobTitleSnapshot} (${appRec.jobId}) is now "${status}".`,
      relatedRoute: 'applications',
      read: false,
      createdAt: appRec.updatedAt,
    });

    void mirrorToTeable('Applications', appRec.applicationId, { status });
    res.json({ application: appRec });
  });

  app.patch('/api/admin/colleges/:id/verification', requireAuth, requireRole('admin'), (req: AuthedRequest, res) => {
    const verificationStatus = req.body?.verificationStatus;
    if (!['verified', 'pending', 'rejected'].includes(verificationStatus)) {
      res.status(400).json({ error: 'INVALID_STATUS' });
      return;
    }
    const org = collegesStore.find((c) => c.collegeId === req.params.id);
    if (!org) {
      res.status(404).json({ error: 'COLLEGE_NOT_FOUND' });
      return;
    }
    org.verificationStatus = verificationStatus;
    for (const u of usersStore) {
      if (u.collegeId === org.collegeId && u.role === 'college') {
        u.collegeVerified = verificationStatus === 'verified';
      }
    }
    void mirrorToTeable('Colleges', org.collegeId, { verification_status: verificationStatus });
    res.json({ college: org });
  });

  app.post('/api/admin/sync/test-connections', requireAuth, requireRole('admin'), async (_req, res) => {
    const checkedAt = new Date().toISOString();
    const secretsStatus = {
      WIX_API_KEY: Boolean(WIX_API_KEY),
      WIX_SITE_ID: Boolean(WIX_SITE_ID),
      TEABLE_ENABLED,
      TEABLE_API_TOKEN: Boolean(TEABLE_API_TOKEN),
      TEABLE_TABLE_APPLICATIONS: Boolean(process.env.TEABLE_TABLE_APPLICATIONS),
      TEABLE_TABLE_JOBS: Boolean(process.env.TEABLE_TABLE_JOBS),
    };

    // Probe Wix CMS (read-only query with limit 1)
    let wixStatus: { ok: boolean; mode: 'live' | 'fallback'; latencyMs: number; recordCount: number; message: string };
    const wixStart = Date.now();
    if (!WIX_API_KEY || !WIX_SITE_ID) {
      wixStatus = {
        ok: true,
        mode: 'fallback',
        latencyMs: Date.now() - wixStart,
        recordCount: seedJobsCatalog.length,
        message: 'Running with seeded demo catalog. Set WIX_API_KEY and WIX_SITE_ID in Secrets to query live Wix Jobswebsite.',
      };
    } else {
      try {
        const probeRes = await fetch('https://www.wixapis.com/wix-data/v2/items/query', {
          method: 'POST',
          headers: buildWixHeaders(),
          body: JSON.stringify({
            dataCollectionId: WIX_JOBS_COLLECTION,
            query: { paging: { limit: 1, offset: 0 } },
            returnTotalCount: true,
          }),
        });
        if (!probeRes.ok) {
          wixStatus = {
            ok: false,
            mode: 'live',
            latencyMs: Date.now() - wixStart,
            recordCount: 0,
            message: `Wix Data API returned HTTP ${probeRes.status}. Verify WIX_API_KEY, WIX_SITE_ID, and collection "${WIX_JOBS_COLLECTION}".`,
          };
        } else {
          const json = (await probeRes.json()) as { pagingMetadata?: { total?: number; count?: number } };
          const count = json.pagingMetadata?.total ?? json.pagingMetadata?.count ?? 0;
          wixStatus = {
            ok: true,
            mode: 'live',
            latencyMs: Date.now() - wixStart,
            recordCount: count,
            message: `Connected read-only to live Wix collection "${WIX_JOBS_COLLECTION}".`,
          };
        }
      } catch (err) {
        wixStatus = {
          ok: false,
          mode: 'live',
          latencyMs: Date.now() - wixStart,
          recordCount: 0,
          message: err instanceof Error ? err.message : 'Unable to reach Wix Data REST API.',
        };
      }
    }

    // Probe Teable backup API
    let teableStatus: { ok: boolean; mode: 'live' | 'journal'; latencyMs: number; message: string };
    const teableStart = Date.now();
    const probeTable =
      process.env.TEABLE_TABLE_APPLICATIONS ||
      process.env.TEABLE_TABLE_JOBS ||
      process.env.TEABLE_TABLE_CANDIDATES ||
      process.env.TEABLE_TABLE_COLLEGES;

    if (!TEABLE_ENABLED || !TEABLE_API_TOKEN) {
      teableStatus = {
        ok: true,
        mode: 'journal',
        latencyMs: Date.now() - teableStart,
        message: 'Running local backup journal. Set TEABLE_ENABLED=true, TEABLE_API_TOKEN, and table IDs in Secrets for live push.',
      };
    } else if (!probeTable) {
      teableStatus = {
        ok: false,
        mode: 'live',
        latencyMs: Date.now() - teableStart,
        message: 'TEABLE_API_TOKEN is set, but no TEABLE_TABLE_* table ID is configured yet.',
      };
    } else {
      try {
        const cleanBase = TEABLE_BASE_URL.replace(/\/+$/, '');
        const tRes = await fetch(
          `${cleanBase}/api/table/${encodeURIComponent(probeTable)}/record?take=1`,
          { headers: { Authorization: `Bearer ${TEABLE_API_TOKEN}` } }
        );
        teableStatus = {
          ok: tRes.ok,
          mode: 'live',
          latencyMs: Date.now() - teableStart,
          message: tRes.ok
            ? `Authenticated with Teable API at ${cleanBase}.`
            : `Teable API returned HTTP ${tRes.status}. Verify token permissions and table ID.`,
        };
      } catch (err) {
        teableStatus = {
          ok: false,
          mode: 'live',
          latencyMs: Date.now() - teableStart,
          message: err instanceof Error ? err.message : 'Unable to reach Teable REST API.',
        };
      }
    }

    res.json({ checkedAt, wix: wixStatus, teable: teableStatus, secretsStatus });
  });

  app.post('/api/admin/sync/reconcile', requireAuth, requireRole('admin'), async (_req, res) => {
    const jobs = await fetchActiveJobs(true);
    const now = new Date().toISOString();
    let liveSynced = 0;
    let liveFailed = 0;

    if (TEABLE_ENABLED && TEABLE_API_TOKEN) {
      for (const appRec of applicationsStore) {
        const ok = await mirrorToTeable('Applications', appRec.applicationId, {
          job_id: appRec.jobId,
          candidate_email: appRec.candidateEmail,
          status: appRec.applicationStatus,
        });
        if (ok) liveSynced++;
        else liveFailed++;
      }
      for (const col of collegesStore) {
        const ok = await mirrorToTeable('Colleges', col.collegeId, {
          institution_name: col.institutionName,
          verification_status: col.verificationStatus,
        });
        if (ok) liveSynced++;
        else liveFailed++;
      }
    }

    syncLogsStore.unshift({
      id: `sync_${crypto.randomBytes(4).toString('hex')}`,
      collectionName: 'AllCollections',
      sourceRecordId: `batch_${Date.now()}`,
      operation: 'RECONCILE',
      status: liveFailed > 0 ? 'FAILED' : 'SUCCESS',
      attemptedAt: now,
      detail:
        TEABLE_ENABLED && TEABLE_API_TOKEN
          ? `Reconciled ${jobs.length} jobs; pushed ${liveSynced} records to Teable (${liveFailed} failed).`
          : `Reconciled ${jobs.length} jobs, ${applicationsStore.length} applications, and ${collegesStore.length} colleges in backup journal.`,
    });

    res.json({
      reconciledAt: now,
      summary: {
        jobs: jobs.length,
        applications: applicationsStore.length,
        colleges: collegesStore.length,
        liveSynced,
        liveFailed,
      },
      logs: syncLogsStore.slice(0, 25),
    });
  });

  // -------------------------------------------------------------------------
  // Vite Middleware (Dev) or Static Assets (Prod)
  // -------------------------------------------------------------------------
  if (process.env.NODE_ENV !== 'production') {
    const vite = await createViteServer({
      server: {
        middlewareMode: true,
        hmr: false,
        allowedHosts: true,
        ws: { server: httpServer },
      },
      appType: 'spa',
    });
    app.use(vite.middlewares);
  } else {
    const distDir = path.resolve(process.cwd(), 'dist');
    app.use(express.static(distDir));
    app.get('*', (_req, res) => {
      res.sendFile(path.join(distDir, 'index.html'));
    });
  }

  httpServer.listen(PORT, '0.0.0.0', () => {
    console.log(`VOLTARE full-stack server running on http://0.0.0.0:${PORT}`);
  });
}

startServer().catch((err) => {
  console.error('Failed to start VOLTARE server:', err);
  process.exit(1);
});
