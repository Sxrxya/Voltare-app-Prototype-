const crypto = require('crypto');
const { config } = require('../config/env');

const DEVICE_TOKENS_COLLECTION = config.deviceTokensCollection;
const INVALID_TOKEN_CODES = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
]);

function tokenDocId(token) {
  return crypto.createHash('sha256').update(String(token)).digest('hex');
}

function buildCollegeApprovalNotification(status) {
  if (status === 'approved') {
    return {
      title: 'College Registration Approved',
      body: 'Your college registration has been approved. You can now access the Voltare College dashboard.',
      data: {
        type: 'COLLEGE_APPROVED',
        route: '/college',
        audience: 'college',
      },
    };
  }
  return {
    title: 'College Registration Rejected',
    body: 'Your college registration was rejected. Contact the Voltare administrator for next steps.',
    data: {
      type: 'COLLEGE_REJECTED',
      route: '/college',
      audience: 'college',
    },
  };
}

async function registerDeviceToken(firebaseAdmin, { uid, role, token, platform }) {
  const db = firebaseAdmin.firestore();
  const ref = db.collection(DEVICE_TOKENS_COLLECTION).doc(tokenDocId(token));
  await ref.set({
    uid,
    role,
    token,
    platform,
    updatedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
  });
  return ref.id;
}

async function removeDeviceToken(firebaseAdmin, { uid, token }) {
  const db = firebaseAdmin.firestore();
  const ref = db.collection(DEVICE_TOKENS_COLLECTION).doc(tokenDocId(token));
  const doc = await ref.get();
  if (!doc.exists) return false;
  if (doc.data()?.uid !== uid) return false;
  await ref.delete();
  return true;
}

async function sendCollegeApprovalNotification(
  firebaseAdmin,
  { uid, status, eventId }
) {
  const db = firebaseAdmin.firestore();
  const snapshot = await db
    .collection(DEVICE_TOKENS_COLLECTION)
    .where('uid', '==', uid)
    .where('role', '==', 'college')
    .get();

  const docs = snapshot.docs || [];
  const tokens = docs
    .map((doc) => doc.data()?.token)
    .filter((token) => typeof token === 'string' && token.length > 0);

  if (tokens.length === 0) {
    return { sentCount: 0, failureCount: 0, skipped: true, reason: 'no_tokens' };
  }

  const payload = buildCollegeApprovalNotification(status);
  const data = {
    ...payload.data,
    ...(eventId ? { eventId: String(eventId) } : {}),
  };

  const response = await firebaseAdmin.messaging().sendEachForMulticast({
    tokens,
    notification: {
      title: payload.title,
      body: payload.body,
    },
    data,
    android: {
      priority: 'high',
      notification: {
        channelId: 'voltare_notifications',
        icon: 'ic_stat_voltare',
      },
    },
  });

  const staleDeletes = [];
  (response.responses || []).forEach((item, index) => {
    if (!item.success && INVALID_TOKEN_CODES.has(item.error?.code)) {
      staleDeletes.push(docs[index].ref.delete());
    }
  });
  if (staleDeletes.length > 0) {
    await Promise.allSettled(staleDeletes);
  }

  return {
    sentCount: response.successCount || 0,
    failureCount: response.failureCount || 0,
    skipped: false,
    reason: null,
  };
}

module.exports = {
  DEVICE_TOKENS_COLLECTION,
  tokenDocId,
  buildCollegeApprovalNotification,
  registerDeviceToken,
  removeDeviceToken,
  sendCollegeApprovalNotification,
};
