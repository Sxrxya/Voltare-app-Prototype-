const express = require('express');
const { z } = require('zod');
const { requireFirebaseAuth, getFirebaseAdmin } = require('../middleware/auth');
const {
  createOrReplaceSession,
  getSessionState,
  logoutSession,
  logoutAllDevices,
} = require('../services/sessionService');

const router = express.Router();

const sessionStartSchema = z
  .object({
    deviceId: z.string().trim().min(1).max(160).optional(),
    deviceLabel: z.string().trim().min(1).max(120).optional(),
    platform: z.string().trim().min(1).max(32).optional(),
    forceReplace: z.boolean().optional(),
  })
  .strict();

const logoutSchema = z
  .object({
    sessionId: z.string().trim().max(128).optional(),
    fcmToken: z.string().trim().max(4096).optional(),
  })
  .strict();

router.post('/auth/session', requireFirebaseAuth, async (req, res, next) => {
  try {
    const parsed = sessionStartSchema.safeParse(req.body || {});
    if (!parsed.success) {
      return res.status(400).json({
        error: 'INVALID_SESSION_REQUEST',
        message: 'Invalid session payload.',
      });
    }

    const firebaseAdmin = getFirebaseAdmin();
    const result = await createOrReplaceSession(firebaseAdmin, {
      uid: req.user.uid,
      forceReplace: parsed.data.forceReplace === true,
      requestId: req.requestId || '',
      deviceInfo: {
        deviceId: parsed.data.deviceId || '',
        label: parsed.data.deviceLabel || parsed.data.platform || 'Voltare Client',
        platform: parsed.data.platform || 'unknown',
      },
    });

    if (result.conflict) {
      return res.status(409).json({
        error: 'SESSION_CONFLICT',
        message:
          'Another device is currently signed in. Confirm to sign out the other device and continue.',
        existingDeviceLabel: result.existingDeviceLabel,
        lastLoginAt: result.lastLoginAt,
      });
    }

    res.set('Cache-Control', 'no-store');
    return res.json({
      ok: true,
      sessionId: result.sessionId,
      securityVersion: result.securityVersion,
      deviceLabel: result.deviceLabel,
      lastLoginAt: result.lastLoginAt,
      replaced: result.replaced,
    });
  } catch (err) {
    return next(err);
  }
});

router.get('/auth/session', requireFirebaseAuth, async (req, res, next) => {
  try {
    const state = await getSessionState(getFirebaseAdmin(), req.user.uid);
    res.set('Cache-Control', 'no-store');
    return res.json({
      active: Boolean(state?.activeSessionId),
      deviceLabel: state?.deviceLabel || '',
      devicePlatform: state?.devicePlatform || '',
      lastLoginAt: state?.lastLoginAt || '',
      securityVersion: state?.securityVersion || 1,
    });
  } catch (err) {
    return next(err);
  }
});

router.post('/auth/logout', requireFirebaseAuth, async (req, res, next) => {
  try {
    const parsed = logoutSchema.safeParse(req.body || {});
    if (!parsed.success) {
      return res.status(400).json({ error: 'INVALID_REQUEST' });
    }
    const sessionId =
      parsed.data.sessionId || String(req.headers['x-voltare-session-id'] || '').trim();
    await logoutSession(getFirebaseAdmin(), {
      uid: req.user.uid,
      sessionId,
      fcmToken: parsed.data.fcmToken || '',
      requestId: req.requestId || '',
    });
    return res.json({ ok: true });
  } catch (err) {
    return next(err);
  }
});

router.post('/auth/logout-all', requireFirebaseAuth, async (req, res, next) => {
  try {
    const result = await logoutAllDevices(getFirebaseAdmin(), {
      uid: req.user.uid,
      requestId: req.requestId || '',
    });
    return res.json(result);
  } catch (err) {
    return next(err);
  }
});

module.exports = { sessionsRouter: router };
