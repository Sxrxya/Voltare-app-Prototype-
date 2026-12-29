const { config } = require('../config/env');
const { getFirebaseAdmin } = require('../middleware/auth');
const { DEVICE_TOKENS_COLLECTION } = require('./fcmService');
const { writeActivity } = require('./adminStore');
const { recordSecurityEvent } = require('./auditService');
const { documentKey, workflowError } = require('./operationGuard');
const { logFailure } = require('./requestErrors');
const { inboxFor } = require('./recruitmentNotifications');
const { queryRecords, deleteRecord } = require('./teable/teableService');
const { APP_ACCOUNTS_FIELDS } = require('./teableClient');
const { table, candidateField, normalizeEmail, rowsByEmail } = require('./recruitment');
const { DELETIONS, labelFor, retentionDecision, settled, redactLogs } = require('./recruitmentErasure');

// Deleting an account needs a sign-in from the last few minutes, not just a phone left unlocked.
const RECENT_SIGN_IN_SECONDS = 10 * 60;

async function removeAll(db, query) {
  const { docs } = await query.get();
  for (let i = 0; i < docs.length; i += 400) {
    const batch = db.batch();
    docs.slice(i, i + 400).forEach((doc) => batch.delete(doc.ref));
    await batch.commit();
  }
  return docs.length;
}

/** Hands a leaving officer's open work to a colleague, or closes the college. */
async function leaveCollege(db, uid, profile) {
  const profiles = db.collection(config.profileCollection);
  const roster = db.collection('collegeRosterSuggestions');
  if (!profile.institutionId) return;
  const members = (await profiles.where('institutionId', '==', profile.institutionId).get()).docs;
  const colleague = members.find((doc) => doc.id !== uid && doc.data().role === 'college' &&
    doc.data().collegeApprovalStatus === 'approved');
  const own = (await roster.where('collegeId', '==', uid).get()).docs;
  const students = colleague ? [] : members.filter((doc) => doc.data().role === 'candidate');
  const changes = [
    ...own.map((doc) => (batch) => (colleague ? batch.update(doc.ref, { collegeId: colleague.id }) : batch.delete(doc.ref))),
    ...students.map((doc) => (batch) => batch.update(doc.ref, { institutionId: null })),
  ];
  for (let i = 0; i < changes.length; i += 400) {
    const batch = db.batch();
    changes.slice(i, i + 400).forEach((change) => change(batch));
    await batch.commit();
  }
}

/** Removes the app's own Teable row, with the photo and resume saved in it. */
async function deleteAppAccount(user) {
  if (!config.teableTableAppAccounts) return { left: [], trash: [] };
  const { records } = await queryRecords(config.teableTableAppAccounts, {
    take: 100, fieldKeyType: 'id', forceRefresh: true,
    filter: { conjunction: 'and', filterSet: [{ fieldId: APP_ACCOUNTS_FIELDS.firebaseUid, operator: 'is', value: user.uid }] },
  });
  const left = [];
  const trash = [];
  for (const row of records.filter((item) => item.fields[APP_ACCOUNTS_FIELDS.firebaseUid] === user.uid)) {
    try {
      await deleteRecord(config.teableTableAppAccounts, row.id, { actor: { uid: user.uid } });
      trash.push({ table: 'app_accounts', id: row.id });
    } catch (error) {
      if (error.status === 404) continue;
      // The Teable token may not be allowed to delete. The person still gets
      // their deletion, and an administrator is asked to remove this row.
      if (error.status !== 403) throw error;
      left.push(row.id);
    }
  }
  return { left, trash };
}

/** Every candidate row that belongs to this person, linked to the app or not. */
async function candidateRecordsOf(db, user, profile, link, previous) {
  const owners = db.collection('voltareCandidateOwners');
  const ids = new Set([profile.candidateRecord, link?.candidateId, ...(previous.candidateRecords || [])].filter(Boolean));
  (await owners.where('uid', '==', user.uid).get()).docs.forEach((doc) => ids.add(doc.id));
  // An unverified address proves nothing about whose records these are.
  if ((profile.role || user.role) === 'candidate' && user.emailVerified && user.email) {
    const rows = await rowsByEmail(table.candidates, candidateField.email, normalizeEmail(user.email))
      .catch((error) => { if (error.publicCode === 'CANDIDATE_MATCH_AMBIGUOUS') return []; throw error; });
    for (const row of rows) {
      const owner = (await owners.doc(row.id).get()).data()?.uid;
      if (!owner || owner === user.uid) ids.add(row.id);
    }
  }
  return [...ids];
}

/** A later decision about the same candidate replaces an earlier one. */
async function supersede(db, uid, candidateRecords) {
  if (!candidateRecords.length) return;
  const { docs } = await db.collection(DELETIONS).where('candidateRecords', 'array-contains-any', candidateRecords.slice(0, 30)).get();
  for (const doc of docs.filter((item) => item.id !== uid)) {
    const row = { ...doc.data(), candidateRecords: [], outcome: 'superseded' };
    await doc.ref.set({ ...row, ...settled(row) });
  }
}

/**
 * Deletes an app account. Every step can be repeated, and the sign-in itself
 * goes last, so an interrupted deletion can simply be tried again.
 *
 * The account goes whatever [choice] says about recruitment's records. With
 * consent those stay until it expires or is withdrawn; without it they are due
 * for erasure at once, which an administrator authorizes.
 */
async function deleteAccount(user, choice) {
  if (['superAdmin', 'administrator'].includes(user.role)) {
    throw workflowError(403, 'ADMIN_DELETE_FORBIDDEN', 'Administrator accounts are removed by Voltare, not from the app.');
  }
  if (!user.authTime || Date.now() / 1000 - user.authTime > RECENT_SIGN_IN_SECONDS) {
    throw workflowError(403, 'REAUTH_REQUIRED', 'Sign in again to confirm that you want to delete this account.');
  }
  const admin = getFirebaseAdmin();
  const db = admin.firestore();
  const { uid } = user;
  const profileRef = db.collection(config.profileCollection).doc(uid);
  const record = db.collection(DELETIONS).doc(uid);
  const profile = (await profileRef.get()).data() || {};
  const previous = (await record.get()).data() || {};
  const linkRef = db.collection('voltareCandidateLinks').doc(documentKey(uid));
  const candidateRecords = await candidateRecordsOf(db, user, profile, (await linkRef.get()).data(), previous);
  const candidateId = profile.candidateUniqueId || previous.candidateId || '';
  // Scores written before an ID was corrected carry the earlier one.
  const previousIds = [...new Set([...(profile.candidateIdHistory || []), ...(previous.previousIds || [])])];
  const now = new Date().toISOString();
  const retention = retentionDecision(choice, candidateRecords.length > 0, now);
  const base = {
    uid, role: profile.role || user.role, candidateRecords, candidateId, previousIds, retention,
    requestedAt: previous.requestedAt || now, eraseAt: retention.expiresAt || now, trash: previous.trash || [],
  };
  await record.set({ ...base, status: 'processing', dueAt: now });
  await supersede(db, uid, candidateRecords);

  const { left, trash } = await deleteAppAccount(user);
  if (trash.length) base.trash = [...base.trash, ...trash];
  await record.update({ trash: base.trash });
  if (profile.role === 'college') await leaveCollege(db, uid, profile);

  // Receipts are stored under a hash, and the older ones do not name the account.
  const receipts = (await db.collection('voltareApplicationSubmissions').get()).docs.filter((doc) =>
    (doc.data().results || []).some((item) => item.application?.candidateId === uid) || doc.data().uid === uid);
  const email = String(user.email || '').trim().toLowerCase();
  await Promise.all([
    ...receipts.map((doc) => db.recursiveDelete(doc.ref)),
    ...['vciRequests', 'vciReleases'].map((name) => db.recursiveDelete(db.collection(name).doc(uid))),
    ...['candidateFeedback', 'identityReviews', 'candidateSyncQueue', 'candidateRegistrations', 'candidateIdAssignments',
      'accountTypeRequests'].map((name) => db.collection(name).doc(uid).delete()),
    db.recursiveDelete(inboxFor(db, uid).parent),
    db.collection('voltareApplicationLocks').doc(documentKey(uid)).delete(),
    ...[documentKey('app-account', uid), ...(email ? [documentKey('candidate', email)] : [])]
      .map((key) => db.collection('voltarePendingCreates').doc(key).delete()),
    // Released so that someone who returns can be matched to their record by verified email.
    linkRef.delete(),
    removeAll(db, db.collection('voltareCandidateOwners').where('uid', '==', uid)),
    removeAll(db, db.collection('candidateIdReservations').where('uid', '==', uid)),
    removeAll(db, db.collection(DEVICE_TOKENS_COLLECTION).where('uid', '==', uid)),
    ...(email ? [removeAll(db, db.collection('collegeRosterSuggestions').where('email', '==', email))] : []),
  ]);

  await Promise.all([profileRef.delete(), db.collection(config.sessionCollection).doc(uid).delete()]);
  await admin.auth().deleteUser(uid).catch((error) => { if (error.code !== 'auth/user-not-found') throw error; });
  await profileRef.delete(); // an open app may have recreated it a moment ago
  const row = { ...base, completedAt: new Date().toISOString(), appAccountRows: left };
  await record.set({ ...row, ...settled(row) });
  await redactLogs(db, uid, [uid]).catch((error) => logFailure(error, {}, 'DELETION_REDACTION'));
  await Promise.all([
    writeActivity(admin, { adminUserId: uid, actorRole: row.role, actorName: 'Account owner', action: 'account_deleted',
      targetId: uid, targetName: labelFor(uid), newStatus: `retention_${retention.decision}`, result: 'success' })
      .catch((error) => logFailure(error, {}, 'DELETION_ACTIVITY')),
    recordSecurityEvent(admin, { actorUid: uid, eventType: 'account_deleted', targetResourceId: uid, result: 'success',
      metadata: { retention: retention.decision, months: retention.months, policyVersion: retention.policyVersion, preselected: retention.preselected } }),
  ]);
  return { deleted: true, retention: retention.decision, keptUntil: candidateRecords.length ? retention.expiresAt || null : null,
    erasurePending: candidateRecords.length > 0 && retention.decision !== 'granted' };
}

module.exports = { RECENT_SIGN_IN_SECONDS, deleteAccount };
