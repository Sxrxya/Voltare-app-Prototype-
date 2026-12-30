const router = require('express').Router();
const { z } = require('zod');
const { requireFirebaseAuth, requireAdmin, requireBrowserOrigin } = require('../middleware/auth');
const { applications, overview, details, options, SORTS } = require('../services/hrAnalytics');

// Read-only. Who may open it is decided in services/adminAccess.js; candidates,
// colleges and recruiters are refused there.
const admin = [requireFirebaseAuth, requireAdmin, requireBrowserOrigin];
const date = z.string().regex(/^(\d{4}-\d{2}-\d{2})?$/).default('');
const name = z.string().trim().max(200).default('');
const filters = z.object({ from: date, to: date, dateBy: z.enum(['applied', 'screened']).default('applied'), college: name, role: name,
  decision: z.enum(['', 'selected', 'rejected', 'backup', 'pending']).default(''), state: z.enum(['', 'completed', 'pending']).default(''),
  refresh: z.enum(['true', 'false']).default('false') });
const page = filters.extend({ screener: z.string().regex(/^[a-zA-Z0-9_-]{1,64}$/), work: z.enum(['assigned', 'screened']).default('assigned'),
  query: z.string().trim().max(120).default(''), sort: z.enum(SORTS).default('number'), order: z.enum(['asc', 'desc']).default('desc'),
  offset: z.coerce.number().int().min(0).default(0) });
const answer = (schema, make) => async (req, res, next) => {
  const query = schema.safeParse(req.query);
  if (!query.success) return res.status(400).json({ error: 'INVALID_FILTER', message: 'Check the filters and try again.' });
  try {
    const { items, checkedAt } = await applications({ fresh: query.data.refresh === 'true' });
    res.set('Cache-Control', 'private, no-store').json({ ...make(items, query.data), checkedAt });
  } catch (error) { next(error); }
};

router.get('/admin/hr/overview', ...admin, answer(filters, (items, query) => ({ ...overview(items, query), options: options(items) })));
router.get('/admin/hr/applications', ...admin, answer(page, details));

module.exports = router;
