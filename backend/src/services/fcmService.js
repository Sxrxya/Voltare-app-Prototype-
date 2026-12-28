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

// Never includes the reason: a notification can show on a locked phone.
const COLLEGE_MESSAGES = {
  approved: ['COLLEGE_APPROVED', 'College Registration Approved',
    'Your college registration has been approved. You can now access the Voltare College dashboard.'],
  rejected: ['COLLEGE_REJECTED', 'College Registration Rejected',
    'Your college registration was not approved. Open Voltare to see why and send corrected details.'],
  suspended: ['COLLEGE_SUSPENDED', 'College Access Suspended',
    'Your college access has been suspended. Open Voltare for details and to contact the administrator.'],
  needs_info: ['COLLEGE_INFO_REQUESTED', 'More Information Needed',
    'The Voltare administrator needs more information about your college registration. Open Voltare to respond.'],
  pending: ['COLLEGE_PENDING', 'College Registration Under Review',
    'Your college registration has been returned to review.'],
};

function buildCollegeApprovalNotification(status) {
  const [type, title, body] = COLLEGE_MESSAGES[status] || COLLEGE_MESSAGES.pending;
  return { title, body, data: { type, route: '/college', audience: 'college' } };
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

/** Sends one push to every device the account is signed in on. */
async function sendPush(firebaseAdmin, { uid, title, body, data }) {
  const snapshot = await firebaseAdmin.firestore()
    .collection(DEVICE_TOKENS_COLLECTION).where('uid', '==', uid).get();
  const refs = new Map();
  for (const doc of snapshot.docs) {
    const { token } = doc.data();
    if (typeof token === 'string' && token) refs.set(token, doc.ref);
  }
  const tokens = [...refs.keys()];
  let sent = 0;
  let failed = 0;
  for (let offset = 0; offset < tokens.length; offset += 500) {
    const batch = tokens.slice(offset, offset + 500);
    const result = await firebaseAdmin.messaging().sendEachForMulticast({
      tokens: batch,
      notification: { title, body },
      data,
      android: { priority: 'high', notification: { channelId: 'voltare_notifications', icon: 'ic_stat_voltare' } },
    });
    sent += result.successCount || 0;
    failed += result.failureCount || 0;
    await Promise.allSettled((result.responses || []).map((item, index) =>
      !item.success && INVALID_TOKEN_CODES.has(item.error?.code) ? refs.get(batch[index]).delete() : null));
  }
  return { sent, failed };
}

module.exports = {
  DEVICE_TOKENS_COLLECTION,
  tokenDocId,
  buildCollegeApprovalNotification,
  registerDeviceToken,
  removeDeviceToken,
  sendPush,
};
