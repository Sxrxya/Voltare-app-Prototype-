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

const { getFirebaseAdmin } = require('../middleware/auth');
const { writeActivity, changesBetween } = require('../services/adminStore');

const router = express.Router();

const JOB_LABELS = { jobTitle: 'Job title', domain: 'Domain', location: 'Location', jobType: 'Job type', summary: 'Summary', sections: 'Description', applyLink: 'Apply link' };
const jobText = (job) => job && ({ ...job, sections: (job.sections || []).map((s) => [s.heading, ...(s.bullets || [])].join(': ')).join(' ') });
/** The administrator's log. A listing that is already saved is never undone because of it. */
function logJob(req, action, job, details = {}) {
  return writeActivity(getFirebaseAdmin(), {
    adminUserId: req.user.uid, actorName: req.user.fullName || req.user.email, actorEmail: req.user.email, actorRole: req.user.adminLevel || 'admin', action,
    targetId: job.wixRecordId, targetName: job.jobTitle, result: 'success', ...details,
    facts: { 'Job ID': job.jobId, Location: job.location, Domain: job.domain, 'Job type': job.jobType, ...details.facts },
  }).catch((error) => require('../services/requestErrors').logFailure(error, req, 'JOB_ACTIVITY'));
}

const jobsQuerySchema = z.object({
  limit: z.coerce.number().int().min(1).max(200).default(50),
  offset: z.coerce.number().int().min(0).default(0),
  includeClosed: z.enum(['true', 'false']).optional(),
  refresh: z.enum(['true', 'false']).optional(),
});

const sectionSchema = z.object({
  title: z.string().max(120).optional(),
  heading: z.string().max(120).optional(),
  bullets: z.array(z.string().max(5000)).max(100),
}).transform(s=>({title:s.heading??s.title??'',bullets:s.bullets}));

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
    if (req.user.role === 'college' && req.user.collegeApprovalStatus !== 'approved') return res.sendStatus(403);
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

    let mapped = await require('../services/jobAvailability').listings(forceRefresh);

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

      const [allRoles,jobs]=await Promise.all([require('../services/recruitment').loadRoles({openOnly:false}),queryAllJobs({forceRefresh:true})]);
      const matches=allRoles.filter(r=>r.jobId===parsed.data.jobId);
      if(!parsed.data.jobId||matches.length>1||(matches.length===1&&(!matches[0].title||matches[0].status!=='Open'))||jobs.some(j=>String(j.job_id||'').trim()===parsed.data.jobId)){
        return res.status(409).json({error:'JOB_ID_CONFLICT',message:'Choose one unused open Teable Job ID.'});
      }
      const wixFields = mapJobRecordToWixFields({
        ...parsed.data,
        jobId:parsed.data.jobId,
      });
      await require('../services/jobAvailability').syncRole(parsed.data,true,req.user,true);
      const created = await require('../services/operationGuard').guardedCreate(
        require('../middleware/auth').getFirebaseAdmin().firestore(),
        require('../services/operationGuard').documentKey('wix-job',parsed.data.jobId),{
          findExisting:async()=>{const row=(await queryAllJobs({forceRefresh:true})).find(j=>j.job_id===parsed.data.jobId);
            return row?{...row,id:row._id}:null;},
          create:async()=>{const row=await insertJobItem(wixFields);return {...row,id:row._id||row.id};}
        });
      const job = mapWixItemToJobRecord(created);

      appendAuditLog({
        actorUid: req.user.uid,
        actorEmail: req.user.email,
        action: 'CREATE_JOB',
        wixRecordId: job.wixRecordId,
        before: null,
        after: job,
      });
      await logJob(req, 'job_published', job, { newStatus: 'Open' });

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

      const existing = await getJobItemById(wixRecordId,{forceRefresh:true});
      let role;
      if (parsed.data.isOpen!==undefined) {
        role = await require('../services/jobAvailability').syncRole(mapWixItemToJobRecord(existing),parsed.data.isOpen,req.user);
      }
      if(parsed.data.jobId && parsed.data.jobId!==(existing.job_id||wixRecordId))return res.status(409).json({error:'JOB_ID_IMMUTABLE'});
      delete parsed.data.jobId;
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
      const status = parsed.data.isOpen ? 'Open' : 'Closed';
      if (role && role.status !== status) {
        await logJob(req, parsed.data.isOpen ? 'job_reopened' : 'job_closed', job, { previousStatus: role.status, newStatus: status,
          facts: { Effect: parsed.data.isOpen ? 'Candidates can apply again' : 'Candidates can no longer apply; existing applications are kept' } });
      }
      const changes = changesBetween(JOB_LABELS, jobText(mapWixItemToJobRecord(existing)), jobText(job));
      if (changes.length) await logJob(req, 'job_updated', job, { changes });

      return res.json({ job });
    } catch (err) {
      return next(err);
    }
  }
);

router.delete('/admin/jobs/:id', requireFirebaseAuth, requireAdmin, requireBrowserOrigin, async (req,res,next)=>{
  try {
    const id=req.params.id;
    if (!/^[a-zA-Z0-9_-]{1,128}$/.test(id)) return res.sendStatus(400);
    const before=await getJobItemById(id,{forceRefresh:true});
    const db=require('../middleware/auth').getFirebaseAdmin().firestore();
    const backup=await db.collection('wixJobDeletions').add({id,before,actor:req.user.uid,at:new Date().toISOString()});
    await require('../services/jobAvailability').syncRole(mapWixItemToJobRecord(before),false,req.user);
    await require('../services/wixClient').deleteJobItem(id);
    await backup.update({deleted:true});
    await logJob(req,'job_deleted',mapWixItemToJobRecord(before),{previousStatus:'Published',newStatus:'Removed from the website'});
    res.sendStatus(204);
  } catch(error){next(error);}
});
module.exports = router;
