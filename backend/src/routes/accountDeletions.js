const express = require('express');
const { z } = require('zod');
const { config } = require('../config/env');
const { requireFirebaseAuth, requirePermission, requireAdmin, requireBrowserOrigin, getFirebaseAdmin } = require('../middleware/auth');
const { writeActivity } = require('../services/adminStore');
const { recordSecurityEvent } = require('../services/auditService');
const { workflowError } = require('../services/operationGuard');
const { table, candidateField, normalizeEmail, rowsByEmail } = require('../services/recruitment');
const { DELETIONS, HOLD_DAYS, labelFor, settled, isEraseDue, findRecords, eraseRecords } = require('../services/recruitmentErasure');

const router = express.Router();
const adminOnly = [requireFirebaseAuth, requireAdmin, requireBrowserOrigin, requirePermission('users.manage')];
const uidSchema = z.string().regex(/^[a-zA-Z0-9_-]{1,128}$/);
const OPEN = ['follow_up', 'processing', 'retained', 'on_hold'];

const handle = (action) => async (req, res, next) => {
  try {
    res.json(await action(req, getFirebaseAdmin().firestore()));
  } catch (error) {
    next(error instanceof z.ZodError ? workflowError(400, 'INVALID_REQUEST', 'Check the details and try again.') : error);
  }
};
const rowFor = async (req, db) => {
  const ref = db.collection(DELETIONS).doc(uidSchema.parse(req.params.uid));
  const row = (await ref.get()).data();
  if (!row) throw workflowError(404, 'NOT_FOUND', 'This deletion was not found.');
  return { ref, row };
};
const view = (row) => ({
  id: row.uid, title: row.candidateId ? `Candidate ID ${row.candidateId}` : labelFor(row.uid), role: row.role || '', status: row.status,
  requestedAt: row.requestedAt || '', completedAt: row.completedAt || '', dueAt: row.dueAt || '', eraseDue: isEraseDue(row),
  decision: row.retention?.decision || 'not_offered', decidedAt: row.retention?.decidedAt || '', expiresAt: row.retention?.expiresAt || '',
  withdrawnAt: row.retention?.withdrawnAt || '', preselected: row.retention?.preselected === true, policyVersion: row.retention?.policyVersion || '',
  holdReason: row.hold?.reason || '', outcome: row.outcome || '',
  appAccountRows: row.appAccountRows || [], trash: row.trash || [], manual: row.manual || [], denied: row.denied || [],
});

/** The register entry, and the two logs, for one administrator decision. */
async function record(req, uid, action, details = {}) {
  const admin = getFirebaseAdmin();
  await writeActivity(admin, { adminUserId: req.user.uid, actorName: req.user.name || req.user.email || '', actorRole: req.user.adminLevel, action,
    targetId: uid, targetName: labelFor(uid), result: 'success', ...details });
  await recordSecurityEvent(admin, { actorUid: req.user.uid, eventType: action, targetResourceId: uid, requestId: req.id || '', result: 'success', ...details });
}

router.get('/admin/account-deletions', ...adminOnly, handle(async (req, db) => {
  const email = normalizeEmail(z.string().max(254).default('').parse(req.query.email));
  const collection = db.collection(DELETIONS);
  let rows;
  if (email) { // The register holds no email address, so it is found through the candidate.
    const ids = (await rowsByEmail(table.candidates, candidateField.email, email)).map((row) => row.id).slice(0, 30);
    rows = ids.length ? (await collection.where('candidateRecords', 'array-contains-any', ids).get()).docs : [];
  } else {
    rows = (await collection.where('status', 'in', OPEN).limit(250).get()).docs;
  }
  return {
    items: rows.map((doc) => view({ uid: doc.id, ...doc.data() })).filter((row) => OPEN.includes(row.status))
      .sort((a, b) => a.dueAt.localeCompare(b.dueAt)),
    settings: { deletionEnabled: config.accountDeletionEnabled, retentionApproved: config.retentionApproved, months: config.retentionMonths,
      preselected: config.retentionPreselected, policyVersion: config.retentionPolicyVersion },
  };
}));

/** What erasing would remove, so that the administrator decides with the facts. */
router.get('/admin/account-deletions/:uid', ...adminOnly, handle(async (req, db) => {
  const { row } = await rowFor(req, db);
  const found = (row.candidateRecords || []).length ? await findRecords(db, row.candidateRecords, row.previousIds) : null;
  const counts = {};
  for (const item of found?.rows || []) counts[item.table] = (counts[item.table] || 0) + 1;
  return { ...view(row), returned: found?.returned === true, person: found?.person || null, records: counts,
    review: (found?.manual || []).map(({ table: name, id }) => ({ table: name, id })) };
}));

router.post('/admin/account-deletions/:uid/withdraw', ...adminOnly, handle(async (req, db) => {
  const { ref } = await rowFor(req, db);
  await db.runTransaction(async (tx) => {
    const row = (await tx.get(ref)).data();
    if (row.status === 'processing' || row.retention?.decision !== 'granted' || row.retention.withdrawnAt || !(row.candidateRecords || []).length) {
      throw workflowError(409, 'NO_ACTIVE_CONSENT', 'There is no active consent to withdraw.');
    }
    const now = new Date().toISOString();
    const next = { ...row, eraseAt: now, hold: null, retention: { ...row.retention, withdrawnAt: now, withdrawalRecordedBy: req.user.uid } };
    tx.set(ref, { ...next, ...settled(next, now) });
  });
  await record(req, req.params.uid, 'retention_consent_withdrawn');
  return { withdrawn: true };
}));

/** Postpones erasing, for example during a legal claim. It comes back by itself. */
router.post('/admin/account-deletions/:uid/hold', ...adminOnly, handle(async (req, db) => {
  const { ref } = await rowFor(req, db);
  const { reason } = z.object({ reason: z.string().trim().min(5).max(500) }).strict().parse(req.body);
  const until = new Date(Date.now() + HOLD_DAYS * 86400000).toISOString();
  await db.runTransaction(async (tx) => {
    const row = (await tx.get(ref)).data();
    if (!isEraseDue(row) || row.status === 'processing') throw workflowError(409, 'NOT_DUE', 'Nothing is waiting to be erased.');
    const next = { ...row, eraseAt: until, hold: { reason, by: req.user.uid, at: new Date().toISOString(), until } };
    tx.set(ref, { ...next, ...settled(next) });
  });
  await record(req, req.params.uid, 'erasure_postponed', { reason });
  return { until };
}));

router.post('/admin/account-deletions/:uid/erase', ...adminOnly, handle(async (req, db) => {
  const uid = uidSchema.parse(req.params.uid);
  z.object({ confirm: z.literal('ERASE') }).strict().parse(req.body);
  await recordSecurityEvent(getFirebaseAdmin(), { actorUid: req.user.uid, eventType: 'erasure_authorized', targetResourceId: uid, requestId: req.id || '', result: 'success' });
  const row = await eraseRecords(db, uid, req.user.uid);
  if (row.denied.length) {
    await record(req, uid, 'recruitment_erasure_incomplete', { reason: 'Teable refused to delete some rows.' });
    throw workflowError(409, 'TEABLE_DELETE_DENIED', 'The Teable token may not delete some rows. Give it permission to delete, or remove the listed rows by hand, and try again.');
  }
  await record(req, uid, row.outcome === 'account_returned' ? 'erasure_not_needed' : 'recruitment_records_erased',
    row.outcome === 'account_returned' ? { reason: 'This person has an account again.' } : {});
  return view({ uid, ...row });
}));

/** The steps no program can take: Teable's trash, signed documents, the AI log. */
router.post('/admin/account-deletions/:uid/complete', ...adminOnly, handle(async (req, db) => {
  const { ref } = await rowFor(req, db);
  z.object({ trashCleared: z.literal(true), otherRecordsChecked: z.literal(true) }).strict().parse(req.body);
  const status = await db.runTransaction(async (tx) => {
    const row = (await tx.get(ref)).data();
    if (row.status === 'processing' || isEraseDue(row) || (row.appAccountRows || []).length) throw workflowError(409, 'ERASE_FIRST', 'Erase the records first.');
    if (!(row.trash || []).length && !(row.manual || []).length) throw workflowError(409, 'NOT_WAITING', 'Nothing is left to confirm.');
    const next = { ...row, trash: [], manual: [], clearedAt: new Date().toISOString(), clearedBy: req.user.uid };
    Object.assign(next, settled(next));
    tx.set(ref, next);
    return next.status;
  });
  await record(req, req.params.uid, 'erasure_confirmed_complete');
  return { status };
}));

module.exports = router;
