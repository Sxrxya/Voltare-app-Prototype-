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
  };
}

function resolveServerRole(decoded) {
  const email = (decoded.email || '').trim().toLowerCase();
  if (decoded.role === 'superAdmin' || config.adminEmails.includes(email)) {
    return 'superAdmin';
  }
  if (decoded.role === 'recruiter' || config.recruiterEmails.includes(email)) {
    return 'recruiter';
  }
  return 'candidate';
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
      name: decoded.name || '',
      role: resolveServerRole(decoded),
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

module.exports = {
  requireFirebaseAuth,
  requireAdminOrRecruiter,
  verifyFirebaseIdToken,
  resolveServerRole,
};
