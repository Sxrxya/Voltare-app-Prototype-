const express = require('express');
const { z } = require('zod');
const { requireFirebaseAuth, requireAdminOrRecruiter } = require('../middleware/auth');
const { getCollectionSchema, queryAllJobs } = require('../services/wixClient');
const { mapWixItemToJobRecord } = require('../services/jobMapper');

const router = express.Router();

const jobsQuerySchema = z.object({
  limit: z.coerce.number().int().min(1).max(200).default(50),
  offset: z.coerce.number().int().min(0).default(0),
  includeClosed: z.enum(['true', 'false']).optional(),
  refresh: z.enum(['true', 'false']).optional(),
});

router.get('/jobs', requireFirebaseAuth, async (req, res, next) => {
  try {
    const parsed = jobsQuerySchema.safeParse(req.query);
    if (!parsed.success) {
      return res.status(400).json({
        error: 'INVALID_QUERY',
        message: 'Invalid query parameters.',
      });
    }

    const { limit, offset, includeClosed, refresh } = parsed.data;
    const forceRefresh =
      refresh === 'true' ||
      (req.headers['cache-control'] || '').toLowerCase().includes('no-cache');

    const rawItems = await queryAllJobs({ forceRefresh });
    let mapped = rawItems.map(mapWixItemToJobRecord);

    if (includeClosed !== 'true') {
      mapped = mapped.filter((j) => j.isOpen);
    }

    const total = mapped.length;
    const pageItems = mapped.slice(offset, offset + limit);

    return res.json({
      items: pageItems,
      total,
      limit,
      offset,
      hasMore: offset + pageItems.length < total,
    });
  } catch (err) {
    return next(err);
  }
});

router.get(
  '/jobs/schema',
  requireFirebaseAuth,
  requireAdminOrRecruiter,
  async (_req, res, next) => {
    try {
      const schema = await getCollectionSchema();
      return res.json({ schema });
    } catch (err) {
      return next(err);
    }
  }
);

// Write endpoints remain disabled until separate production write approval is granted.
router.post('/admin/jobs', requireFirebaseAuth, requireAdminOrRecruiter, (_req, res) => {
  return res.status(501).json({
    error: 'READ_ONLY_PHASE',
    message: 'Production CMS write operations are disabled in the read-only phase.',
  });
});

router.patch(
  '/admin/jobs/:wixRecordId',
  requireFirebaseAuth,
  requireAdminOrRecruiter,
  (_req, res) => {
    return res.status(501).json({
      error: 'READ_ONLY_PHASE',
      message: 'Production CMS write operations are disabled in the read-only phase.',
    });
  }
);

module.exports = router;
