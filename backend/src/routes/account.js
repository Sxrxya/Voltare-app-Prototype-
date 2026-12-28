const express = require('express');
const { z } = require('zod');
const { requireFirebaseAuth, requestProfile, getFirebaseAdmin } = require('../middleware/auth');
const { deleteAccount } = require('../services/accountDeletion');
const { REQUESTS } = require('../services/accountType');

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

router.post('/account/deletion', requireFirebaseAuth, async (req, res, next) => {
  try {
    if (req.body?.confirm !== 'DELETE') {
      return res.status(400).json({ error: 'CONFIRMATION_REQUIRED', message: 'Confirm that you want to delete your account.' });
    }
    return res.json(await deleteAccount(req.user));
  } catch (error) {
    return next(error);
  }
});

module.exports = router;
