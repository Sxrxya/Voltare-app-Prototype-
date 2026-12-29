const express = require('express');
const { z } = require('zod');
const { requireFirebaseAuth, getFirebaseAdmin } = require('../middleware/auth');
const { PROFILE_COLLECTION } = require('../services/adminStore');
const { registerDeviceToken, removeDeviceToken } = require('../services/fcmService');

const router = express.Router();

const registerTokenSchema = z
  .object({
    token: z.string().trim().min(10).max(4096),
    platform: z.enum(['android', 'web', 'ios']),
  })
  .strict();

const removeTokenSchema = z
  .object({
    token: z.string().trim().min(10).max(4096),
  })
  .strict();

function resolveAuthoritativeTokenRole(req, profile) {
  if (req.user.role === 'superAdmin') return 'super_admin';
  if (req.user.role === 'administrator') return 'administrator';
  if (req.user.role === 'recruiter') return 'recruiter';
  if (profile?.role === 'college' || profile?.role === 'recruiter') {
    return profile.role;
  }
  return 'candidate';
}

router.put('/device-tokens', requireFirebaseAuth, async (req, res, next) => {
  try {
    const parsed = registerTokenSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        error: 'INVALID_DEVICE_TOKEN',
        message: 'Provide a valid device token and platform.',
      });
    }

    const firebaseAdmin = getFirebaseAdmin();
    const profileDoc = await firebaseAdmin
      .firestore()
      .collection(PROFILE_COLLECTION)
      .doc(req.user.uid)
      .get();
    const profile = profileDoc.exists ? profileDoc.data() : null;
    const role = resolveAuthoritativeTokenRole(req, profile);

    await registerDeviceToken(firebaseAdmin, {
      uid: req.user.uid,
      role,
      token: parsed.data.token,
      platform: parsed.data.platform,
    });

    return res.status(200).json({
      ok: true,
      role,
      platform: parsed.data.platform,
    });
  } catch (err) {
    return next(err);
  }
});

router.delete('/device-tokens', requireFirebaseAuth, async (req, res, next) => {
  try {
    const parsed = removeTokenSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        error: 'INVALID_DEVICE_TOKEN',
        message: 'Provide a valid device token.',
      });
    }

    const firebaseAdmin = getFirebaseAdmin();
    await removeDeviceToken(firebaseAdmin, {
      uid: req.user.uid,
      token: parsed.data.token,
    });
    return res.status(204).end();
  } catch (err) {
    return next(err);
  }
});

module.exports = {
  deviceTokensRouter: router,
  resolveAuthoritativeTokenRole,
};
