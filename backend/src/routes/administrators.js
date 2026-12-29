const express = require('express');
const { z } = require('zod');
const { requireFirebaseAuth, requireAdmin, requireBrowserOrigin, getFirebaseAdmin } = require('../middleware/auth');
const { LEVELS, MODULES } = require('../services/adminAccess');
const service = require('../services/administrators');

const router = express.Router();
// Super Admin only, by the policy in services/adminAccess.js.
const admin = [requireFirebaseAuth, requireAdmin, requireBrowserOrigin];
const uidSchema = z.string().regex(/^[a-zA-Z0-9_-]{1,128}$/);
const run = (action, status = 200) => async (req, res, next) => {
  try {
    res.set('Cache-Control', 'private, no-store');
    return res.status(status).json(await action(req, getFirebaseAdmin()));
  } catch (error) {
    if (error instanceof z.ZodError) {
      const issue = error.issues[0];
      return res.status(400).json({ error: 'VALIDATION_ERROR', field: String(issue?.path?.[0] || ''), message: issue?.code === 'unrecognized_keys' ? 'Check the details and try again.' : issue?.message });
    }
    return next(error);
  }
};
const target = (req) => uidSchema.parse(req.params.uid);
const one = async (promise) => ({ administrator: await promise });

router.get('/admin/administrators', ...admin, run(async (_req, firebase) => ({
  items: await service.listAdministrators(firebase),
  accessTypes: Object.entries(LEVELS).map(([key, label]) => ({ key, label })),
  modules: Object.entries(MODULES).map(([key, label]) => ({ key, label })),
})));
router.post('/admin/administrators', ...admin, run((req, firebase) => one(service.createAdministrator(firebase, req.user, req.body)), 201));
router.patch('/admin/administrators/:uid', ...admin, run((req, firebase) => one(service.updateAdministrator(firebase, req.user, target(req), req.body))));
router.post('/admin/administrators/:uid/password', ...admin, run((req, firebase) => one(service.resetAdministratorPassword(firebase, req.user, target(req), req.body))));
router.patch('/admin/administrators/:uid/status', ...admin, run((req, firebase) => one(service.setAdministratorStatus(firebase, req.user, target(req), req.body))));
router.post('/admin/password', ...admin, run((req, firebase) => service.chooseOwnPassword(firebase, req.user, req.body)));

module.exports = router;
