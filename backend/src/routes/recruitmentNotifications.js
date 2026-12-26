const express = require('express');
const { requireFirebaseAuth, getFirebaseAdmin } = require('../middleware/auth');
const { inboxFor } = require('../services/recruitmentNotifications');

const router = express.Router();
const inbox = (req) => inboxFor(getFirebaseAdmin().firestore(), req.user.uid);
router.get('/notifications', requireFirebaseAuth, async (req, res, next) => {
  try {
    const items = await inbox(req).orderBy('createdAt', 'desc').limit(100).get();
    res.set('Cache-Control', 'private, no-store');
    return res.json({ items: items.docs.map((doc) => {
      const { delivery, ...data } = doc.data();
      return { ...data, id: doc.id, message: data.body, relatedRoute: data.route ||
        (/^APPLICATION_/.test(data.type || '') ? '/candidate/applications' : null) };
    }) });
  } catch (error) { return next(error); }
});
router.patch('/notifications/:id/read', requireFirebaseAuth, async (req, res, next) => {
  try {
    if (!/^[a-f0-9]{64}$/.test(req.params.id)) return res.sendStatus(404);
    const ref = inbox(req).doc(req.params.id);
    if (!(await ref.get()).exists) return res.sendStatus(404);
    await ref.update({ read: true });
    return res.sendStatus(204);
  } catch (error) { return next(error); }
});
router.post('/notifications/read-all', requireFirebaseAuth, async (req, res, next) => {
  try {
    const db = getFirebaseAdmin().firestore();
    const items = await inbox(req).where('read', '==', false).get();
    for (let index = 0; index < items.docs.length; index += 500) {
      const batch = db.batch();
      for (const doc of items.docs.slice(index, index + 500)) batch.update(doc.ref, { read: true });
      await batch.commit();
    }
    return res.sendStatus(204);
  } catch (error) { return next(error); }
});
module.exports = router;
