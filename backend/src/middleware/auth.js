const crypto = require('crypto');
const admin = require('firebase-admin');
const { config } = require('../config/env');

let adminInitialized = false;
let certCache = { certs: null, expiresAt: 0 };

function initFirebaseAdminIfConfigured() {
  if (adminInitialized) return true;
  if (admin.apps.length > 0) {
    adminInitialized = true;
    return true;
  }
  const hasCreds = Boolean(
    process.env.GOOGLE_APPLICATION_CREDENTIALS ||
      (process.env.FIREBASE_CLIENT_EMAIL && process.env.FIREBASE_PRIVATE_KEY)
  );
  if (!hasCreds) return false;

  if (process.env.FIREBASE_CLIENT_EMAIL && process.env.FIREBASE_PRIVATE_KEY) {
    admin.initializeApp({
      credential: admin.credential.cert({
        projectId: config.firebaseProjectId,
        clientEmail: process.env.FIREBASE_CLIENT_EMAIL,
        privateKey: process.env.FIREBASE_PRIVATE_KEY.replace(/\\n/g, '\n'),
      }),
      projectId: config.firebaseProjectId,
    });
  } else {
    admin.initializeApp({ projectId: config.firebaseProjectId });
  }
  adminInitialized = true;
  return true;
}

async function fetchGooglePublicCerts() {
  const now = Date.now();
  if (certCache.certs && now < certCache.expiresAt) {
    return certCache.certs;
  }
  const res = await fetch(
    'https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com',
    { signal: AbortSignal.timeout(5000) }
  );
  if (!res.ok) {
    throw new Error(`Failed to fetch Firebase public certificates (${res.status})`);
  }
  const cacheControl = res.headers.get('cache-control') || '';
  const maxAgeMatch = cacheControl.match(/max-age=(\d+)/i);
  const ttlMs = maxAgeMatch ? Number(maxAgeMatch[1]) * 1000 : 3600000;
  const certs = await res.json();
  certCache = { certs, expiresAt: now + ttlMs };
  return certs;
}

function decodeBase64UrlJson(segment) {
  const padded = segment.replace(/-/g, '+').replace(/_/g, '/');
  return JSON.parse(Buffer.from(padded, 'base64').toString('utf8'));
}

async function verifyFirebaseIdToken(token) {
  if (initFirebaseAdminIfConfigured()) {
    return admin.auth().verifyIdToken(token, true);
  }
  try {
    return await getFirebaseAdmin().auth().verifyIdToken(token, true);
  } catch (err) {
    if (err.statusCode !== 503) throw err;
  }

  // Fallback RS256 verification against Google's official securetoken X.509 certs
  const parts = token.split('.');
  if (parts.length !== 3) {
    throw new Error('Malformed JWT');
  }
  const [headerB64, payloadB64, sigB64] = parts;
  const header = decodeBase64UrlJson(headerB64);
  const payload = decodeBase64UrlJson(payloadB64);

  if (header.alg !== 'RS256' || !header.kid) {
    throw new Error('Unsupported JWT algorithm or missing kid');
  }

  const certs = await fetchGooglePublicCerts();
  const cert = certs[header.kid];
  if (!cert) {
    throw new Error('Unknown signing key id');
  }

  const verifier = crypto.createVerify('RSA-SHA256');
  verifier.update(`${headerB64}.${payloadB64}`);
  verifier.end();

  const signature = Buffer.from(sigB64.replace(/-/g, '+').replace(/_/g, '/'), 'base64');
  if (!verifier.verify(cert, signature)) {
    throw new Error('Invalid token signature');
  }

  const nowSec = Math.floor(Date.now() / 1000);
  const expectedIssuer = `https://securetoken.google.com/${config.firebaseProjectId}`;
  if (payload.aud !== config.firebaseProjectId || payload.iss !== expectedIssuer) {
    throw new Error('Token audience or issuer mismatch');
  }
  if (!payload.sub || typeof payload.sub !== 'string') {
    throw new Error('Missing token subject');
  }
  if (typeof payload.exp !== 'number' || payload.exp <= nowSec) {
    throw new Error('Token expired');
  }
  if (typeof payload.iat !== 'number' || payload.iat > nowSec + 300) {
    throw new Error('Invalid token issued-at timestamp');
  }

  return {
    uid: payload.sub,
    email: payload.email || '',
    name: payload.name || '',
    role: payload.role,
    name: payload.name || '',
    email_verified: payload.email_verified === true,
  };
}

function resolveServerRole(decoded) {
  const email = (decoded.email || '').trim().toLowerCase();
  const claimedRole = String(decoded.role || '').trim().toLowerCase();
  const isAllowlistedAdmin =
    decoded.email_verified === true && config.adminEmails.includes(email);
  if (
    decoded.admin === true ||
    ['admin', 'superadmin', 'super_admin'].includes(claimedRole) ||
    config.adminUids.includes(decoded.uid || decoded.sub) ||
    isAllowlistedAdmin
  ) {
    return 'superAdmin';
  }
  if (claimedRole === 'recruiter' || config.recruiterEmails.includes(email)) {
    return 'recruiter';
  }
  return 'candidate';
}

function getFirebaseAdmin() {
  const serviceUnavailable = () => {
    const error = new Error('Firebase Admin credentials are required.');
    error.statusCode = 503;
    error.publicCode = 'FIREBASE_ADMIN_UNAVAILABLE';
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

async function requireFirebaseAuth(req, res, next) {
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

  try {
    const decoded = await verifyFirebaseIdToken(token);
    const email = (decoded.email || '').trim().toLowerCase();
    if (email.endsWith('@voltare.example')) {
      return res.status(403).json({
        error: 'DEMO_BLOCKED_IN_PRODUCTION',
        message: 'Demo accounts are rejected on production endpoints.',
      });
    }
    req.user = {
      uid: decoded.uid,
      email,
      emailVerified: decoded.email_verified === true,
      name: decoded.name || '',
      role: resolveServerRole(decoded),
      fullName: decoded.name || '',
    };
    return next();
  } catch (err) {
    return res.status(401).json({
      error: 'INVALID_TOKEN',
      message: 'Firebase ID token verification failed.',
    });
  }
}

function requireAdminOrRecruiter(req, res, next) {
  const role = req.user?.role;
  if (role !== 'superAdmin' && role !== 'recruiter') {
    return res.status(403).json({
      error: 'FORBIDDEN',
      message: 'Administrator or Recruiter role required.',
    });
  }
  return next();
}

async function requireAdmin(req, res, next) {
  if (req.user?.role !== 'superAdmin') {
    return res.status(403).json({
      error: 'FORBIDDEN',
      message: 'Administrator role required.',
    });
  }

  try {
    const token = (req.headers.authorization || '').slice(7).trim();
    const decoded = await getFirebaseAdmin().auth().verifyIdToken(token, true);
    const role = resolveServerRole(decoded);
    if (role !== 'superAdmin') {
      return res.status(403).json({
        error: 'FORBIDDEN',
        message: 'Administrator role required.',
      });
    }

    req.user = {
      uid: decoded.uid,
      email: (decoded.email || '').trim().toLowerCase(),
      role,
      fullName: decoded.name || '',
    };
    return next();
  } catch (err) {
    if (err.statusCode === 503) return next(err);
    return res.status(401).json({
      error: 'INVALID_TOKEN',
      message: 'Firebase ID token verification failed.',
    });
  }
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

async function requireApprovedCollege(req, res, next) {
  if (!req.user?.uid) {
    return res.status(401).json({
      error: 'UNAUTHORIZED',
      message: 'Authentication required.',
    });
  }

  try {
    const doc = await getFirebaseAdmin()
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
    const status = String(profile.collegeApprovalStatus || 'pending').toLowerCase();
    if (status !== 'approved') {
      return res.status(403).json({
        error: status === 'rejected' ? 'COLLEGE_REJECTED' : 'COLLEGE_APPROVAL_PENDING',
        message:
          status === 'rejected'
            ? 'Your college registration was rejected. Contact the Voltare administrator.'
            : 'Your college registration is awaiting administrator approval.',
      });
    }
    req.user.role = 'college';
    req.user.collegeApprovalStatus = 'approved';
    return next();
  } catch (err) {
    return next(err);
  }
}

module.exports = {
  requireFirebaseAuth,
  requireAdminOrRecruiter,
  requireAdmin,
  requireApprovedCollege,
  requireBrowserOrigin,
  getFirebaseAdmin,
  verifyFirebaseIdToken,
  resolveServerRole,
};
