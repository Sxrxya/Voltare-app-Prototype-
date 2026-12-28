const express = require('express');
const { z } = require('zod');
const { requireFirebaseAuth, requestProfile, getFirebaseAdmin } = require('../middleware/auth');
const { deleteAccount } = require('../services/accountDeletion');
const { retentionOffer } = require('../services/recruitmentErasure');
const { REQUESTS } = require('../services/accountType');

const { config } = require('../config/env');

const router = express.Router();

/** Someone who meant to register a college but has a candidate account. */
router.post('/account/type-request', requireFirebaseAuth, async (req, res, next) => {
  try {
    const parsed = z.object({ institutionName: z.string().trim().min(2).max(180) }).strict().safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ error: 'INVALID_REQUEST', message: 'Enter the name of your institution.' });
    if (req.user.role !== 'candidate' || requestProfile(req)?.data?.()?.role !== 'candidate') {
      return res.status(409).json({ error: 'ACCOUNT_TYPE_UNCHANGED', message: 'This account is not registered as a candidate.' });
    }
    if (!req.user.emailVerified) {
      return res.status(403).json({ error: 'EMAIL_UNVERIFIED', message: 'Verify your email address first.' });
    }
    await getFirebaseAdmin().firestore().collection(REQUESTS).doc(req.user.uid).set({
      email: req.user.email, institutionName: parsed.data.institutionName, requestedAt: new Date().toISOString(),
    });
    return res.json({ requested: true });
  } catch (error) {
    return next(error);
  }
});

/** Lets the app offer deletion only where it is switched on. */
router.get('/account/deletion', requireFirebaseAuth, (req, res) => res.json({
  enabled: config.accountDeletionEnabled,
  retention: config.accountDeletionEnabled
    ? retentionOffer(req.user.role === 'candidate' || Boolean(requestProfile(req)?.data?.()?.candidateRecord)) : null,
}));

router.post('/account/deletion', requireFirebaseAuth, async (req, res, next) => {
  try {
    if (!config.accountDeletionEnabled) {
      return res.status(403).json({ error: 'ACCOUNT_DELETION_DISABLED', message: 'Account deletion is not available yet. Contact the administrator.' });
    }
    const parsed = z.object({
      confirm: z.literal('DELETE'),
      retention: z.object({ retain: z.boolean(), months: z.number().int().optional(), policyVersion: z.string().max(60).optional() }).strict().optional(),
    }).strict().safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'CONFIRMATION_REQUIRED', message: 'Confirm that you want to delete your account.' });
    }
    return res.json(await deleteAccount(req.user, parsed.data.retention));
  } catch (error) {
    return next(error);
  }
});

module.exports = router;
