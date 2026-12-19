const { getFirebaseAdmin } = require('../middleware/auth');
const { DEVICE_TOKENS_COLLECTION } = require('./fcmService');
const { documentKey } = require('./operationGuard');

function inboxFor(db, uid) {
  return db.collection('voltareNotificationInboxes').doc(documentKey(uid)).collection('items');
}

async function publishNotification({ uid, eventId, title, body, type }) {
  const admin = getFirebaseAdmin();
  const db = admin.firestore();
  const id = documentKey(uid, eventId, type);
  const ref = inboxFor(db, uid).doc(id);
  const created = await db.runTransaction(async (tx) => {
    if ((await tx.get(ref)).exists) return false;
    tx.create(ref, {
      id, recipientUserId: uid, title, body, type, read: false,
      createdAt: new Date().toISOString(), delivery: 'pending',
    });
    return true;
  });
  if (!created) return { created: false };

  try {
    const devices = await db.collection(DEVICE_TOKENS_COLLECTION).where('uid', '==', uid).get();
    const tokens = [...new Set(devices.docs.map((doc) => doc.data().token).filter(Boolean))];
    let sent = 0;
    let failed = 0;
    for (let offset = 0; offset < tokens.length; offset += 500) {
      const result = await admin.messaging().sendEachForMulticast({
        tokens: tokens.slice(offset, offset + 500),
        notification: { title, body },
        data: { type, route: '/candidate', audience: 'candidate', eventId: id },
        android: { notification: { channelId: 'voltare_notifications' } },
      });
      sent += result.successCount;
      failed += result.failureCount;
    }
    await ref.update({ delivery: failed ? 'partial_or_failed' : sent ? 'sent' : 'no_tokens' });
    return { created, sent, failed };
  } catch {
    await ref.update({ delivery: 'unknown' });
    return { created, delivery: 'unknown' };
  }
}

module.exports = { inboxFor, publishNotification };
