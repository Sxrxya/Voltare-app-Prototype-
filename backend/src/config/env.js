const path = require('path');
const dotenv = require('dotenv');

dotenv.config({ path: path.resolve(__dirname, '../../.env') });

function parseCsvList(raw) {
  return (raw || '')
    .split(',')
    .map((s) => s.trim().toLowerCase())
    .filter(Boolean);
}

function positiveSeconds(name, fallback) {
  const n=Number(process.env[name]);
  return Number.isFinite(n)&&n>0?Math.max(1,Math.min(3600,Math.floor(n))):fallback;
}
const config = {
  redisUrl: (process.env.REDIS_URL || '').trim(),
  cachePrefix: 'voltare:'+(process.env.CACHE_NAMESPACE || process.env.NODE_ENV || 'development').replace(/[^a-zA-Z0-9_-]/g,'')+':v1',
  redisConnectTimeoutMs: 1500,
  redisCommandTimeoutMs: 200,
  cacheLog: process.env.CACHE_LOG === 'true',
  rolesCacheTtl: positiveSeconds('ROLES_CACHE_TTL_SECONDS',30),
  blogsCacheTtl: positiveSeconds('BLOGS_CACHE_TTL_SECONDS',120),
  port: Number(process.env.PORT || 3000),
  wixApiKey: (process.env.WIX_API_KEY || '').trim(),
  wixSiteId: (process.env.WIX_SITE_ID || '').trim(),
  wixCollection: (process.env.WIX_COLLECTION || 'Jobswebsite').trim(),
  firebaseProjectId: (process.env.FIREBASE_PROJECT_ID || '').trim(),
  allowedOrigins: [...new Set([
    ...(process.env.FIREBASE_PROJECT_ID?.trim()==='voltare-app' ? ['https://voltare-app.web.app','https://voltare-app.firebaseapp.com'] : []),
    ...(process.env.ALLOWED_ORIGINS || 'http://localhost:3000')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean)])],
  adminEmails: parseCsvList(process.env.ADMIN_EMAILS),
  // Becomes the primary Super Admin on the first verified sign-in; from then on
  // the saved UID counts, not the address (services/administrators.js).
  primaryAdminEmail: (process.env.PRIMARY_ADMIN_EMAIL ?? 'suriya@voltare.in').trim().toLowerCase(),
  adminUids: (process.env.ADMIN_UIDS || '').split(',').map((uid) => uid.trim()).filter(Boolean),
  recruiterEmails: parseCsvList(process.env.RECRUITER_EMAILS),
  collegeAllowedDomains: parseCsvList(process.env.COLLEGE_ALLOWED_DOMAINS || 'ac.in,edu.in,edu'),
  profileCollection:
    (process.env.FIREBASE_PROFILE_COLLECTION || 'userProfiles').trim() ||
    'userProfiles',
  adminActivityCollection:
    (process.env.ADMIN_ACTIVITY_COLLECTION || 'adminActivityLogs').trim() ||
    'adminActivityLogs',
  sessionCollection:
    (process.env.SESSION_COLLECTION || 'userSessions').trim() || 'userSessions',
  auditCollection:
    (process.env.SECURITY_AUDIT_COLLECTION || 'securityAuditLogs').trim() ||
    'securityAuditLogs',
  deviceTokensCollection:
    (process.env.DEVICE_TOKENS_COLLECTION || 'deviceTokens').trim() ||
    'deviceTokens',
  requireMfaForPrivileged:
    String(process.env.REQUIRE_MFA_FOR_PRIVILEGED || 'false').toLowerCase() === 'true',
  // Both stay off in production until management approves the policy pages and
  // the retention period: flutter_app/docs/account-deletion.md
  accountDeletionEnabled: process.env.ACCOUNT_DELETION_ENABLED === 'true',
  retentionApproved: process.env.RETENTION_APPROVED === 'true',
  retentionMonths: Math.min(60, Math.max(1, Math.floor(Number(process.env.RETENTION_MONTHS)) || 12)),
  retentionPreselected: process.env.RETENTION_CONSENT_PRESELECTED !== 'false',
  retentionPolicyVersion: (process.env.RETENTION_POLICY_VERSION || 'draft').trim(),
  nodeEnv: (process.env.NODE_ENV || 'development').trim(),
  cacheTtlMs: positiveSeconds('JOBS_CACHE_TTL_SECONDS', Math.max(1,Math.min(3600,Math.ceil(Number(process.env.JOBS_CACHE_TTL_MS)||60000)/1000)))*1000,
  wixTimeoutMs: Number(process.env.WIX_TIMEOUT_MS || 10000),
  teableBaseUrl: (process.env.TEABLE_BASE_URL || 'https://app.teable.ai')
    .trim()
    .replace(/\/$/, ''),
  teableBaseId: (process.env.TEABLE_BASE_ID || '').trim(),
  teableTableAppAccounts: (process.env.TEABLE_TABLE_APP_ACCOUNTS || '').trim(),
  teableApiToken: (process.env.TEABLE_API_TOKEN || '').trim(),
  teableApplicationsBaseId: (process.env.TEABLE_APPLICATIONS_BASE_ID || '').trim(),
  teableTableApplications: (process.env.TEABLE_TABLE_APPLICATIONS || '').trim(),
  teableApplicationsApiToken: (process.env.TEABLE_APPLICATIONS_API_TOKEN || '').trim(),
  teableReadApiToken: (process.env.TEABLE_READ_API_TOKEN || '').trim(),
  teableWriteApiToken: (process.env.TEABLE_WRITE_API_TOKEN || '').trim(),
  teableTableRoles: process.env.TEABLE_TABLE_ROLES?.trim() || 'tblbZoYPRJX9a974Ksn',
  teableRolesViewId: process.env.TEABLE_ROLES_VIEW_ID?.trim() || 'viwQtj42QZMwjHWNWgc',
  teableRoleTitleFieldId: process.env.TEABLE_ROLE_TITLE_FIELD_ID?.trim() || 'fldnhByP5CIsVJ1Vfoj',
  teableRoleJobIdFieldId: process.env.TEABLE_ROLE_JOB_ID_FIELD_ID?.trim() || 'fldJpB3GAcNfJxA2KIK',
  teableRoleStatusFieldId: process.env.TEABLE_ROLE_STATUS_FIELD_ID?.trim() || 'fldXhx1a5kyySX0vPwF',
  teableAttachmentHosts: parseCsvList(process.env.TEABLE_ATTACHMENT_HOSTS || 's3.us-west-2.amazonaws.com'),
};

function validateEnv() {
  const missing = [];
  if (!config.wixApiKey) missing.push('WIX_API_KEY');
  if (!config.wixSiteId) missing.push('WIX_SITE_ID');
  if (!config.wixCollection) missing.push('WIX_COLLECTION');
  if (!config.firebaseProjectId) missing.push('FIREBASE_PROJECT_ID');
  if (missing.length > 0) {
    throw new Error(`Missing required backend environment variables: ${missing.join(', ')}`);
  }
}

module.exports = { config, validateEnv };
