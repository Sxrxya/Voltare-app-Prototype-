const crypto = require('node:crypto');
const { config } = require('../config/env');

const AUDIT_COLLECTION = config.auditCollection;

function sanitizeMetadata(metadata) {
  if (!metadata || typeof metadata !== 'object') return {};
  const blocked = new Set([
    'password',
    'otp',
    'token',
    'idToken',
    'refreshToken',
    'privateKey',
    'secret',
    'contentBase64',
  ]);
  const clean = {};
  for (const [key, value] of Object.entries(metadata)) {
    if (blocked.has(key)) continue;
    if (typeof value === 'string') {
      clean[key] = value.slice(0, 240);
    } else if (typeof value === 'number' || typeof value === 'boolean') {
      clean[key] = value;
    }
  }
  return clean;
}

function buildSecurityEvent(firebaseAdmin, payload) {
  const eventId = payload.eventId || crypto.randomUUID();
  return {
    eventId,
    actorUid: payload.actorUid || 'system',
    eventType: payload.eventType || 'unknown',
    targetResourceId: payload.targetResourceId || '',
    previousStatus: payload.previousStatus || '',
    newStatus: payload.newStatus || '',
    requestId: payload.requestId || '',
    result: payload.result || 'success',
    reason: payload.reason ? String(payload.reason).slice(0, 300) : '',
    metadata: sanitizeMetadata(payload.metadata),
    timestamp: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
  };
}

async function recordSecurityEvent(firebaseAdmin, payload) {
  try {
    const db = firebaseAdmin.firestore();
    const record = buildSecurityEvent(firebaseAdmin, payload);
    await db.collection(AUDIT_COLLECTION).doc(record.eventId).set(record);
    return record.eventId;
  } catch (_err) {
    // Audit logging must not leak credentials or crash non-critical paths
    return null;
  }
}

module.exports = {
  AUDIT_COLLECTION,
  buildSecurityEvent,
  recordSecurityEvent,
};
