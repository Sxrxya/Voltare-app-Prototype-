const path = require('path');
const dotenv = require('dotenv');

dotenv.config({ path: path.resolve(__dirname, '../../.env') });

function parseCsvList(raw) {
  return (raw || '')
    .split(',')
    .map((s) => s.trim().toLowerCase())
    .filter(Boolean);
}

const config = {
  port: Number(process.env.PORT || 3000),
  wixApiKey: (process.env.WIX_API_KEY || '').trim(),
  wixSiteId: (process.env.WIX_SITE_ID || '').trim(),
  wixCollection: (process.env.WIX_COLLECTION || 'Jobswebsite').trim(),
  firebaseProjectId: (process.env.FIREBASE_PROJECT_ID || '').trim(),
  allowedOrigins: (process.env.ALLOWED_ORIGINS || 'http://localhost:3000')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean),
  adminEmails: parseCsvList(process.env.ADMIN_EMAILS),
  recruiterEmails: parseCsvList(process.env.RECRUITER_EMAILS),
  collegeAllowedDomains: parseCsvList(process.env.COLLEGE_ALLOWED_DOMAINS),
  profileCollection:
    (process.env.FIREBASE_PROFILE_COLLECTION || 'userProfiles').trim() ||
    'userProfiles',
  adminActivityCollection:
    (process.env.ADMIN_ACTIVITY_COLLECTION || 'adminActivityLogs').trim() ||
    'adminActivityLogs',
  deviceTokensCollection:
    (process.env.DEVICE_TOKENS_COLLECTION || 'deviceTokens').trim() ||
    'deviceTokens',
  cacheTtlMs: Number(process.env.JOBS_CACHE_TTL_MS || 60000),
  wixTimeoutMs: Number(process.env.WIX_TIMEOUT_MS || 10000),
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
