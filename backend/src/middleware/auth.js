const admin = require('firebase-admin');
const { config } = require('../config/env');
const { hasPermission } = require('../services/rbac');
const { verifySession } = require('../services/sessionService');
const { recordSecurityEvent } = require('../services/auditService');
const { collegeStatus } = require('../services/collegeStatus');
const { resolveAccess, isPrimaryEmail, can, refusal } = require('../services/adminAccess');

let adminInitialized = false;
const authenticated = new WeakMap();
const profileSnapshots = new WeakMap();
// Requests that requireAdmin allowed for the route they are on.
const authorizedAdmins = new WeakSet();
function requestProfile(req) { return profileSnapshots.get(req); }

function initFirebaseAdminIfConfigured() {
  if (admin.apps.length > 0) {
    adminInitialized = true;
    return true;
  }
  if (adminInitialized) return true;

  if (process.env.GOOGLE_APPLICATION_CREDENTIALS) {
    admin.initializeApp({
      credential: admin.credential.applicationDefault(),
      projectId: config.firebaseProjectId || undefined,
    });
    adminInitialized = true;
    return true;
  }

  return false;
}

function getFirebaseAdmin() {
  const serviceUnavailable = () => {
    const error = new Error('Firebase Admin credentials are required.');
    error.statusCode = 503;
    error.publicCode = 'FIREBASE_ADMIN_UNAVAILABLE';
    error.publicMessage = 'Authentication service is temporarily unavailable.';
    return error;
  };
  if (!config.firebaseProjectId) throw serviceUnavailable();

  try {
    if (initFirebaseAdminIfConfigured()) return admin;
    const hasCloudRuntime =
      process.env.K_SERVICE ||
      process.env.GOOGLE_CLOUD_PROJECT ||
      process.env.GCLOUD_PROJECT ||
      process.env.FIREBASE_CONFIG;
    if (!hasCloudRuntime) throw serviceUnavailable();
    admin.initializeApp({
      credential: admin.credential.applicationDefault(),
      projectId: config.firebaseProjectId,
    });
    adminInitialized = true;
    return admin;
  } catch (error) {
    if (error.statusCode === 503) throw error;
    throw serviceUnavailable();
  }
}

async function verifyFirebaseIdToken(token) {
  return getFirebaseAdmin().auth().verifyIdToken(token, true);
}

function adminAccessFor(decoded, profile) {
  return resolveAccess({ uid: decoded.uid || decoded.sub, email: decoded.email, emailVerified: decoded.email_verified === true, claims: decoded }, profile);
}

function resolveServerRole(decoded, profile = null) {
  const email = (decoded.email || '').trim().toLowerCase();
  const claimedRole = String(decoded.role || '').trim().toLowerCase();
  const access = adminAccessFor(decoded, profile);
  // Only a Super Admin whose account is fully set up has that role. The other
  // administrators can use nothing but the admin routes of their level.
  if (access) return access.level === 'super_admin' && access.active && access.state === 'active' ? 'superAdmin' : 'administrator';
  if (
    claimedRole === 'recruiter' ||
    config.recruiterEmails.includes(email) ||
    profile?.role === 'recruiter'
  ) {
    return 'recruiter';
  }
  if (claimedRole === 'college' || profile?.role === 'college') {
    return 'college';
  }
  return 'candidate';
}

function isMfaVerified(decoded) {
  const secondFactor = decoded?.firebase?.sign_in_second_factor;
  return Boolean(secondFactor && typeof secondFactor === 'string');
}

const SUSPENDED_READABLE_PATHS = new Set([
  '/profile',
  '/auth/me',
  '/auth/session',
  '/auth/logout',
  '/auth/logout-all',
  // Anyone may leave, whatever the state of their account.
  '/account/deletion',
]);
// The app reads this when it reopens. A suspended college must be told that it
// is suspended; an existing profile is returned unchanged.
const SUSPENDED_COLLEGE_PATHS = new Set(['/profile/bootstrap']);

async function requireFirebaseAuth(req, res, next) {
  if(authenticated.has(req))return next();
  const authHeader = req.headers.authorization || '';
  if (!authHeader.startsWith('Bearer ')) {
    return res.status(401).json({
      error: 'UNAUTHORIZED',
      message: 'Missing Bearer Firebase ID token.',
    });
  }
  const token = authHeader.slice(7).trim();
  if (!token) {
    return res.status(401).json({
      error: 'UNAUTHORIZED',
      message: 'Empty Bearer token.',
    });
  }

  let decoded;
  try {
    decoded = await verifyFirebaseIdToken(token);
  } catch (err) {
    if (err.statusCode === 503) return next(err);
    require('../services/requestErrors').logFailure(err,req,'FIREBASE_VERIFY');
    if ([
      'app/invalid-credential', 'app/network-error', 'app/network-timeout',
      'auth/insufficient-permission', 'auth/internal-error', 'auth/invalid-credential',
      'auth/project-not-found', 'auth/configuration-not-found',
    ].includes(err.code)) {
      return res.status(503).json({
        error: 'AUTH_SERVICE_UNAVAILABLE',
        message: 'Sign-in is temporarily unavailable. Please try again later.',
      });
    }
    if (err.code === 'auth/user-disabled') {
      return res.status(403).json({
        error: 'ACCOUNT_SUSPENDED',
        message: 'Your account has been suspended. Contact support.',
      });
    }
    if (err.code === 'auth/id-token-revoked') {
      return res.status(401).json({
        error: 'TOKEN_REVOKED',
        message: 'Session has been revoked. Please sign in again.',
      });
    }
    if (err.code === 'auth/id-token-expired') {
      return res.status(401).json({
        error: 'TOKEN_EXPIRED',
        message: 'Session expired. Please sign in again.',
      });
    }
    return res.status(401).json({
      error: 'INVALID_TOKEN',
      message: 'Firebase ID token verification failed.',
    });
  }

  const email = (decoded.email || '').trim().toLowerCase();
  if (email.endsWith('@voltare.example')) {
    return res.status(403).json({
      error: 'DEMO_BLOCKED_IN_PRODUCTION',
      message: 'Demo accounts are rejected on production endpoints.',
    });
  }

  const firebaseAdmin = getFirebaseAdmin();
  let profile = null;
  try {
    const db = firebaseAdmin.firestore();
    const doc = await db.collection(config.profileCollection).doc(decoded.uid).get();
    profile = doc.exists ? doc.data() : null;
    profileSnapshots.set(req,doc);
  } catch (_err) {
    require('../services/requestErrors').logFailure(_err,req,'FIRESTORE_READ');
    return res.status(503).json({error:'PROFILE_LOOKUP_FAILED',message:'Unable to verify account status.'});
  }

  if (isPrimaryEmail(email, decoded.email_verified) && !profile?.adminAccess?.primary) {
    try {
      profile = await require('../services/administrators').claimPrimary(firebaseAdmin, { uid: decoded.uid, email, name: decoded.name || '' }) || profile;
    } catch (error) {
      require('../services/requestErrors').logFailure(error, req, 'PRIMARY_ADMIN');
      return res.status(503).json({error:'PROFILE_LOOKUP_FAILED',message:'Unable to verify account status.'});
    }
  }

  const role = resolveServerRole(decoded, profile);
  const access = adminAccessFor(decoded, profile);
  const signInProvider = decoded.firebase?.sign_in_provider || 'password';

  // Enforce provider restriction for colleges (cannot use Google Sign-In)
  if (role === 'college' && signInProvider === 'google.com') {
    await recordSecurityEvent(firebaseAdmin, {
      actorUid: decoded.uid,
      eventType: 'access_denied',
      targetResourceId: req.originalUrl,
      requestId: req.requestId || '',
      result: 'denied',
      reason: 'college_google_provider_blocked',
    });
    return res.status(403).json({
      error: 'COLLEGE_GOOGLE_DISABLED',
      message: 'College accounts sign in with email and password. Use Forgot Password to set one if you signed up with Google.',
    });
  }

  // Verify single-active-session and revocation timestamp
  const sessionId = String(req.headers['x-voltare-session-id'] || '').trim();
  try {
    const sessionCheck = await verifySession(firebaseAdmin, {
      uid: decoded.uid,
      sessionId,
      authTimeSeconds: decoded.auth_time,
    });
    if (!sessionCheck.valid) {
      return res.status(401).json({
        error: sessionCheck.reason || 'SESSION_INVALIDATED',
        message: 'Your session is no longer active. Please sign in again.',
      });
    }
  } catch (_sessionErr) {
    require('../services/requestErrors').logFailure(_sessionErr,req,'FIRESTORE_SESSION');
    return res.status(503).json({error:'SESSION_LOOKUP_FAILED',message:'Unable to verify session.'});
  }

  const accountStatus = String(
    profile?.accountStatus || profile?.status || 'active'
  ).toLowerCase();
  const isSuspended = accountStatus === 'suspended' || accountStatus === 'inactive';

  req.user = {
    uid: decoded.uid,
    email,
    emailVerified: decoded.email_verified === true,
    name: decoded.name || '',
    role,
    fullName: profile?.fullName || decoded.name || '',
    signInProvider,
    mfaVerified: isMfaVerified(decoded),
    accountStatus: isSuspended ? 'suspended' : 'active',
    collegeApprovalStatus:
      role === 'college'
        ? collegeStatus(profile, decoded.email_verified === true)
        : '',
    institutionId: profile?.institutionId || '',
    authTime: decoded.auth_time || 0,
    ...(access ? { adminAccess: access, adminLevel: access.level } : {}),
  };

  if (isSuspended && !SUSPENDED_READABLE_PATHS.has(req.path) &&
      !(role === 'college' && SUSPENDED_COLLEGE_PATHS.has(req.path))) {
    return res.status(403).json({
      error: 'ACCOUNT_SUSPENDED',
      message: 'Access Restricted. Your account has been suspended.',
    });
  }

  authenticated.set(req,decoded);
  return next();
}

function requirePermission(permission) {
  return (req, res, next) => {
    if (!req.user) {
      return res.status(401).json({
        error: 'UNAUTHORIZED',
        message: 'Authentication required.',
      });
    }
    if (!authorizedAdmins.has(req) && !hasPermission(req.user.role, permission)) {
      return res.status(403).json({
        error: 'FORBIDDEN',
        message: 'You do not have permission to perform this action.',
      });
    }
    return next();
  };
}

function requireMfa(req, res, next) {
  if (!config.requireMfaForPrivileged) return next();
  const role = req.user?.role;
  if (['superAdmin', 'administrator', 'recruiter'].includes(role) && !req.user?.mfaVerified) {
    return res.status(403).json({
      error: 'MFA_REQUIRED',
      message: 'Multi-factor authentication is required for this account.',
    });
  }
  return next();
}

function requireAdminOrRecruiter(req, res, next) {
  const role = req.user?.role;
  if (role !== 'superAdmin' && role !== 'recruiter' && !(role === 'administrator' && can(req.user.adminAccess, 'jobs'))) {
    return res.status(403).json({
      error: 'FORBIDDEN',
      message: 'Administrator or Recruiter role required.',
    });
  }
  return requireMfa(req, res, next);
}

/** Decides by level and module for the route the request is on: services/adminAccess.js. */
async function requireAdmin(req, res, next) {
  const access = req.user?.adminAccess;
  const refused = refusal(access, req);
  if (refused) {
    const [error, message] = refused;
    if (access) {
      await recordSecurityEvent(getFirebaseAdmin(), {
        actorUid: req.user.uid, eventType: 'access_denied', targetResourceId: `${req.method} ${req.path}`,
        requestId: req.requestId || '', result: 'denied', reason: error.toLowerCase(),
      }).catch((failure) => require('../services/requestErrors').logFailure(failure, req, 'AUDIT'));
    }
    return res.status(403).json({ error, message });
  }
  authorizedAdmins.add(req);
  return requireMfa(req, res, next);
}

function requireBrowserOrigin(req, res, next) {
  const origin = req.headers.origin;
  if (!origin || !config.allowedOrigins.includes(origin)) {
    return res.status(403).json({
      error: 'WEB_ORIGIN_REQUIRED',
      message: 'Administrative APIs are available only from an approved web origin.',
    });
  }
  return next();
}

const COLLEGE_BLOCKED = {
  awaiting_email_verification: ['EMAIL_UNVERIFIED', 'Verify your email address to send your registration for review.'],
  pending: ['COLLEGE_APPROVAL_PENDING', 'Your college registration is awaiting administrator approval.'],
  needs_info: ['COLLEGE_INFO_REQUIRED', 'The Voltare administrator needs more information about your registration.'],
  rejected: ['COLLEGE_REJECTED', 'Your college registration was rejected. Contact the Voltare administrator.'],
  suspended: ['COLLEGE_SUSPENDED', 'Your college access has been suspended. Contact the Voltare administrator.'],
};

async function requireApprovedCollege(req, res, next) {
  if (!req.user?.uid) {
    return res.status(401).json({
      error: 'UNAUTHORIZED',
      message: 'Authentication required.',
    });
  }

  try {
    const doc = requestProfile(req) || await getFirebaseAdmin()
      .firestore()
      .collection(config.profileCollection)
      .doc(req.user.uid)
      .get();
    const profile = doc.exists ? doc.data() : null;
    if (!profile || profile.role !== 'college') {
      return res.status(403).json({
        error: 'FORBIDDEN',
        message: 'Approved college role required.',
      });
    }
    const status = collegeStatus(profile, req.user.emailVerified);
    if (status !== 'approved' || !req.user.emailVerified || !profile.institutionId) {
      const [error, message] = COLLEGE_BLOCKED[status] || COLLEGE_BLOCKED.pending;
      return res.status(403).json({ error, message });
    }
    req.user.role = 'college';
    req.user.collegeApprovalStatus = 'approved';
    req.user.institutionId = profile.institutionId || '';
    return next();
  } catch (err) {
    return next(err);
  }
}

module.exports = {
  requestProfile,
  requireFirebaseAuth,
  requirePermission,
  requireMfa,
  requireAdminOrRecruiter,
  requireAdmin,
  requireApprovedCollege,
  requireBrowserOrigin,
  getFirebaseAdmin,
  verifyFirebaseIdToken,
  resolveServerRole,
};
