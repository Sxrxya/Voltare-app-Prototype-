const express = require('express');
const { requireFirebaseAuth, requirePermission } = require('../middleware/auth');
const { findAccountByFirebaseUid } = require('../services/teableClient');
const { resolveCandidate, getCandidateReport } = require('../services/recruitment');

const router = express.Router();
router.get('/vci', requireFirebaseAuth, requirePermission('vci.read.self'), async (req, res, next) => {
  try {
    const account = await findAccountByFirebaseUid(req.user.uid);
    res.set('Cache-Control', 'private, no-store');
    if (account?.fields?.has_completed_vci !== true) return res.json({ status: 'pending' });
    const candidate = await resolveCandidate(req.user);
    const report = await getCandidateReport(candidate);
    if (!report) return res.json({ status: 'unavailable' });
    const { 'Unique ID': _id, 'Data Warnings': _warnings, ...publishedFields } = report.fields;
    return res.json({ status: 'available', report: publishedFields });
  } catch (error) {
    return next(error);
  }
});
module.exports = router;
