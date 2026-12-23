const express = require('express');
const { requireFirebaseAuth, requirePermission } = require('../middleware/auth');
const { findAccountByFirebaseUid } = require('../services/teableClient');
const { getCandidateReport } = require('../services/recruitment');

const router = express.Router();
router.get('/vci', requireFirebaseAuth, requirePermission('vci.read.self'), async (req, res, next) => {
  try {
    const account = await findAccountByFirebaseUid(req.user.uid);
    res.set('Cache-Control', 'private, no-store');
    if (account?.fields?.has_completed_vci !== true) return res.json({ status: 'pending' });
    const candidate = await require('../services/identity').assignIdentity(req.user);
    const report = await getCandidateReport(candidate);
    if (!report) return res.json({ status: 'unavailable' });
    const {scorecard,reviewDate} = require('../services/scorecard');
    const db = require('../middleware/auth').getFirebaseAdmin().firestore();
    const current=await require('../services/scorecard').releaseFor(db,req.user.uid,report);
    const feedback=(await db.collection('candidateFeedback').doc(req.user.uid).get()).data();
    return res.json({status:'available',feedback:feedback?.reportId===report.id?feedback.content:null, candidateId:report.fields['Unique ID'],
      report:scorecard(report.fields), reviewAfter:current ? reviewDate(current.vciReleasedAt) : null,
      requested:!!current?.requestedAt});
  } catch (error) {
    return next(error);
  }
});
module.exports = router;
