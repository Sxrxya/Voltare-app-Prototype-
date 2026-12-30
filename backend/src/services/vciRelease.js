const { getFirebaseAdmin } = require('../middleware/auth');
const { config } = require('../config/env');
const { queryRecords, fetchAllRecords, queryAnyOf, getRecord, updateRecords } = require('./teable/teableService');
const { snapshot } = require('./teable/snapshot');
const { findAccountByFirebaseUid, ensureTeableAccount, updateAccount } = require('./teableClient');
const { table, candidateField, exact, completeId, normalizeEmail, fieldIds } = require('./recruitment');
const { publishNotification } = require('./recruitmentNotifications');
const { writeActivity } = require('./adminStore');
const { documentKey, workflowError } = require('./operationGuard');
const { scorecard } = require('./scorecard');
const { logFailure } = require('./requestErrors');
const { vciField, byName, indexCandidates, identify, problems, suggester, text } = require('./vciMatch');

// "VCI Release to Production" in Teable decides whether a candidate sees a
// report. Releases made in the portal before (source other than 'teable') stay
// as they are until somebody uses the box for that report.
//
//   vciReleases/{uid}               the report the candidate sees now
//     source: 'teable', settledAt   the box released it; account and notice done
//     withdrawals: [{reportId,at}]  the box was cleared
//     withdrawnAt                   nothing is left to show
//   vciReleases/{uid}/history/{id}  earlier reports; withdrawnAt hides one
const db = () => getFirebaseAdmin().firestore();
const releaseRef = (uid) => db().collection('vciReleases').doc(uid);
const isTeable = (release) => release?.source === 'teable';
const isLive = (release) => Boolean(release?.reportId) && !release.withdrawnAt;
const ticked = (row) => row?.fields[vciField.release] === true;
const newestFirst = (a, b) => String(b.createdTime || '').localeCompare(String(a.createdTime || ''));
const OPEN = ['Pending', 'Approved', 'Scheduled'];

const log = (action, uid, candidate, user, released) => writeActivity(getFirebaseAdmin(), {
  adminUserId: 'teable', actorName: 'Teable release checkbox', actorRole: 'system', action, targetId: uid,
  targetName: candidate?.fields[candidateField.name] || user?.email || '', result: 'success',
  previousStatus: released ? 'Not released' : 'Released', newStatus: released ? 'Released' : 'Not released',
  facts: { 'Candidate ID': candidate?.fields[candidateField.uniqueId], Email: user?.email, Report: 'Existing report in Teable' },
});

/** The report row as it is now, or null once somebody deleted it. */
async function reportRow(id, known = []) {
  const row = known.find((item) => item.id === id);
  if (row) return row;
  try { return await getRecord(table.vci, id, fieldIds); }
  catch (error) { if (error.status === 404) return null; throw error; }
}

/**
 * Hides every report whose box was cleared: the current one, and earlier ones
 * the box had released. The latest report that is still allowed takes its place.
 */
async function dropUnticked(uid, known = []) {
  const ref = releaseRef(uid);
  const [current, earlier] = await Promise.all([ref.get(), ref.collection('history').limit(50).get()]);
  const suspects = [current.data(), ...earlier.docs.map((doc) => doc.data())]
    .filter((item) => isTeable(item) && !item.withdrawnAt && item.reportId).map((item) => item.reportId);
  const cleared = [];
  for (const id of new Set(suspects)) if (!ticked(await reportRow(id, known))) cleared.push(id);
  if (!cleared.length) return false;
  const at = new Date().toISOString();
  const outcome = await db().runTransaction(async (tx) => {
    const release = (await tx.get(ref)).data();
    const history = (await tx.get(ref.collection('history').limit(50))).docs;
    const feedbackRef = db().collection('candidateFeedback').doc(uid);
    const feedback = (await tx.get(feedbackRef)).data();
    const gone = (item) => isTeable(item) && !item.withdrawnAt && cleared.includes(item.reportId);
    const hidden = history.filter((doc) => gone(doc.data()));
    hidden.forEach((doc) => tx.update(doc.ref, { withdrawnAt: at }));
    const currentGone = gone(release);
    if (!hidden.length && !currentGone) return null;
    const withdrawals = [...(release?.withdrawals || []), ...[...hidden.map((doc) => doc.data()), ...(currentGone ? [release] : [])]
      .map(({ reportId }) => ({ reportId, at }))];
    if (!currentGone) { tx.update(ref, { withdrawals }); return { empty: false }; }
    const [previous] = history.filter((doc) => !doc.data().withdrawnAt && !hidden.includes(doc) && doc.data().reportId)
      .sort((a, b) => String(b.data().vciReleasedAt).localeCompare(String(a.data().vciReleasedAt)));
    if (!previous) { tx.set(ref, { ...release, withdrawnAt: at, withdrawals }); return { empty: true }; }
    const { report: _, feedback: words, ...kept } = previous.data();
    tx.set(ref, { ...kept, settledAt: kept.settledAt || at, withdrawals });
    tx.delete(previous.ref);
    if (words || feedback) tx.set(feedbackRef, { reportId: kept.reportId, content: words || null, updatedAt: at });
    return { empty: false };
  });
  if (!outcome) return false;
  if (outcome.empty) {
    const account = await findAccountByFirebaseUid(uid);
    if (account?.fields.has_completed_vci) await updateAccount(account.id, { has_completed_vci: false });
  }
  return true;
}

/** Makes `row` the current report, once, however many requests arrive together. */
async function publish(uid, row, candidateId, before) {
  const ref = releaseRef(uid);
  const request = db().collection('vciRequests').doc(uid);
  const old = isLive(before) && before.reportId !== row.id ? await reportRow(before.reportId) : null;
  const at = new Date().toISOString();
  return db().runTransaction(async (tx) => {
    const now = (await tx.get(ref)).data();
    const asked = (await tx.get(request)).data();
    const feedback = (await tx.get(db().collection('candidateFeedback').doc(uid))).data();
    if (now?.reportId !== before?.reportId || Boolean(now?.withdrawnAt) !== Boolean(before?.withdrawnAt)) return false;
    // An administrator is saving a new assessment for this person right now.
    if (asked?.status === 'Publishing') return false;
    if (old) {
      const { withdrawals: _, ...kept } = now;
      tx.set(ref.collection('history').doc(old.id), { ...kept, candidateId: now.candidateId || candidateId,
        report: scorecard(byName(old)), feedback: feedback?.reportId === old.id ? feedback.content : null });
    }
    tx.delete(ref.collection('history').doc(row.id)); // released again after it was withdrawn
    tx.set(ref, { reportId: row.id, candidateId, vciReleasedAt: at, source: 'teable', withdrawals: now?.withdrawals || [] });
    if (OPEN.includes(asked?.status)) tx.update(request, { status: 'Completed', reportId: row.id, completedAt: at });
    return true;
  });
}

/** What follows a release: the account flag and one notification. Repeating it is harmless. */
async function settle(user, release) {
  const account = await ensureTeableAccount(user);
  if (!account.fields.has_completed_vci) await updateAccount(account.id, { has_completed_vci: true });
  const again = (release.withdrawals || []).filter((item) => item.reportId === release.reportId).length;
  await publishNotification({ uid: user.uid, eventId: release.reportId + (again ? `:${again}` : ''), title: 'VCI report available',
    body: 'Your Voltare Competency Index report is ready.', type: 'VCI_AVAILABLE' });
  await db().runTransaction(async (tx) => {
    const now = (await tx.get(releaseRef(user.uid))).data();
    if (now?.reportId === release.reportId && !now.withdrawnAt) tx.update(releaseRef(user.uid), { settledAt: new Date().toISOString() });
  });
}

/**
 * Brings one candidate's release in line with Teable. `user` must have a
 * verified email and `candidate` must be their own Master Candidate record.
 * Shown only when the sign-in, the Master Candidate and the report agree on the
 * email address, one candidate alone holds the ID, and the scores are complete.
 */
async function syncRelease(user, candidate) {
  const id = text(candidate.fields[candidateField.uniqueId]);
  const read = async () => (await releaseRef(user.uid).get()).data();
  const rowsFor = (tableId, fieldId) => queryRecords(tableId, { ...fieldIds, filter: exact(fieldId, id), take: 100, forceRefresh: true })
    .then(({ records }) => records.filter((row) => text(row.fields[fieldId]) === id));
  const [reports, owners] = completeId(id)
    ? await Promise.all([rowsFor(table.vci, vciField.uniqueId), rowsFor(table.candidates, candidateField.uniqueId)]) : [[], []];
  if (await dropUnticked(user.uid, reports)) await log('vci_withdrawn', user.uid, candidate, user, false);

  const allowed = [];
  for (const row of reports.filter(ticked)) {
    const owner = identify(row, owners);
    if (!owner.email || owner.candidate.id !== candidate.id || normalizeEmail(owner.email) !== normalizeEmail(user.email) || problems(row).length) continue;
    if (owner.missing) {
      await updateRecords(table.vci, [{ id: row.id, fields: { [vciField.email]: owner.email } }], { ...fieldIds, typecast: false });
      row.fields[vciField.email] = owner.email;
    }
    allowed.push(row);
  }
  const [best] = allowed.sort(newestFirst);
  let current = await read();
  let published = false;
  if (best) {
    if (!isLive(current) || current.reportId !== best.id) {
      const shown = isLive(current) ? await reportRow(current.reportId, reports) : null;
      if (!shown || String(best.createdTime || '') > String(shown.createdTime || '')) {
        published = await publish(user.uid, best, id, current);
        if (published) await log('vci_released', user.uid, candidate, user, true);
        current = await read();
      }
    } else if (!isTeable(current)) {
      // Released in the portal, and now ticked too: from here on the box decides.
      const now = new Date().toISOString();
      await releaseRef(user.uid).update({ source: 'teable', settledAt: now });
      current = await read();
    }
    if (isLive(current) && isTeable(current) && !current.settledAt) {
      // The report is released already; whatever fails here is tried again next time.
      try { await settle(user, current); current = await read(); }
      catch (error) { logFailure(error, {}, 'VCI_RELEASE_SETTLE'); }
    }
  }
  // Ticked and released, but no longer correct (scores removed, email changed):
  // kept back until it is corrected in Teable.
  const own = isLive(current) && isTeable(current) && reports.find((row) => row.id === current.reportId);
  return { current, published, blocked: Boolean(own) && !allowed.includes(own) };
}

// ---------- the regular check ----------

const EMAILS_EVERY = 30 * 60 * 1000;
const TRY_AGAIN = 30 * 60 * 1000;
const PEOPLE_PER_CHECK = 50;
const checked = new Map(); // report -> what it said when it was last handled
let released = null; // uid -> report released by the box
let emailsAt = 0;
let running = null;

const candidateColumns = [candidateField.uniqueId, candidateField.name, candidateField.email, candidateField.college];
const reportColumns = [...Object.values(vciField), 'fldnyNkBjdhV3x5hjax'];
const readTables = (options) => Promise.all([
  snapshot(table.vci, reportColumns, options), snapshot(table.candidates, candidateColumns, options)]);

/** Fills the email of every report that belongs to exactly one candidate. Never replaces one. */
async function syncEmails() {
  const [reports, candidates] = await readTables({ fresh: true });
  const byId = indexCandidates(candidates.rows);
  const todo = reports.rows.map((row) => ({ row, owner: identify(row, byId.get(text(row.fields[vciField.uniqueId]))) }))
    .filter(({ owner }) => owner.email && owner.missing);
  for (let i = 0; i < todo.length; i += 100) {
    await updateRecords(table.vci, todo.slice(i, i + 100).map(({ row, owner }) => ({ id: row.id, fields: { [vciField.email]: owner.email } })),
      { ...fieldIds, typecast: false });
  }
  todo.forEach(({ row, owner }) => { row.fields[vciField.email] = owner.email; });
  emailsAt = Date.now();
  return todo.length;
}

async function candidateUser(firebaseUser) {
  if (!firebaseUser || firebaseUser.disabled || !firebaseUser.emailVerified || !firebaseUser.email) return null;
  const profile = (await db().collection(config.profileCollection).doc(firebaseUser.uid).get()).data();
  return profile?.role === 'candidate' && !['deleted', 'suspended'].includes(profile.accountStatus)
    ? { uid: firebaseUser.uid, email: firebaseUser.email, emailVerified: true, role: 'candidate' } : null;
}

async function check() {
  const result = { ticked: 0, released: 0, withdrawn: 0, waiting: 0, emails: 0 };
  if (Date.now() - emailsAt >= EMAILS_EVERY) result.emails = await syncEmails();
  const rows = await fetchAllRecords(table.vci, { ...fieldIds, forceRefresh: true,
    filter: { conjunction: 'and', filterSet: [{ fieldId: vciField.release, operator: 'is', value: true }] } });
  result.ticked = rows.length;

  if (!released) {
    const { docs } = await db().collection('vciReleases').where('source', '==', 'teable').get();
    released = new Map(docs.filter((doc) => isLive(doc.data())).map((doc) => [doc.id, doc.data().reportId]));
  }
  const on = new Set(rows.map((row) => row.id));
  for (const [uid, reportId] of [...released]) {
    if (on.has(reportId)) continue;
    if (await dropUnticked(uid, rows)) { result.withdrawn++; await log('vci_withdrawn', uid, null, null, false); }
    const now = (await releaseRef(uid).get()).data();
    if (isLive(now) && isTeable(now)) released.set(uid, now.reportId); else released.delete(uid);
    checked.delete(reportId);
  }

  const print = (row) => documentKey(JSON.stringify(row.fields));
  const due = rows.filter((row) => { const last = checked.get(row.id); return !last || last.print !== print(row) || (last.again && Date.now() > last.again); });
  if (!due.length) return result;
  const unnamed = due.filter((row) => !normalizeEmail(row.fields[vciField.email]));
  const owners = unnamed.length ? indexCandidates(await queryAnyOf(table.candidates, candidateField.uniqueId,
    unnamed.map((row) => text(row.fields[vciField.uniqueId])), fieldIds)) : new Map();
  const emailOf = (row) => normalizeEmail(row.fields[vciField.email]) || normalizeEmail(identify(row, owners.get(text(row.fields[vciField.uniqueId]))).email);
  const emails = [...new Set(due.map(emailOf).filter((email) => email && /^[^\s@]+@[^\s@]+$/.test(email)))];
  const accounts = new Map();
  for (let i = 0; i < emails.length; i += 100) {
    const { users } = await getFirebaseAdmin().auth().getUsers(emails.slice(i, i + 100).map((email) => ({ email })));
    users.forEach((user) => accounts.set(normalizeEmail(user.email), user));
  }
  const { assignIdentity } = require('./identity');
  let people = 0;
  for (const row of due) {
    const account = accounts.get(emailOf(row));
    if (!account) { result.waiting++; continue; } // not signed up yet: looked up again next time
    if (++people > PEOPLE_PER_CHECK) break;
    let done = false;
    try {
      const user = await candidateUser(account);
      if (user) {
        const candidate = await assignIdentity(user);
        const { current, published } = await syncRelease(user, candidate);
        if (published) result.released++;
        if (isLive(current) && isTeable(current)) {
          released.set(user.uid, current.reportId);
          done = current.reportId === row.id && Boolean(current.settledAt);
        }
      }
    } catch (error) {
      if (!error.publicCode) logFailure(error, {}, 'VCI_RELEASE');
    }
    checked.set(row.id, { print: print(row), ...(done ? {} : { again: Date.now() + TRY_AGAIN }) });
  }
  return result;
}
/** One check at a time; callers that arrive meanwhile share it. */
const checkTeable = ({ emails = false } = {}) => {
  if (emails) emailsAt = 0;
  running ||= check().finally(() => { running = null; });
  return running;
};

/** Checks shortly after the server wakes, then every few minutes. */
function start() {
  const seconds = Number(process.env.VCI_RELEASE_CHECK_SECONDS ?? 300);
  if (!(seconds > 0)) return;
  const run = () => checkTeable().catch((error) => logFailure(error, {}, 'VCI_RELEASE'));
  setTimeout(run, 20000).unref();
  setInterval(run, Math.max(60, seconds) * 1000).unref();
}

// ---------- the administrator's list ----------

const STATUSES = ['pending', 'released', 'identity', 'incomplete', 'withdrawn'];
async function releaseStates() {
  const [current, history] = await Promise.all([db().collection('vciReleases').get(), db().collectionGroup('history').get()]);
  const states = new Map();
  const add = (data, uid) => { if (data.reportId) states.set(data.reportId, { uid, state: data.withdrawnAt ? 'withdrawn' : 'released', releasedAt: data.vciReleasedAt, withdrawnAt: data.withdrawnAt }); };
  current.docs.forEach((doc) => (doc.data().withdrawals || []).forEach(({ reportId, at }) => states.set(reportId, { uid: doc.id, state: 'withdrawn', withdrawnAt: at })));
  history.docs.filter((doc) => doc.ref.parent.parent?.parent?.id === 'vciReleases').forEach((doc) => add(doc.data(), doc.ref.parent.parent.id));
  current.docs.forEach((doc) => add(doc.data(), doc.id));
  return states;
}

const person = (row) => ({ name: text(row.fields[candidateField.name]), uniqueId: text(row.fields[candidateField.uniqueId]),
  email: text(row.fields[candidateField.email]), college: text(row.fields[candidateField.college]) });

/** Every report in Teable with the reason it is or is not visible to its candidate. */
async function listReports({ fresh = false } = {}) {
  const [[reports, candidates], states] = await Promise.all([readTables(fresh ? { ttlMs: 20000 } : { ttlMs: 2 * 60 * 1000, staleMs: 60 * 60 * 1000 }), releaseStates()]);
  const byId = indexCandidates(candidates.rows);
  const suggest = suggester(byId);
  const items = reports.rows.map((row) => {
    const uniqueId = text(row.fields[vciField.uniqueId]);
    const owner = identify(row, byId.get(uniqueId));
    const bad = problems(row);
    const known = states.get(row.id);
    const score = scorecard(byName(row));
    const status = known?.state || (owner.reason ? 'identity' : bad.length ? 'incomplete' : 'pending');
    const suggestions = owner.reason === 'NO_CANDIDATE' ? suggest(uniqueId) : [];
    return { id: row.id, status, uniqueId, name: owner.candidate ? person(owner.candidate).name : '', college: owner.candidate ? person(owner.candidate).college : '',
      email: text(row.fields[vciField.email]), candidateEmail: owner.candidate ? person(owner.candidate).email : '',
      createdAt: row.createdTime || null, overall: score.matrix, final: score.final, reportStatus: text(row.fields[vciField['Report Status']]),
      ticked: ticked(row), reason: owner.reason || (bad.length ? 'INCOMPLETE' : ''), problems: [...(owner.message ? [owner.message] : []), ...bad],
      suggestions: suggestions.slice(0, 5).map(({ row: match, differs }) => ({ ...person(match), differs })), suggestionCount: suggestions.length,
      releasedAt: known?.releasedAt || null, withdrawnAt: known?.withdrawnAt || null, row };
  });
  return { items, checkedAt: new Date(Math.min(reports.at, candidates.at)).toISOString() };
}

/** The box is the authority for a report it released or withdrew. */
async function assertPortalMay(uid) {
  if (isTeable((await releaseRef(uid).get()).data())) {
    throw workflowError(409, 'VCI_TEABLE_CONTROLLED', 'This report is controlled by "VCI Release to Production" in Teable. Change the box there.');
  }
}
const reset = () => { checked.clear(); released = null; emailsAt = 0; };

module.exports = { syncRelease, checkTeable, syncEmails, listReports, assertPortalMay, start, isLive, isTeable, STATUSES, reset };
