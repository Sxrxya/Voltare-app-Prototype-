const express = require('express');
const { z } = require('zod');
const { requireFirebaseAuth, requireAdmin, requireAdminOrRecruiter, requirePermission, requireBrowserOrigin, getFirebaseAdmin } = require('../middleware/auth');
const { config } = require('../config/env');
const { writeActivity } = require('../services/adminStore');
const { getRecord, queryRecords, updateRecord } = require('../services/teable/teableService');
const { findAccountByFirebaseUid, updateAccount } = require('../services/teableClient');
const { queryAllJobs } = require('../services/wixClient');
const { readAttachment } = require('../services/recruitmentFiles');
const { documentKey, workflowError } = require('../services/operationGuard');
const { logFailure } = require('../services/requestErrors');
const {
  table, roleField, candidateField, appField, fieldIds, linkIds, loadRoles,
  mapPrimary, toRole, assignedTo, assignedApplications, verifiedEmail, applicationResponse, getCandidateApplications, getCandidateReport,
} = require('../services/recruitment');
const { publishNotification } = require('../services/recruitmentNotifications');
const { assertPortalMay } = require('../services/vciRelease');
const { applicationDetails } = require('../services/applicationDetails');

const router = express.Router();
const adminOnly = [requireFirebaseAuth, requireAdmin, requireBrowserOrigin];
const recruiterWith = (permission) => [requireFirebaseAuth, requireAdminOrRecruiter, requirePermission(permission)];
const PAGE = 25;
const stages = ['Screening', 'Round 1', 'Round 2'];
const recordId = z.string().regex(/^rec[a-zA-Z0-9]{10,30}$/);
const stageSchema = z.object({ stage: z.enum(stages) }).strict();
const recruiterStageSchema = z.object({ stage: z.enum(stages), previous: z.string() }).strict();
const pageSchema = z.object({ offset: z.coerce.number().int().min(0).default(0) });
const searchSchema = pageSchema.extend({ query: z.string().trim().max(120).default('') });
// Teable's own options for each decision column; null clears a decision.
const decisions = {
  screening: { label: 'screening', field: appField.decision, options: ['Selected', 'BackUp', 'Rejected'] },
  round1: { label: 'Round 1', field: appField.round1, options: ['Selected', 'Rejected'] },
  round2: { label: 'Round 2', field: appField.round2, options: ['Selected', 'Rejected'] },
};
const decisionSchema = z.object({
  round: z.enum(Object.keys(decisions)), result: z.string().nullable(), previous: z.string(),
}).strict().refine(({ round, result }) => result === null || decisions[round].options.includes(result));
const roleStatusSchema = z.object({ status: z.enum(['Open', 'Closed']) }).strict();

function handle(action) {
  return async (req, res, next) => {
    try {
      res.set('Cache-Control', 'private, no-store');
      return await action(req, res);
    } catch (error) {
      if (error instanceof z.ZodError) return res.status(400).json({ error: 'VALIDATION_ERROR', message: 'Check the request fields.' });
      return next(error);
    }
  };
}

function audit(req, action, targetId, details = {}) {
  return writeActivity(getFirebaseAdmin(), {
    adminUserId: req.user.uid, actorName: req.user.fullName || req.user.email, actorEmail: req.user.email,
    actorRole: req.user.role === 'recruiter' ? 'recruiter' : req.user.adminLevel || 'admin', action, targetId, ...details, result: 'success',
  });
}
const roleFacts = (role) => ({ 'Job title': role.title, 'Job ID': role.jobId, Company: role.company });
const applicationFacts = (row, role) => ({ Candidate: row.fields.fldL93o9Us7adQ6stsX || [row.fields[appField.candidate]].flat()[0]?.title,
  Email: row.fields.fldw3QYV88RTG7Ddl3k, 'Application number': row.fields[appField.number], ...roleFacts(role) });
const applicationName = (row) => [row.fields.fldL93o9Us7adQ6stsX || [row.fields[appField.candidate]].flat()[0]?.title,
  [row.fields[appField.role]].flat()[0]?.title].flat().filter(Boolean).join(' · ');

router.get('/admin/role-mappings', ...adminOnly, handle(async (_req, res) => {
  const [roles, jobs] = await Promise.all([loadRoles({ openOnly: false, refresh:true }), queryAllJobs({ forceRefresh: true })]);
  return res.json({ roles, wix: jobs.map((job) => ({
    wixRecordId: job._id, title: job.job_title, ...mapPrimary(job._id, jobs, roles),
  })) });
}));

router.patch('/admin/roles/:id/status', ...adminOnly, handle(async (req, res) => {
  const id = recordId.parse(req.params.id);
  const { status } = roleStatusSchema.parse(req.body);
  const role = toRole(await getRecord(table.roles, id, fieldIds));
  if (role.status !== status) {
    await updateRecord(table.roles, id, { [roleField.status]: status }, { ...fieldIds, typecast: false, actor: req.user });
    await audit(req, status === 'Open' ? 'role_reopened' : 'role_closed', id, { targetName: role.title, previousStatus: role.status, newStatus: status,
      facts: { ...roleFacts(role), Effect: status === 'Open' ? 'Candidates can apply again' : 'Candidates can no longer apply; existing applications are kept' } });
  }
  return res.json({ role: { ...role, status } });
}));

function listItems(records, roles) {
  const byId = new Map(roles.map((role) => [role.id, role]));
  return records.map((row) => {
    const role = byId.get(linkIds(row.fields[appField.role])[0]);
    return {
      ...applicationResponse(row, role),
      linked:!!(role?.jobId&&role.title)&&linkIds(row.fields[appField.role]).length===1&&linkIds(row.fields[appField.candidate]).length===1,
      candidateName: row.fields.fldL93o9Us7adQ6stsX || row.fields[appField.candidate]?.title || '',
      candidateEmail: row.fields.fldw3QYV88RTG7Ddl3k || '',
    };
  });
}

/** Finds applications by candidate name, email or ID, role, college, phone or number. */
function searchFilter(query, roles) {
  if (!query) return undefined;
  const filterSet = ['fldL93o9Us7adQ6stsX', 'fldw3QYV88RTG7Ddl3k', 'fldtabYzexVeyTQ0a6o', 'fldY1NWtuAVZrFa1eXZ']
    .map((fieldId) => ({ fieldId, operator: 'contains', value: query }));
  const roleIds = roles.filter((role) => [role.title, role.company, role.jobId].some((value) =>
    String(value || '').toLowerCase().includes(query.toLowerCase()))).map((role) => role.id);
  if (roleIds.length) filterSet.push({ fieldId: appField.role, operator: 'isAnyOf', value: roleIds });
  const digits = query.replace(/^#/, '');
  // Teable refuses "contains" on number columns, so these match exactly.
  if (/^\d{1,15}$/.test(digits)) {
    for (const fieldId of [appField.number, 'fld3cIIEQndZNWrn4BA']) filterSet.push({ fieldId, operator: 'is', value: Number(digits) });
  }
  return { conjunction: 'or', filterSet };
}

router.get('/admin/applications', ...adminOnly, handle(async (req, res) => {
  const query = searchSchema.parse(req.query);
  const loading = loadRoles({ openOnly: false, refresh:false });
  const filter = searchFilter(query.query, query.query ? await loading : []);
  const [{ records }, roles] = await Promise.all([
    // Teable returns the oldest rows first by default, which hid new applications
    // hundreds of pages deep. The auto number follows the order of submission.
    queryRecords(table.applications, { ...fieldIds, take: PAGE, skip: query.offset, forceRefresh: true,
      filter,
      orderBy: [{ fieldId: appField.number, order: 'desc' }] }),
    loading,
  ]);
  return res.json({ items: listItems(records, roles), nextOffset: records.length === PAGE ? query.offset + PAGE : null, stages,
    decisions: Object.fromEntries(Object.entries(decisions).map(([round, { options }]) => [round, options])) });
}));

// Also readable when the row's links need review: that is when the details matter most.
router.get('/admin/applications/:id', ...adminOnly, handle(async (req, res) => {
  const id = recordId.parse(req.params.id);
  const [row, roles] = await Promise.all([
    getRecord(table.applications, id, { fieldKeyType: 'name' }), loadRoles({ openOnly: false }),
  ]);
  return res.json({ applicationId: id, sections: applicationDetails(row, roles) });
}));

/** Tells the application's candidate, when they have an app account. */
async function notifyCandidate(app, message) {
  const candidateId = linkIds(app.fields[appField.candidate])[0];
  if (!candidateId) return;
  const db = getFirebaseAdmin().firestore();
  const uid = (await db.collection('voltareCandidateOwners').doc(candidateId).get()).data()?.uid;
  if (uid) await publishNotification({ uid, title: 'Application updated', ...message });
}

async function saveStage(req, res, app, stage) {
  const { id } = app;
  const role = await require('../services/recruitment').validateLinks(app);
  if (stage === app.fields[appField.stage]) return res.json({ stage, changed: false });
  const updated = await updateRecord(table.applications, id, { [appField.stage]: stage }, {
    ...fieldIds, typecast: false, actor: req.user,
  });
  const eventId = await audit(req, 'application_stage_updated', id, {
    targetName: applicationName(app), previousStatus: app.fields[appField.stage] || 'Not set', newStatus: stage, facts: applicationFacts(app, role),
  });
  await notifyCandidate(app, { eventId, body: 'Your application is now at ' + stage + '.', type: 'APPLICATION_STAGE' });
  return res.json({ stage: updated.fields[appField.stage], changed: true });
}

router.patch('/admin/applications/:id/stage', ...adminOnly, handle(async (req, res) => {
  const id = recordId.parse(req.params.id);
  const { stage } = stageSchema.parse(req.body);
  return saveStage(req, res, await getRecord(table.applications, id, fieldIds), stage);
}));

// Recruiters work only with applications Teable assigns to their verified email.
router.get('/recruiter/applications', ...recruiterWith('applications.read.assigned'), handle(async (req, res) => {
  const { offset } = pageSchema.parse(req.query);
  const email = verifiedEmail(req.user);
  const [records, roles] = await Promise.all([
    assignedApplications(email, { take: PAGE, skip: offset }), loadRoles({ openOnly: false }),
  ]);
  return res.json({ items: listItems(records.filter((row) => assignedTo(row, email)), roles),
    nextOffset: records.length === PAGE ? offset + PAGE : null, stages });
}));

router.patch('/recruiter/applications/:id/stage', ...recruiterWith('applications.update.stage'), handle(async (req, res) => {
  const id = recordId.parse(req.params.id);
  const { stage, previous } = recruiterStageSchema.parse(req.body);
  const app = await getRecord(table.applications, id, fieldIds);
  if (!assignedTo(app, verifiedEmail(req.user))) {
    throw workflowError(403, 'NOT_ASSIGNED', 'This application is not assigned to you.');
  }
  const current = app.fields[appField.stage] || '';
  if (current !== stage && current !== previous) {
    throw workflowError(409, 'STAGE_CHANGED', 'The stage was changed by someone else. Refresh and try again.');
  }
  return saveStage(req, res, app, stage);
}));

router.patch('/admin/applications/:id/decision', ...adminOnly, handle(async (req, res) => {
  const id = recordId.parse(req.params.id);
  const { round, result, previous } = decisionSchema.parse(req.body);
  const app = await getRecord(table.applications, id, fieldIds);
  const role = await require('../services/recruitment').validateLinks(app);
  const { field } = decisions[round];
  const current = app.fields[field] || null;
  const respond = (row, changed) => {
    const { stage, decision, results, applicationStatus } = applicationResponse(row, role);
    return res.json({ stage, decision, results, applicationStatus, changed });
  };
  if (current === result) return respond(app, false);
  // Decisions are also made directly in Teable; never replace one this admin has not seen.
  if ((current || '') !== previous) {
    throw workflowError(409, 'DECISION_CHANGED', 'This decision was changed by someone else. Refresh and try again.');
  }
  if (round === 'round2' && current === 'Selected' &&
      (await getFirebaseAdmin().firestore().collection('confirmedPlacements').doc(id).get()).exists) {
    throw workflowError(409, 'PLACEMENT_CONFIRMED', 'Withdraw the confirmed placement before changing the Round 2 result.');
  }
  await updateRecord(table.applications, id, { [field]: result }, { ...fieldIds, typecast: false, actor: req.user });
  const eventId = await audit(req, 'application_' + round + '_decision_updated', id, {
    targetName: applicationName(app), previousStatus: current || 'Not decided', newStatus: result || 'Not decided',
    facts: { ...applicationFacts(app, role), Round: decisions[round].label },
  });
  // The result itself stays out of the message: it can show on a locked phone.
  if (result) {
    await notifyCandidate(app, { eventId, type: 'APPLICATION_DECISION',
      body: 'There is a new ' + decisions[round].label + ' result for your ' + role.title + ' application. Open My Applications to see it.',
    }).catch((error) => logFailure(error, req, 'DECISION_NOTIFICATION')); // the decision is already saved
  }
  return respond({ ...app, fields: { ...app.fields, [field]: result } }, true);
}));

router.post('/admin/applications/:id/reapplication', ...adminOnly, handle(async (req, res) => {
  const id = recordId.parse(req.params.id);
  const app = await getRecord(table.applications, id, fieldIds);
  const role = await require('../services/recruitment').validateLinks(app);
  const candidateId = linkIds(app.fields[appField.candidate])[0];
  const roleId = linkIds(app.fields[appField.role])[0];
  if (!candidateId || !roleId) throw workflowError(409, 'APPLICATION_LINKS_MISSING', 'This application has no candidate or role link.');
  const candidate = await getRecord(table.candidates, candidateId, fieldIds);
  const existingIds = (await getCandidateApplications(candidate)).filter((row) =>
    linkIds(row.fields[appField.role]).includes(roleId)).map((row) => row.id);
  if (!existingIds.includes(id)) throw workflowError(409, 'APPLICATION_LINKS_CHANGED', 'Refresh this application and try again.');
  await getFirebaseAdmin().firestore().collection('voltareReapplications').doc(documentKey(candidateId, roleId))
    .set({ afterApplicationId: id, existingIds, grantedBy: req.user.uid, grantedAt: new Date().toISOString() });
  await audit(req, 'reapplication_allowed', id, { targetName: applicationName(app),
    facts: { ...applicationFacts(app, role), Effect: 'The candidate may apply once more for this job' } });
  return res.json({ granted: true });
}));

router.get('/admin/applications/:id/resume', ...adminOnly, handle(async (req, res) => {
  const id = recordId.parse(req.params.id);
  const app = await getRecord(table.applications, id, fieldIds);
  await require('../services/recruitment').validateLinks(app);
  const attachment = app.fields[appField.resume]?.[0];
  const buffer = await readAttachment(attachment);
  await audit(req, 'application_resume_downloaded', id, { targetName: applicationName(app) });
  return res.attachment(attachment.name || 'resume.pdf').type('application/octet-stream').send(buffer);
}));

async function getUserReport(uid) {
  const admin = getFirebaseAdmin();
  const account = await findAccountByFirebaseUid(uid);
  if (!account) throw workflowError(404, 'ACCOUNT_NOT_FOUND', 'The candidate does not have an app profile.');
  const owner = await admin.auth().getUser(uid);
  const bound = (await admin.firestore().collection('voltareCandidateLinks').doc(documentKey(uid)).get()).data();
  const candidate = bound ? await getRecord(table.candidates, bound.candidateId, fieldIds) : null;
  const matches = candidate && owner.emailVerified && owner.email &&
    String(candidate.fields[candidateField.email] || '').trim().toLowerCase() === owner.email.trim().toLowerCase();
  const [release,profile]=(await Promise.all([admin.firestore().collection('vciReleases').doc(uid).get(),
    admin.firestore().collection(config.profileCollection).doc(uid).get()])).map((doc)=>doc.data());
  if (candidate) candidate.previousIds = profile?.candidateIdHistory || [];
  return { account, candidate: matches?candidate:null, report: matches ? await getCandidateReport(candidate,'name',release?.reportId) : null };
}

router.get('/admin/candidates/:uid/vci', ...adminOnly, handle(async (req, res) => {
  const uid = z.string().min(1).max(128).parse(req.params.uid);
  const {account,report,candidate}=await getUserReport(uid);
  const notes=report?(await getCandidateApplications(candidate)).map(({fields:f})=>({
    role:f[appField.role]?.title||'',remarks:f.fldkzG5CcaMYAGRWGhu,
    application:f.fldLGesjWSXcVoAvu2b,feedback:f.fldcdkYZEtWwvqZwxLE,
  })).filter(n=>n.remarks||n.application||n.feedback):[];
  const stored=(await getFirebaseAdmin().firestore().collection('candidateFeedback').doc(uid).get()).data();
  return res.json({released:account.fields.has_completed_vci===true,report:report?.fields||null,
    notes,feedback:stored&&stored.reportId===report?.id?stored.content:null});
}));

router.put('/admin/candidates/:uid/feedback',...adminOnly,handle(async(req,res)=>{
  const uid=z.string().regex(/^[a-zA-Z0-9_-]+$/).parse(req.params.uid);
  const text=z.string().trim().max(1500);
  const content=z.object({remarks:text,strengths:text,improvements:text}).strict().parse(req.body);
  const {report}=await getUserReport(uid);
  if(!report)throw workflowError(409,'NO_REPORT','A verified VCI report is required.');
  await getFirebaseAdmin().firestore().collection('candidateFeedback').doc(uid).set({
    content,reportId:report.id,approvedBy:req.user.uid,updatedAt:new Date().toISOString()
  });
  await audit(req,'candidate_feedback_approved',uid);
  return res.json({saved:true});
}));

router.patch('/admin/candidates/:uid/vci', ...adminOnly, handle(async (req, res) => {
  const uid = z.string().min(1).max(128).parse(req.params.uid);
  const { released, requestedAt } = z.object({
    released: z.boolean(), requestedAt: z.string().datetime().optional(),
  }).strict().parse(req.body);
  const { account, report, candidate } = await getUserReport(uid);
  if (released && !report) throw workflowError(409, 'VCI_NOT_FOUND', 'A unique report and verified candidate link are required.');
  // Releasing an existing report answers a pending first-assessment request.
  const closeRequest = async () => {
    if (!released || !report) return;
    const db = getFirebaseAdmin().firestore();
    const ref = db.collection('vciRequests').doc(uid);
    await db.runTransaction(async (tx) => {
      const row = (await tx.get(ref)).data();
      if (!row || !['Pending', 'Approved', 'Scheduled'].includes(row.status)) {
        if (requestedAt) throw workflowError(409, 'VCI_CHANGED', 'Refresh the request and try again.');
        return;
      }
      if (requestedAt && row.requestedAt !== requestedAt) throw workflowError(409, 'VCI_CHANGED', 'Refresh the request and try again.');
      tx.update(ref, { status: 'Completed', reportId: report.id, completedAt: new Date().toISOString(), reviewer: req.user.uid });
    });
  };
  if ((account.fields.has_completed_vci === true) === released) {
    await closeRequest();
    return res.json({ released });
  }
  await assertPortalMay(uid);
  const release = getFirebaseAdmin().firestore().collection('vciReleases').doc(uid);
  if (released) await release.set({reportId:report.id,vciReleasedAt:new Date().toISOString()});
  await updateAccount(account.id, { has_completed_vci: released });
  if (!released) await release.delete();
  await closeRequest();
  const eventId = await audit(req, released ? 'vci_released' : 'vci_withdrawn', uid, {
    targetName: candidate?.fields[candidateField.name], previousStatus: released ? 'Not released' : 'Released', newStatus: released ? 'Released' : 'Not released',
    facts: { 'Candidate ID': candidate?.fields[candidateField.uniqueId], Email: account.fields.email, Report: report ? 'Existing report in Teable' : '' } });
  if (released) await publishNotification({ uid, eventId, title: 'VCI report available',
    body: 'Your Voltare Competency Index report is ready.', type: 'VCI_AVAILABLE' });
  return res.json({ released });
}));

router.post('/admin/announcements', ...adminOnly, handle(async (req, res) => {
  const data = z.object({
    announcementId: z.string().uuid(), uid: z.string().min(1).max(128),
    title: z.string().trim().min(1).max(100), body: z.string().trim().min(1).max(300),
  }).strict().parse(req.body);
  await getFirebaseAdmin().auth().getUser(data.uid);
  const result = await publishNotification({ ...data, eventId: data.announcementId, type: 'ANNOUNCEMENT' });
  if (result.created) await audit(req, 'candidate_announcement', data.uid, { facts: { Title: data.title, Message: data.body } });
  return res.status(result.created ? 201 : 200).json(result);
}));

module.exports = router;
