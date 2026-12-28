const { FieldValue } = require('firebase-admin/firestore');
const { config } = require('../config/env');
const { ACTIVITY_COLLECTION } = require('./adminStore');
const { documentKey, workflowError } = require('./operationGuard');
const { queryRecords, queryAnyOf, getRecord, deleteRecord } = require('./teable/teableService');
const { table, candidateField, appField, fieldIds, exact, linkIds, normalizeEmail, rowsByEmail, completeId } = require('./recruitment');

const DELETIONS = 'accountDeletions';
const HOLD_DAYS = 30;
const LOCK_MS = 5 * 60 * 1000;

// Scores are linked to a person only by the text of their Unique ID.
const SCORES = [
  { name: 'VCI_Report', id: table.vci, field: 'fldUhMjn5z6Qv7M1sLW' },
  { name: 'Assessment Test', id: 'tblFDlZVwq3TMGQexU8', field: 'fldzmw7XTuzfbsvSYik' },
  { name: 'Interview Assessment', id: 'tblLC31YFuMcP3QkbD9', field: 'fldvtiNZsJ4tqDhTSof' },
];
const SCREENING = { name: 'AI Screening Tests', id: 'tblVg0qMVui3w8g0Tx7', field: 'fldKowuR97oPlHsjmGN' };
const SIGNED = { name: 'ROE Inbox', id: 'tbllmGhBCTk0ZJPoKT8', field: 'fldpdL9vOlonl6SNPMa' };

const labelFor = (uid) => `Deleted account ${documentKey(uid).slice(0, 8)}`;

function addMonths(iso, months) {
  const date = new Date(iso);
  const day = date.getUTCDate();
  date.setUTCMonth(date.getUTCMonth() + months);
  if (date.getUTCDate() !== day) date.setUTCDate(0); // 31 January plus one month is the end of February
  return date.toISOString();
}

/** What the app may offer. Nothing is retained by choice until management approves it. */
function retentionOffer(hasRecords) {
  if (!config.retentionApproved || !hasRecords) return null;
  return { months: config.retentionMonths, preselected: config.retentionPreselected, policyVersion: config.retentionPolicyVersion };
}

/**
 * The consent to store. Only an explicit `true`, given for the terms that apply
 * now, counts: an app that does not ask has not obtained consent.
 */
function retentionDecision(choice, hasRecords, now) {
  const offer = retentionOffer(hasRecords);
  if (!offer) return { decision: 'not_offered', decidedAt: now };
  if (choice?.retain === true && (choice.months !== offer.months || choice.policyVersion !== offer.policyVersion)) {
    throw workflowError(409, 'RETENTION_TERMS_CHANGED', 'The retention terms have changed. Close this window, open it again and choose.');
  }
  const granted = choice?.retain === true;
  return {
    decision: granted ? 'granted' : 'declined', decidedAt: now, ...offer,
    ...(granted ? { expiresAt: addMonths(now, offer.months) } : {}),
  };
}

/** Works out where a deletion stands from what is still left of it. */
function settled(row, now = new Date().toISOString()) {
  const records = (row.candidateRecords || []).length > 0;
  const eraseDue = records && (row.eraseAt || '') <= now;
  const open = eraseDue || ['appAccountRows', 'trash', 'manual'].some((key) => (row[key] || []).length > 0);
  if (open) return { status: 'follow_up', dueAt: row.dueAt && row.dueAt <= now ? row.dueAt : now };
  if (records) return { status: row.hold ? 'on_hold' : 'retained', dueAt: row.eraseAt };
  // Finished: the proof of the decision stays, what identifies the person goes.
  return { status: 'done', dueAt: null, candidateId: '', candidateRecords: [], previousIds: [] };
}

const isEraseDue = (row) => (row.candidateRecords || []).length > 0 && (row.eraseAt || '') <= new Date().toISOString();

/** Everything recruitment holds about these candidates. Reads only. */
async function findRecords(db, candidateRecords, previousIds = []) {
  const owners = await Promise.all(candidateRecords.map((id) => db.collection('voltareCandidateOwners').doc(id).get()));
  // Someone who came back uses these records again.
  if (owners.some((doc) => doc.exists)) return { returned: true, rows: [], manual: [], roles: [] };
  const missing = (error) => { if (error.status === 404) return null; throw error; };
  const candidates = (await Promise.all(candidateRecords.map((id) => getRecord(table.candidates, id, fieldIds).catch(missing)))).filter(Boolean);
  const rows = [];
  const manual = [];
  const apps = [];
  for (const candidate of candidates) {
    const current = String(candidate.fields[candidateField.uniqueId] || '').trim();
    for (const uniqueId of new Set([current, ...previousIds].filter(completeId))) {
      const { records } = await queryRecords(table.candidates, { ...fieldIds, filter: exact(candidateField.uniqueId, uniqueId), take: 100, forceRefresh: true });
      const shared = records.some((row) => !candidateRecords.includes(row.id));
      for (const { name, id, field } of SCORES) {
        const found = (await queryAnyOf(id, field, [uniqueId], fieldIds)).filter((row) => String(row.fields[field] || '').trim() === uniqueId);
        // Two people with one ID: a program cannot tell whose scores these are.
        (shared ? manual : rows).push(...found.map((row) => ({ table: name, tableId: id, id: row.id })));
      }
    }
    if (!completeId(current)) { // Scores cannot be matched to an unfinished ID, so a person has to look.
      manual.push({ table: 'Score tables, candidate ID', id: current || `missing for ${candidate.id}` });
    }
    for (const id of linkIds(candidate.fields[candidateField.applications])) {
      const app = await getRecord(table.applications, id, fieldIds).catch(missing);
      if (!app) continue;
      const linked = linkIds(app.fields[appField.candidate]);
      const item = { table: 'Applications', tableId: table.applications, id };
      if (linked.length && linked.every((link) => candidateRecords.includes(link))) apps.push({ ...item, candidate: candidate.id, roles: linkIds(app.fields[appField.role]) });
      else manual.push(item);
    }
  }
  const screened = await queryAnyOf(SCREENING.id, SCREENING.field, [...candidateRecords, ...apps.map((app) => app.id)], fieldIds);
  rows.push(...screened.map((row) => ({ table: SCREENING.name, tableId: SCREENING.id, id: row.id })));
  // Signed documents may have to be kept by law, so a person decides about them.
  const emails = [...new Set(candidates.map((row) => normalizeEmail(row.fields[candidateField.email])).filter(Boolean))];
  for (const email of emails) {
    manual.push(...(await rowsByEmail(SIGNED.id, SIGNED.field, email)).map((row) => ({ table: SIGNED.name, tableId: SIGNED.id, id: row.id })));
  }
  const unique = (items) => [...new Map(items.map((item) => [item.id, item])).values()];
  return {
    returned: false, person: candidates[0] ? { name: candidates[0].fields[candidateField.name] || '', email: emails[0] || '' } : null,
    manual: unique(manual), applications: unique(apps),
    // Candidates last: a retry finds everything else through them.
    rows: unique([...rows, ...apps.map(({ table: name, tableId, id }) => ({ table: name, tableId, id })),
      ...candidates.map((row) => ({ table: 'Master Candidate Table', tableId: table.candidates, id: row.id }))]),
  };
}

/** Removes names from older log entries. What was done, when and by whom stays. */
async function redactLogs(db, uid, targets) {
  const log = db.collection(ACTIVITY_COLLECTION);
  const label = labelFor(uid);
  const updates = new Map();
  const ids = [...new Set(targets)];
  for (let i = 0; i < ids.length; i += 30) {
    for (const doc of (await log.where('targetRecordId', 'in', ids.slice(i, i + 30)).get()).docs) updates.set(doc.ref.path, [doc.ref, { targetName: label, facts: [], changes: [] }]);
  }
  for (const doc of (await log.where('adminUserId', '==', uid).get()).docs) {
    updates.set(doc.ref.path, [doc.ref, { ...(updates.get(doc.ref.path)?.[1] || {}), actorName: label }]);
  }
  const changes = [...updates.values()];
  for (let i = 0; i < changes.length; i += 400) {
    const batch = db.batch();
    changes.slice(i, i + 400).forEach(([ref, change]) => batch.update(ref, change));
    await batch.commit();
  }
}

/** Deletes rows; returns the ones the Teable token may not delete. */
async function deleteRows(rows, actor) {
  const denied = [];
  for (const row of rows) {
    try {
      await deleteRecord(row.tableId, row.id, { actor });
    } catch (error) {
      if (error.status === 404) continue;
      if (error.status !== 403) throw error;
      denied.push(row);
    }
  }
  return denied;
}

const show = ({ table: name, id }) => ({ table: name, id });

/**
 * Erases what a deleted account left behind, once an administrator orders it.
 * Refuses while the person's consent still runs. Safe to repeat after a failure.
 */
async function eraseRecords(db, uid, actor) {
  const ref = db.collection(DELETIONS).doc(uid);
  const row = await db.runTransaction(async (tx) => {
    const current = (await tx.get(ref)).data();
    if (!current || !['follow_up', 'retained', 'on_hold'].includes(current.status)) throw workflowError(409, 'NOT_WAITING', 'This deletion has nothing left to erase.');
    if (!isEraseDue(current) && !(current.appAccountRows || []).length) throw workflowError(409, 'NOT_DUE', 'These records are kept until the date shown, unless the consent is withdrawn.');
    if (Date.now() - Date.parse(current.erasingAt || 0) < LOCK_MS) throw workflowError(409, 'ERASURE_RUNNING', 'These records are being erased. Check again in a few minutes.');
    tx.update(ref, { erasingAt: new Date().toISOString() });
    return current;
  });
  try {
    const app = (row.appAccountRows || []).map((id) => ({ table: 'app_accounts', tableId: config.teableTableAppAccounts, id }));
    const plan = isEraseDue(row) ? await findRecords(db, row.candidateRecords, row.previousIds) : null;
    const planned = [...app, ...(plan?.rows || [])];
    // Listed before deleting, so an interruption cannot lose track of a row.
    if (planned.length) await ref.update({ trash: FieldValue.arrayUnion(...planned.map(show)) });
    if (plan?.manual.length) await ref.update({ manual: FieldValue.arrayUnion(...plan.manual.map(show)) });
    const denied = await deleteRows(planned, { uid: actor });
    const left = new Set(denied.map((item) => item.id));
    if (plan && !plan.returned && !denied.some((item) => item.tableId !== config.teableTableAppAccounts)) {
      await Promise.all(plan.applications.flatMap((item) => [
        db.collection('confirmedPlacements').doc(item.id).delete(),
        ...item.roles.map((role) => db.collection('voltareReapplications').doc(documentKey(item.candidate, role)).delete()),
      ]));
      await redactLogs(db, uid, [uid, ...plan.rows.map((item) => item.id)]);
    }
    const current = (await ref.get()).data();
    const recordsLeft = plan ? denied.some((item) => item.tableId !== config.teableTableAppAccounts) : true;
    const next = {
      ...current,
      appAccountRows: (row.appAccountRows || []).filter((id) => left.has(id)),
      candidateRecords: recordsLeft ? row.candidateRecords || [] : [],
      trash: (current.trash || []).filter((item) => !left.has(item.id)),
      denied: denied.map(show),
      ...(plan && !recordsLeft ? { outcome: plan.returned ? 'account_returned' : 'erased', erasedAt: new Date().toISOString(), erasedBy: actor, erasedRows: plan.rows.length } : {}),
    };
    Object.assign(next, settled(next));
    delete next.erasingAt;
    await ref.set(next);
    return next;
  } catch (error) {
    await ref.update({ erasingAt: FieldValue.delete() });
    throw error;
  }
}

module.exports = {
  DELETIONS, HOLD_DAYS, addMonths, labelFor, retentionOffer, retentionDecision, settled, isEraseDue, findRecords, redactLogs, eraseRecords,
};
