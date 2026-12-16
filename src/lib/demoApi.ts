import type {
  ApplicationRecord,
  ApplicationStatus,
  AuthUser,
  CampusDrive,
  CollegeDashboardData,
  CollegeOrgRecord,
  DepartmentStat,
  JobRecord,
  NotificationItem,
  SyncDiagnosticsResult,
  SyncLogEvent,
} from '../types';

interface DemoAccountRecord extends AuthUser {
  password: string;
}

interface DemoResumeRecord {
  resumeId: string;
  ownerId: string;
  fileName: string;
  mimeType: string;
  contentBase64: string;
}

const demoColleges: CollegeOrgRecord[] = [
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

const demoUsers: DemoAccountRecord[] = [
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
    password: 'Candidate@2026',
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
    password: 'College@2026',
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
    password: 'Pending@2026',
  },
  {
    id: 'usr_admin_voltare',
    email: 'admin@voltare.demo',
    phone: '+919800000001',
    role: 'admin',
    fullName: 'Ananya Iyer',
    password: 'Admin@2026',
  },
];

const demoResumes = new Map<string, DemoResumeRecord>([
  [
    'res_rahul_default',
    {
      resumeId: 'res_rahul_default',
      ownerId: 'usr_cand_rahul',
      fileName: 'Rahul_Sharma_SWE_2026.pdf',
      mimeType: 'application/pdf',
      contentBase64: btoa(
        '%PDF-1.4\n1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n% Voltare Demo Resume - Rahul Sharma (CSE 2026)\n%%EOF'
      ),
    },
  ],
]);

const demoJobs: JobRecord[] = [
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

const demoApplications: ApplicationRecord[] = [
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

const demoStudents = [
  {
    studentId: 'stu_01',
    candidateId: 'usr_cand_rahul',
    collegeId: 'col_stxaviers',
    fullName: 'Rahul Sharma',
    email: 'rahul.sharma@voltare.demo',
    department: 'CSE',
    graduationYear: 2026,
    cgpa: '8.92',
    placementStatus: 'Shortlisted' as const,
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
    placementStatus: 'Placed' as const,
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
    placementStatus: 'Placed' as const,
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
    placementStatus: 'Placed' as const,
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
    placementStatus: 'Placed' as const,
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
    placementStatus: 'Shortlisted' as const,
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
    placementStatus: 'Applied' as const,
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
    placementStatus: 'Shortlisted' as const,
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
    placementStatus: 'Placed' as const,
    applicationsCount: 2,
    placedCompany: 'Veridian Supply Chain',
  },
];

const demoDrives: CampusDrive[] = [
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

const demoNotifications: NotificationItem[] = [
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

const demoSyncLogs: SyncLogEvent[] = [
  {
    id: 'sync_001',
    collectionName: 'Applications',
    sourceRecordId: 'app_demo_001',
    operation: 'UPSERT',
    status: 'SUCCESS',
    attemptedAt: '2026-12-13T15:40:05.000Z',
    detail: 'Demo backup journal recorded application status update.',
  },
  {
    id: 'sync_002',
    collectionName: 'Jobswebsite',
    sourceRecordId: 'wix_job_107',
    operation: 'RECONCILE',
    status: 'SUCCESS',
    attemptedAt: '2026-12-14T11:20:00.000Z',
    detail: 'Loaded 7 pre-configured demo job listings.',
  },
];

function makeId(prefix: string): string {
  return `${prefix}_${Math.random().toString(36).slice(2, 10)}`;
}

function toPublicUser(u: DemoAccountRecord): AuthUser {
  const { password: _ignored, ...rest } = u;
  if (rest.role === 'college' && rest.collegeId) {
    const org = demoColleges.find((c) => c.collegeId === rest.collegeId);
    if (org) {
      return { ...rest, collegeVerified: org.verificationStatus === 'verified' };
    }
  }
  return rest;
}

function getDemoUserFromToken(token: string | null): DemoAccountRecord | undefined {
  if (!token || !token.startsWith('demo:')) return undefined;
  const uid = token.slice(5);
  return demoUsers.find((u) => u.id === uid);
}

export function getDemoResume(resumeId: string): DemoResumeRecord | undefined {
  return demoResumes.get(resumeId);
}

export async function handleDemoApiRequest<T>(
  rawPath: string,
  method: 'GET' | 'POST' | 'PATCH' | 'DELETE',
  body: unknown,
  token: string | null,
  makeError: (status: number, code: string, message: string) => Error
): Promise<T> {
  const [pathname, queryStr = ''] = rawPath.split('?');
  const params = new URLSearchParams(queryStr);
  const payload = (body && typeof body === 'object' ? body : {}) as Record<string, unknown>;
  const currentUser = getDemoUserFromToken(token);

  // AUTH: Login
  if (pathname === '/auth/login' && method === 'POST') {
    const email = String(payload.email || '').trim().toLowerCase();
    const password = String(payload.password || '');
    const user = demoUsers.find((u) => u.email.toLowerCase() === email && u.password === password);
    if (!user) {
      throw makeError(401, 'INVALID_CREDENTIALS', 'Invalid email or password.');
    }
    return { token: `demo:${user.id}`, user: toPublicUser(user) } as T;
  }

  // AUTH: OTP Send
  if (pathname === '/auth/otp/send' && method === 'POST') {
    const phone = String(payload.phone || '').replace(/\s+/g, '');
    const user = demoUsers.find((u) => (u.phone || '').replace(/\s+/g, '') === phone) || demoUsers[0];
    const masked = `${phone.slice(0, 4)}****${phone.slice(-2)}`;
    return {
      sent: true,
      maskedContact: masked || '+9198****56',
      demoHint: `Demo OTP code: 123456 (signs in as ${user.fullName})`,
    } as T;
  }

  // AUTH: OTP Verify
  if (pathname === '/auth/otp/verify' && method === 'POST') {
    const phone = String(payload.phone || '').replace(/\s+/g, '');
    const code = String(payload.code || '').trim();
    if (code !== '123456') {
      throw makeError(400, 'INVALID_OTP', 'Invalid OTP. Use demo code 123456.');
    }
    const user = demoUsers.find((u) => (u.phone || '').replace(/\s+/g, '') === phone) || demoUsers[0];
    return { token: `demo:${user.id}`, user: toPublicUser(user) } as T;
  }

  // AUTH: Register
  if (pathname === '/auth/register' && method === 'POST') {
    const accountType = payload.accountType === 'college' ? 'college' : 'candidate';
    const email = String(payload.email || '').trim().toLowerCase();
    const password = String(payload.password || '');
    const fullName = String(payload.fullName || '').trim();
    if (!email || !password || !fullName) {
      throw makeError(400, 'MISSING_FIELDS', 'Please complete all required fields.');
    }
    if (demoUsers.some((u) => u.email.toLowerCase() === email)) {
      throw makeError(409, 'EMAIL_EXISTS', 'An account with this email already exists.');
    }

    if (accountType === 'college') {
      const collegeId = makeId('col');
      const institutionName = String(payload.institutionName || 'Partner Institution').trim();
      demoColleges.unshift({
        collegeId,
        institutionName,
        officialEmail: email,
        contactNumber: String(payload.phone || ''),
        representativeName: fullName,
        representativeDesignation: String(payload.representativeDesignation || 'Placement Officer'),
        institutionAddress: String(payload.institutionAddress || 'India'),
        verificationStatus: 'pending',
        createdAt: new Date().toISOString(),
      });
      const newUser: DemoAccountRecord = {
        id: makeId('usr_col'),
        email,
        phone: String(payload.phone || ''),
        role: 'college',
        fullName,
        collegeId,
        collegeName: institutionName,
        collegeVerified: false,
        password,
      };
      demoUsers.push(newUser);
      return { token: `demo:${newUser.id}`, user: toPublicUser(newUser) } as T;
    }

    const newCand: DemoAccountRecord = {
      id: makeId('usr_cand'),
      email,
      phone: String(payload.phone || ''),
      role: 'candidate',
      fullName,
      collegeName: String(payload.collegeName || ''),
      department: String(payload.department || 'General'),
      graduationYear: Number(payload.graduationYear) || 2026,
      password,
    };
    demoUsers.push(newCand);
    return { token: `demo:${newCand.id}`, user: toPublicUser(newCand) } as T;
  }

  // AUTH: Current user
  if (pathname === '/auth/me' && method === 'GET') {
    if (!currentUser) throw makeError(401, 'UNAUTHORIZED', 'Please sign in.');
    return { user: toPublicUser(currentUser) } as T;
  }

  // JOBS: Filter metadata
  if (pathname === '/jobs/filters' && method === 'GET') {
    return {
      domains: Array.from(new Set(demoJobs.map((j) => j.domain))).sort(),
      locations: Array.from(new Set(demoJobs.map((j) => j.location))).sort(),
      jobTypes: Array.from(new Set(demoJobs.map((j) => j.jobType))).sort(),
    } as T;
  }

  // JOBS: List + Search
  if (pathname === '/jobs' && method === 'GET') {
    const q = (params.get('q') || '').trim().toLowerCase();
    const domain = (params.get('domain') || '').trim();
    const location = (params.get('location') || '').trim();
    const jobType = (params.get('jobType') || '').trim();
    const filtered = demoJobs.filter((j) => {
      if (domain && j.domain !== domain) return false;
      if (location && j.location !== location) return false;
      if (jobType && j.jobType !== jobType) return false;
      if (q) {
        const hay = `${j.jobTitle} ${j.companyName} ${j.jobId} ${j.location} ${j.domain}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
    return { items: filtered, total: filtered.length } as T;
  }

  // NOTIFICATIONS
  if (pathname === '/notifications' && method === 'GET') {
    if (!currentUser) throw makeError(401, 'UNAUTHORIZED', 'Please sign in.');
    const items = demoNotifications.filter((n) => n.recipientUserId === currentUser.id);
    return { items } as T;
  }

  if (pathname === '/notifications/read-all' && method === 'POST') {
    if (!currentUser) throw makeError(401, 'UNAUTHORIZED', 'Please sign in.');
    for (const n of demoNotifications) {
      if (n.recipientUserId === currentUser.id) n.read = true;
    }
    return { ok: true } as T;
  }

  const notifMatch = pathname.match(/^\/notifications\/([^/]+)\/read$/);
  if (notifMatch && method === 'PATCH') {
    const target = demoNotifications.find((n) => n.id === decodeURIComponent(notifMatch[1]));
    if (target) target.read = true;
    return { ok: true } as T;
  }

  // PROFILE
  if (pathname === '/profile' && method === 'PATCH') {
    if (!currentUser) throw makeError(401, 'UNAUTHORIZED', 'Please sign in.');
    if (typeof payload.fullName === 'string' && payload.fullName.trim()) {
      currentUser.fullName = payload.fullName.trim();
    }
    if (typeof payload.phone === 'string') currentUser.phone = payload.phone.trim();
    if (typeof payload.collegeName === 'string') currentUser.collegeName = payload.collegeName.trim();
    if (typeof payload.department === 'string') currentUser.department = payload.department.trim();
    if (typeof payload.graduationYear === 'number') currentUser.graduationYear = payload.graduationYear;
    if (typeof payload.linkedinUrl === 'string') currentUser.linkedinUrl = payload.linkedinUrl.trim();
    return { user: toPublicUser(currentUser) } as T;
  }

  // RESUMES
  if (pathname === '/resumes/upload' && method === 'POST') {
    if (!currentUser) throw makeError(401, 'UNAUTHORIZED', 'Please sign in.');
    const fileName = String(payload.fileName || 'resume.pdf');
    const mimeType = String(payload.mimeType || 'application/pdf');
    const contentBase64 = String(payload.contentBase64 || '');
    const resumeId = makeId('res');
    demoResumes.set(resumeId, {
      resumeId,
      ownerId: currentUser.id,
      fileName,
      mimeType,
      contentBase64,
    });
    currentUser.resumeId = resumeId;
    currentUser.resumeName = fileName;
    return { user: toPublicUser(currentUser) } as T;
  }

  const deleteResumeMatch = pathname.match(/^\/resumes\/([^/]+)$/);
  if (deleteResumeMatch && method === 'DELETE') {
    if (!currentUser) throw makeError(401, 'UNAUTHORIZED', 'Please sign in.');
    demoResumes.delete(decodeURIComponent(deleteResumeMatch[1]));
    currentUser.resumeId = undefined;
    currentUser.resumeName = undefined;
    return { user: toPublicUser(currentUser) } as T;
  }

  // APPLICATIONS
  if (pathname === '/applications/me' && method === 'GET') {
    if (!currentUser) throw makeError(401, 'UNAUTHORIZED', 'Please sign in.');
    const items = demoApplications.filter((a) => a.candidateId === currentUser.id);
    return { items } as T;
  }

  if (pathname === '/applications' && method === 'POST') {
    if (!currentUser) throw makeError(401, 'UNAUTHORIZED', 'Please sign in.');
    const wixJobRecordId = String(payload.wixJobRecordId || '');
    const job = demoJobs.find((j) => j.wixRecordId === wixJobRecordId);
    if (!job) throw makeError(404, 'JOB_NOT_FOUND', 'Job listing not found.');
    if (demoApplications.some((a) => a.candidateId === currentUser.id && a.wixJobRecordId === wixJobRecordId)) {
      throw makeError(409, 'DUPLICATE_APPLICATION', 'You have already applied to this position.');
    }
    const now = new Date().toISOString();
    const record: ApplicationRecord = {
      applicationId: makeId('app'),
      candidateId: currentUser.id,
      candidateName: currentUser.fullName,
      candidateEmail: currentUser.email,
      wixJobRecordId: job.wixRecordId,
      jobId: job.jobId,
      jobTitleSnapshot: job.jobTitle,
      companyNameSnapshot: job.companyName,
      collegeId: currentUser.collegeId,
      resumeId: currentUser.resumeId,
      resumeName: String(payload.resumeName || currentUser.resumeName || 'Resume.pdf'),
      applicationStatus: 'Submitted',
      submissionSource: 'native',
      submittedAt: now,
      updatedAt: now,
    };
    demoApplications.unshift(record);
    demoNotifications.unshift({
      id: makeId('notif'),
      recipientUserId: currentUser.id,
      type: 'APPLICATION_SUBMITTED',
      title: `Applied — ${job.companyName}`,
      message: `Your application for ${job.jobTitle} (${job.jobId}) was submitted.`,
      relatedRoute: 'applications',
      read: false,
      createdAt: now,
    });
    demoSyncLogs.unshift({
      id: makeId('sync'),
      collectionName: 'Applications',
      sourceRecordId: record.applicationId,
      operation: 'UPSERT',
      status: 'SUCCESS',
      attemptedAt: now,
      detail: 'Demo backup journal recorded new application.',
    });
    return { application: record } as T;
  }

  // COLLEGE PORTAL
  if (pathname === '/college/dashboard' && method === 'GET') {
    if (!currentUser || currentUser.role !== 'college') {
      throw makeError(403, 'FORBIDDEN', 'College account required.');
    }
    const org = demoColleges.find((c) => c.collegeId === currentUser.collegeId) || demoColleges[0];
    const roster = demoStudents.filter((s) => s.collegeId === org.collegeId);
    const deptNames = Array.from(new Set(roster.map((s) => s.department))).sort();
    const departmentStats: DepartmentStat[] = deptNames.map((dept) => {
      const ds = roster.filter((s) => s.department === dept);
      const selected = ds.filter((s) => s.placementStatus === 'Placed').length;
      const shortlisted = ds.filter((s) => s.placementStatus === 'Shortlisted').length;
      const applicants = ds.filter((s) => s.applicationsCount > 0).length;
      return {
        department: dept,
        registeredStudents: ds.length,
        applicants,
        shortlistedStudents: shortlisted,
        selectedStudents: selected,
        placementPercentage: ds.length > 0 ? Math.round((selected / ds.length) * 100) : 0,
      };
    });
    const selectedTotal = roster.filter((s) => s.placementStatus === 'Placed').length;
    const drives = demoDrives.filter((d) => d.collegeId === org.collegeId);
    const res: CollegeDashboardData = {
      college: {
        collegeId: org.collegeId,
        institutionName: org.institutionName,
        officialEmail: org.officialEmail,
        representativeName: org.representativeName,
        representativeDesignation: org.representativeDesignation,
        institutionAddress: org.institutionAddress,
        verificationStatus: org.verificationStatus,
      },
      summary: {
        registeredStudents: roster.length,
        totalApplications: roster.reduce((sum, s) => sum + s.applicationsCount, 0),
        selectedStudents: selectedTotal,
        activeDrives: drives.filter((d) => d.driveStatus === 'Active').length,
        overallPlacementPercentage:
          roster.length > 0 ? Math.round((selectedTotal / roster.length) * 100) : 0,
      },
      departmentStats,
      drives,
    };
    return res as T;
  }

  if (pathname === '/college/students' && method === 'GET') {
    if (!currentUser || currentUser.role !== 'college') {
      throw makeError(403, 'FORBIDDEN', 'College account required.');
    }
    const items = demoStudents.filter((s) => s.collegeId === currentUser.collegeId);
    return { items } as T;
  }

  // ADMIN CONSOLE
  if (pathname === '/admin/overview' && method === 'GET') {
    if (!currentUser || currentUser.role !== 'admin') {
      throw makeError(403, 'FORBIDDEN', 'Admin account required.');
    }
    return {
      stats: {
        activeJobs: demoJobs.filter((j) => j.isOpen).length,
        totalApplications: demoApplications.length,
        verifiedColleges: demoColleges.filter((c) => c.verificationStatus === 'verified').length,
        pendingColleges: demoColleges.filter((c) => c.verificationStatus === 'pending').length,
      },
      applications: demoApplications,
      colleges: demoColleges,
      sync: {
        wixConnected: false,
        wixCollection: 'Jobswebsite',
        teableEnabled: false,
        logs: demoSyncLogs.slice(0, 25),
      },
    } as T;
  }

  const adminAppMatch = pathname.match(/^\/admin\/applications\/([^/]+)\/status$/);
  if (adminAppMatch && method === 'PATCH') {
    if (!currentUser || currentUser.role !== 'admin') {
      throw makeError(403, 'FORBIDDEN', 'Admin account required.');
    }
    const appRec = demoApplications.find((a) => a.applicationId === decodeURIComponent(adminAppMatch[1]));
    if (!appRec) throw makeError(404, 'NOT_FOUND', 'Application not found.');
    const nextStatus = String(payload.status || '') as ApplicationStatus;
    appRec.applicationStatus = nextStatus;
    appRec.updatedAt = new Date().toISOString();
    demoNotifications.unshift({
      id: makeId('notif'),
      recipientUserId: appRec.candidateId,
      type: 'STATUS_UPDATE',
      title: `${nextStatus} — ${appRec.companyNameSnapshot}`,
      message: `Your application for ${appRec.jobTitleSnapshot} (${appRec.jobId}) is now "${nextStatus}".`,
      relatedRoute: 'applications',
      read: false,
      createdAt: appRec.updatedAt,
    });
    demoSyncLogs.unshift({
      id: makeId('sync'),
      collectionName: 'Applications',
      sourceRecordId: appRec.applicationId,
      operation: 'UPSERT',
      status: 'SUCCESS',
      attemptedAt: appRec.updatedAt,
      detail: `Updated status to "${nextStatus}" in demo journal.`,
    });
    return { application: appRec } as T;
  }

  const adminCollegeMatch = pathname.match(/^\/admin\/colleges\/([^/]+)\/verification$/);
  if (adminCollegeMatch && method === 'PATCH') {
    if (!currentUser || currentUser.role !== 'admin') {
      throw makeError(403, 'FORBIDDEN', 'Admin account required.');
    }
    const org = demoColleges.find((c) => c.collegeId === decodeURIComponent(adminCollegeMatch[1]));
    if (!org) throw makeError(404, 'NOT_FOUND', 'College not found.');
    const nextStatus = payload.verificationStatus === 'verified' ? 'verified' : 'rejected';
    org.verificationStatus = nextStatus;
    for (const u of demoUsers) {
      if (u.collegeId === org.collegeId && u.role === 'college') {
        u.collegeVerified = nextStatus === 'verified';
      }
    }
    return { college: org } as T;
  }

  if (pathname === '/admin/sync/test-connections' && method === 'POST') {
    const diag: SyncDiagnosticsResult = {
      checkedAt: new Date().toISOString(),
      wix: {
        ok: true,
        mode: 'fallback',
        latencyMs: 2,
        recordCount: demoJobs.length,
        message: 'Running in Standalone Demo Mode with 7 preloaded roles.',
      },
      teable: {
        ok: true,
        mode: 'journal',
        latencyMs: 1,
        message: 'Running local Demo Backup Journal. Connect live Teable later when scaling up.',
      },
      secretsStatus: {
        WIX_API_KEY: false,
        WIX_SITE_ID: false,
        TEABLE_ENABLED: false,
        TEABLE_API_TOKEN: false,
        TEABLE_TABLE_APPLICATIONS: false,
        TEABLE_TABLE_JOBS: false,
      },
    };
    return diag as T;
  }

  if (pathname === '/admin/sync/reconcile' && method === 'POST') {
    const now = new Date().toISOString();
    demoSyncLogs.unshift({
      id: makeId('sync'),
      collectionName: 'AllCollections',
      sourceRecordId: `batch_${Date.now()}`,
      operation: 'RECONCILE',
      status: 'SUCCESS',
      attemptedAt: now,
      detail: `Reconciled ${demoJobs.length} jobs, ${demoApplications.length} applications, and ${demoColleges.length} colleges in Demo Mode.`,
    });
    return {
      reconciledAt: now,
      summary: {
        jobs: demoJobs.length,
        applications: demoApplications.length,
        colleges: demoColleges.length,
      },
      logs: demoSyncLogs.slice(0, 25),
    } as T;
  }

  throw makeError(404, 'NOT_FOUND', 'Demo endpoint not found.');
}
