const fs = require('fs');
const path = require('path');
const express = require('express');
const { z } = require('zod');
const { requireFirebaseAuth, requireAdminOrRecruiter, requireAdmin, requireBrowserOrigin } = require('../middleware/auth');
const {
  getCollectionSchema,
  queryAllJobs,
  getJobItemById,
  insertJobItem,
  updateJobItem,
} = require('../services/wixClient');
const {
  mapWixItemToJobRecord,
  mapJobRecordToWixFields,
  isSafeApplyUrl,
} = require('../services/jobMapper');

const router = express.Router();

const jobsQuerySchema = z.object({
  limit: z.coerce.number().int().min(1).max(200).default(50),
  offset: z.coerce.number().int().min(0).default(0),
  includeClosed: z.enum(['true', 'false']).optional(),
  refresh: z.enum(['true', 'false']).optional(),
});

const sectionSchema = z.object({
  title: z.string().max(120),
  bullets: z.array(z.string().max(1000)).max(50),
});

const createJobSchema = z.object({
  jobId: z.string().trim().min(1).max(80).optional(),
  jobTitle: z.string().trim().min(2).max(160),
  domain: z.string().trim().min(1).max(100),
  location: z.string().trim().min(1).max(120),
  jobType: z.string().trim().min(1).max(120),
  summary: z.string().trim().max(5000).default(''),
  sections: z.array(sectionSchema).max(20).default([]),
  applyLink: z
    .string()
    .trim()
    .refine((v) => v === '' || isSafeApplyUrl(v), {
      message: 'applyLink must be an HTTPS URL on an allowed domain.',
    })
    .default(''),
});

const patchJobSchema = createJobSchema.partial().extend({
  isOpen: z.boolean().optional(),
});

function appendAuditLog({ actorUid, actorEmail, action, wixRecordId, before, after }) {
  try {
    const logDir = path.resolve(__dirname, '../../logs');
    fs.mkdirSync(logDir, { recursive: true });
    const entry = {
      timestamp: new Date().toISOString(),
      actorUid,
      actorEmail,
      action,
      wixRecordId,
      before,
      after,
    };
    fs.appendFileSync(path.join(logDir, 'admin_audit.jsonl'), `${JSON.stringify(entry)}\n`);
  } catch (err) {
    console.error('[VOLTARE-BACKEND] Failed to write audit log:', err.message);
  }
}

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

router.post(
  '/admin/jobs',
  requireFirebaseAuth,
  requireAdmin,
  requireBrowserOrigin,
  async (req, res, next) => {
    try {
      const parsed = createJobSchema.safeParse(req.body);
      if (!parsed.success) {
        return res.status(400).json({
          error: 'VALIDATION_ERROR',
          message: parsed.error.issues[0]?.message || 'Invalid job payload.',
        });
      }

      const wixFields = mapJobRecordToWixFields({
        ...parsed.data,
        jobId:
          parsed.data.jobId ||
          `VOL_${new Date().getFullYear()}_${Date.now().toString().slice(-4)}`,
      });
      const created = await insertJobItem(wixFields);
      const job = mapWixItemToJobRecord(created);

      appendAuditLog({
        actorUid: req.user.uid,
        actorEmail: req.user.email,
        action: 'CREATE_JOB',
        wixRecordId: job.wixRecordId,
        before: null,
        after: job,
      });

      return res.status(201).json({ job });
    } catch (err) {
      return next(err);
    }
  }
);

router.patch(
  '/admin/jobs/:wixRecordId',
  requireFirebaseAuth,
  requireAdmin,
  requireBrowserOrigin,
  async (req, res, next) => {
    try {
      const wixRecordId = String(req.params.wixRecordId || '').trim();
      if (!wixRecordId) {
        return res.status(400).json({
          error: 'INVALID_ID',
          message: 'Missing wixRecordId.',
        });
      }

      const parsed = patchJobSchema.safeParse(req.body);
      if (!parsed.success) {
        return res.status(400).json({
          error: 'VALIDATION_ERROR',
          message: parsed.error.issues[0]?.message || 'Invalid update payload.',
        });
      }

      if (parsed.data.isOpen === false) {
        return res.status(409).json({
          error: 'WIX_VISIBILITY_MANAGED_EXTERNALLY',
          message: 'Manage listing visibility in Wix and close applications in Teable Roles.',
        });
      }
      const existing = await getJobItemById(wixRecordId);
      const wixFields = mapJobRecordToWixFields(parsed.data, existing);
      const updated = await updateJobItem(wixRecordId, wixFields);
      const job = mapWixItemToJobRecord(updated);

      appendAuditLog({
        actorUid: req.user.uid,
        actorEmail: req.user.email,
        action: 'UPDATE_JOB',
        wixRecordId,
        before: mapWixItemToJobRecord(existing),
        after: job,
      });

      return res.json({ job });
    } catch (err) {
      return next(err);
    }
  }
);

module.exports = router;
