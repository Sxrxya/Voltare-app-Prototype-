const { getFirebaseAdmin } = require('../middleware/auth');
const { buildCollegeApprovalNotification, sendPush } = require('./fcmService');
const { documentKey } = require('./operationGuard');

function inboxFor(db, uid) {
  return db.collection('voltareNotificationInboxes').doc(documentKey(uid)).collection('items');
}

async function publishNotification({ uid, eventId, title, body, type, route = '/candidate', audience = 'candidate' }) {
  const admin = getFirebaseAdmin();
  const db = admin.firestore();
  const id = documentKey(uid, eventId, type);
  const ref = inboxFor(db, uid).doc(id);
  const created = await db.runTransaction(async (tx) => {
    if ((await tx.get(ref)).exists) return false;
    tx.create(ref, {
      id, recipientUserId: uid, title, body, type, read: false, ...(audience === 'college' ? { route } : {}),
      createdAt: new Date().toISOString(), delivery: 'pending',
    });
    return true;
  });
  if (!created) return { created: false };

  try {
    const { sent, failed } = await sendPush(admin, { uid, title, body, data: { type, route, audience, eventId: id } });
    await ref.update({ delivery: failed ? 'partial_or_failed' : sent ? 'sent' : 'no_tokens' });
    return { created, sent, failed };
  } catch {
    await ref.update({ delivery: 'unknown' });
    return { created, delivery: 'unknown' };
  }
}

/** Tells a college about a decision, in its inbox and on its phones. */
function notifyCollege({ uid, status, eventId }) {
  const { title, body, data } = buildCollegeApprovalNotification(status);
  return publishNotification({ uid, eventId, title, body, ...data });
}

module.exports = { inboxFor, publishNotification, notifyCollege };
