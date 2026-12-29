const crypto = require('node:crypto');
const { config } = require('../config/env');
const { recordSecurityEvent } = require('./auditService');

const SESSION_COLLECTION = config.sessionCollection;

function hashValue(input) {
  if (!input) return '';
  return crypto.createHash('sha256').update(String(input)).digest('hex').slice(0, 16);
}

function generateSessionId() {
  return crypto.randomBytes(32).toString('hex');
}

async function createOrReplaceSession(
  firebaseAdmin,
  { uid, deviceInfo = {}, forceReplace = false, requestId = '' }
) {
  const db = firebaseAdmin.firestore();
  const ref = db.collection(SESSION_COLLECTION).doc(uid);
  const deviceLabel = String(deviceInfo.label || deviceInfo.platform || 'Unknown device').slice(0, 120);
  const deviceFingerprint = hashValue(deviceInfo.deviceId || deviceLabel);

  const outcome = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const existing = snap.exists ? snap.data() : null;
    const hasDifferentActiveSession =
      existing &&
      existing.activeSessionId &&
      existing.deviceFingerprint &&
      existing.deviceFingerprint !== deviceFingerprint;

    if (hasDifferentActiveSession && !forceReplace) {
      return {
        conflict: true,
        existingDeviceLabel: existing.deviceLabel || 'Another device',
        lastLoginAt: existing.lastLoginAt || '',
      };
    }

    const sessionId = generateSessionId();
    const nextVersion = Number(existing?.securityVersion || 0) + (hasDifferentActiveSession ? 1 : 0) || 1;
    const nowIso = new Date().toISOString();

    tx.set(
      ref,
      {
        uid,
        activeSessionId: sessionId,
        securityVersion: nextVersion,
        deviceLabel,
        devicePlatform: String(deviceInfo.platform || 'unknown').slice(0, 32),
        deviceFingerprint,
        lastLoginAt: nowIso,
        updatedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
        revokedAt: null,
      },
      { merge: true }
    );

    return {
      conflict: false,
      replaced: Boolean(hasDifferentActiveSession),
      sessionId,
      securityVersion: nextVersion,
      deviceLabel,
      lastLoginAt: nowIso,
    };
  });

  if (!outcome.conflict) {
    await recordSecurityEvent(firebaseAdmin, {
      actorUid: uid,
      eventType: outcome.replaced ? 'session_replaced' : 'session_created',
      targetResourceId: uid,
      requestId,
      result: 'success',
      metadata: { deviceLabel: outcome.deviceLabel, securityVersion: outcome.securityVersion },
    });
  }

  return outcome;
}

async function getSessionState(firebaseAdmin, uid) {
  const db = firebaseAdmin.firestore();
  const snap = await db.collection(SESSION_COLLECTION).doc(uid).get();
  if (!snap.exists) return null;
  return snap.data();
}

async function verifySession(firebaseAdmin, { uid, sessionId, authTimeSeconds }) {
  const state = await getSessionState(firebaseAdmin, uid);
  if (!state) return { valid: true, state: null };

  if (state.revokedAfterSeconds && authTimeSeconds && authTimeSeconds < state.revokedAfterSeconds) {
    return { valid: false, reason: 'SESSION_REVOKED' };
  }

  if (sessionId) {
    // A sign-in newer than the session that replaced this one is a new session
    // whose device still sends its old ID. Rejecting it would lock that device
    // out for good, because it needs this check to pass to get a new ID.
    const signedInSince = authTimeSeconds * 1000 > Date.parse(state.lastLoginAt);
    if (state.activeSessionId !== sessionId && !signedInSince) {
      return { valid: false, reason: 'SESSION_REPLACED' };
    }
  }

  return { valid: true, state };
}

async function logoutSession(firebaseAdmin, { uid, sessionId = '', fcmToken = '', requestId = '' }) {
  const db = firebaseAdmin.firestore();
  const ref = db.collection(SESSION_COLLECTION).doc(uid);

  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) return;
    const data = snap.data();
    if (!sessionId || data.activeSessionId === sessionId) {
      tx.set(
        ref,
        {
          activeSessionId: null,
          updatedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
    }
  });

  if (fcmToken) {
    // Without this the next person on a shared phone receives this account's messages.
    await require('./fcmService').removeDeviceToken(firebaseAdmin, { uid, token: fcmToken }).catch(() => {});
  }

  await recordSecurityEvent(firebaseAdmin, {
    actorUid: uid,
    eventType: 'logout',
    targetResourceId: uid,
    requestId,
    result: 'success',
  });
}

async function logoutAllDevices(firebaseAdmin, { uid, requestId = '' }) {
  const db = firebaseAdmin.firestore();
  const ref = db.collection(SESSION_COLLECTION).doc(uid);
  const nowSeconds = Math.floor(Date.now() / 1000);

  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const prevVersion = snap.exists ? Number(snap.data().securityVersion || 1) : 1;
    tx.set(
      ref,
      {
        uid,
        activeSessionId: null,
        securityVersion: prevVersion + 1,
        revokedAfterSeconds: nowSeconds,
        revokedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
        updatedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  });

  await firebaseAdmin.auth().revokeRefreshTokens(uid);

  // Clear all FCM device tokens for this user
  const tokensSnap = await db
    .collection(config.deviceTokensCollection)
    .where('uid', '==', uid)
    .get();
  if (!tokensSnap.empty) {
    const batch = db.batch();
    tokensSnap.docs.forEach((doc) => batch.delete(doc.ref));
    await batch.commit();
  }

  await recordSecurityEvent(firebaseAdmin, {
    actorUid: uid,
    eventType: 'logout_all_devices',
    targetResourceId: uid,
    requestId,
    result: 'success',
  });

  return { ok: true, revokedAfterSeconds: nowSeconds };
}

module.exports = {
  SESSION_COLLECTION,
  createOrReplaceSession,
  getSessionState,
  verifySession,
  logoutSession,
  logoutAllDevices,
};
