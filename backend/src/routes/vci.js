const express = require('express');
const { requireFirebaseAuth } = require('../middleware/auth');
const { findAccountByFirebaseUid } = require('../services/teableClient');
const { queryRecords } = require('../services/teable/teableService');

const router = express.Router();
const filter = (fieldId, value) => ({ conjunction: 'and', filterSet: [{ fieldId, operator: 'is', value }] });
router.get('/vci', requireFirebaseAuth, async (req, res, next) => {
  try {
    const account = await findAccountByFirebaseUid(req.user.uid);
    if (account?.fields?.has_completed_vci !== true) return res.status(403).json({ error: 'VCI_NOT_RELEASED' });
    const email = req.user.email?.trim().toLowerCase();
    if (!email) return res.status(403).json({ error: 'EMAIL_REQUIRED' });
    const candidates = await queryRecords('tblbUWLPd10UbY025q0', { filter: filter('fldYJcE9XsUcYV5nyJQ', email), take: 1, forceRefresh: true });
    const uniqueId = candidates.records[0]?.fields?.['Unique ID'];
    if (!uniqueId) return res.status(404).json({ error: 'VCI_NOT_FOUND' });
    const reports = await queryRecords('tblLTbFYqs8BVfQNwtJ', { filter: filter('fldUhMjn5z6Qv7M1sLW', uniqueId), take: 1, forceRefresh: true });
    if (!reports.records[0]) return res.status(404).json({ error: 'VCI_NOT_FOUND' });
    return res.json({ report: reports.records[0].fields });
  } catch (err) { return next(err); }
});
module.exports = router;
