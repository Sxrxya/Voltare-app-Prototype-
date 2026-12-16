export type UserRole = 'candidate' | 'college' | 'admin';

export type ApplicationStatus =
  | 'Submitted'
  | 'Under Review'
  | 'Shortlisted'
  | 'Interview Scheduled'
  | 'Selected'
  | 'Rejected';

export interface AuthUser {
  id: string;
  email: string;
  phone?: string;
  role: UserRole;
  fullName: string;
  collegeId?: string;
  collegeName?: string;
  collegeVerified?: boolean;
  department?: string;
  graduationYear?: number;
  linkedinUrl?: string;
  resumeId?: string;
  resumeName?: string;
}

export interface JobDescriptionSection {
  heading: string;
  paragraphs?: string[];
  bullets?: string[];
}

export interface JobRecord {
  wixRecordId: string;
  jobId: string;
  jobTitle: string;
  companyName: string;
  domain: string;
  location: string;
  jobType: string;
  compensation?: string;
  experience?: string;
  summary: string;
  sections: JobDescriptionSection[];
  applyLink: string;
  isApplyLinkValid: boolean;
  isOpen: boolean;
  closingDate: string;
  postedAt: string;
  source: 'wix_cms' | 'seed_catalog';
}

export interface ApplicationRecord {
  applicationId: string;
  candidateId: string;
  candidateName: string;
  candidateEmail: string;
  wixJobRecordId: string;
  jobId: string;
  jobTitleSnapshot: string;
  companyNameSnapshot: string;
  collegeId?: string;
  resumeId?: string;
  resumeName: string;
  applicationStatus: ApplicationStatus;
  submissionSource: 'native' | 'external_confirmed';
  submittedAt: string;
  updatedAt: string;
}

export interface StudentRecord {
  studentId: string;
  candidateId: string;
  collegeId: string;
  fullName: string;
  email: string;
  department: string;
  graduationYear: number;
  cgpa: string;
  placementStatus: 'Placed' | 'Shortlisted' | 'Applied' | 'Unplaced';
  applicationsCount: number;
  placedCompany?: string;
}

export interface CampusDrive {
  driveId: string;
  driveTitle: string;
  collegeId: string;
  companyPartner: string;
  eligibleDepartments: string[];
  driveDate: string;
  registrationDeadline: string;
  driveStatus: 'Active' | 'Upcoming' | 'Completed';
  associatedJobIds: string[];
  registeredCount: number;
  description: string;
}

export interface DepartmentStat {
  department: string;
  registeredStudents: number;
  applicants: number;
  shortlistedStudents: number;
  selectedStudents: number;
  placementPercentage: number;
}

export interface CollegeDashboardData {
  college: {
    collegeId: string;
    institutionName: string;
    officialEmail: string;
    representativeName: string;
    representativeDesignation: string;
    institutionAddress: string;
    verificationStatus: 'verified' | 'pending' | 'rejected';
  };
  summary: {
    registeredStudents: number;
    totalApplications: number;
    selectedStudents: number;
    activeDrives: number;
    overallPlacementPercentage: number;
  };
  departmentStats: DepartmentStat[];
  drives: CampusDrive[];
}

export interface CollegeOrgRecord {
  collegeId: string;
  institutionName: string;
  officialEmail: string;
  contactNumber: string;
  representativeName: string;
  representativeDesignation: string;
  institutionAddress: string;
  verificationStatus: 'verified' | 'pending' | 'rejected';
  createdAt: string;
}

export interface NotificationItem {
  id: string;
  recipientUserId: string;
  type: string;
  title: string;
  message: string;
  relatedRoute?: string;
  read: boolean;
  createdAt: string;
}

export interface SyncLogEvent {
  id: string;
  collectionName: string;
  sourceRecordId: string;
  operation: 'UPSERT' | 'RECONCILE';
  status: 'SUCCESS' | 'QUEUED' | 'FAILED';
  attemptedAt: string;
  detail: string;
}

export interface ResumeMetadata {
  resumeId: string;
  ownerId: string;
  fileName: string;
  mimeType: string;
  sizeBytes: number;
  uploadedAt: string;
}

export interface SyncDiagnosticsResult {
  checkedAt: string;
  wix: {
    ok: boolean;
    mode: 'live' | 'fallback';
    latencyMs: number;
    recordCount: number;
    message: string;
  };
  teable: {
    ok: boolean;
    mode: 'live' | 'journal';
    latencyMs: number;
    message: string;
  };
  secretsStatus: {
    WIX_API_KEY: boolean;
    WIX_SITE_ID: boolean;
    TEABLE_ENABLED: boolean;
    TEABLE_API_TOKEN: boolean;
    TEABLE_TABLE_APPLICATIONS: boolean;
    TEABLE_TABLE_JOBS: boolean;
  };
}

