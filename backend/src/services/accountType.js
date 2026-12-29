const crypto = require('node:crypto');
const { config } = require('../config/env');
const { AWAITING_EMAIL, collegeStatus } = require('./collegeStatus');
const { ACTIVITY_COLLECTION, roleForUser } = require('./adminStore');
const { recordSecurityEvent } = require('./auditService');
const { workflowError } = require('./operationGuard');
const { getRecord } = require('./teable/teableService');
const { table, candidateField, fieldIds, linkIds } = require('./recruitment');

const REQUESTS = 'accountTypeRequests';

async function load(firebaseAdmin, uid) {
  const user = await firebaseAdmin.auth().getUser(uid).catch((error) => {
    if (error.code === 'auth/user-not-found') throw workflowError(404, 'ACCOUNT_NOT_FOUND', 'This account no longer exists.');
    throw error;
  });
  const ref = firebaseAdmin.firestore().collection(config.profileCollection).doc(uid);
  const profile = (await ref.get()).data();
  return { user, ref, profile, role: roleForUser(user, profile) };
}

// Candidate and college accounts only: the claims and allowlists that grant
// administrator and recruiter access are managed outside the app.
function check({ user, profile, role }, to) {
  const claim = String(user.customClaims?.role || '').toLowerCase();
  if (!['candidate', 'college'].includes(role) || (claim && claim !== to)) {
    throw workflowError(403, 'ACCOUNT_TYPE_LOCKED', 'Only candidate and college accounts can be corrected here.');
  }
  if (role === to && profile) throw workflowError(409, 'ACCOUNT_TYPE_UNCHANGED', 'This account already has that type.');
  if (to === 'candidate' && collegeStatus(profile) === 'approved') {
    throw workflowError(409, 'COLLEGE_APPROVED', 'Suspend or reject this approved college before changing its account type.');
  }
}

/** What would change, for the administrator to read before confirming. */
async function previewAccountType(firebaseAdmin, uid, to) {
  const account = await load(firebaseAdmin, uid);
  check(account, to);
  const { user, profile } = account;
  let applications = 0;
  if (profile?.candidateRecord) {
    // Unknown counts as "ask first", never as "none".
    applications = await getRecord(table.candidates, profile.candidateRecord, fieldIds)
      .then((row) => linkIds(row.fields[candidateField.applications]).length, () => null);
  }
  const providers = user.providerData.map((item) => item.providerId);
  return {
    uid, email: user.email || '', fullName: profile?.fullName || user.displayName || '',
    from: account.role, to, emailVerified: user.emailVerified === true,
    institutionName: profile?.institutionName || profile?.collegeName || '',
    candidateId: profile?.candidateUniqueId || '', applications,
    needsPassword: to === 'college' && !providers.includes('password'),
  };
}

/**
 * Corrects an account registered under the wrong type. Every profile field and
 * every Teable link stays, so the change can be reversed. A new college always
 * goes through the normal review; it is never approved here.
 */
async function changeAccountType(firebaseAdmin, { uid, to, reason, institutionName = '', confirmApplications = false, actor }) {
  const preview = await previewAccountType(firebaseAdmin, uid, to);
  if (preview.applications !== 0 && !confirmApplications) {
    throw workflowError(409, 'CONFIRM_APPLICATIONS', 'This account has applications. Confirm that they should be kept with it.');
  }
  const { user, ref } = await load(firebaseAdmin, uid);
  const db = firebaseAdmin.firestore();
  const now = new Date().toISOString();
  const { FieldValue } = firebaseAdmin.firestore;
  const activityRef = db.collection(ACTIVITY_COLLECTION).doc();
  let status = '';
  await db.runTransaction(async (tx) => {
    const p = (await tx.get(ref)).data();
    check({ user, profile: p, role: roleForUser(user, p) }, to);
    const from = p?.role || 'candidate';
    const common = {
      role: to, previousRole: from, email: p?.email || user.email || '', fullName: p?.fullName || user.displayName || 'Voltare User',
      roleHistory: FieldValue.arrayUnion({ from, to, at: now, by: actor.uid, reason }), updatedAt: FieldValue.serverTimestamp(),
      ...(p ? {} : { createdAt: FieldValue.serverTimestamp(), status: 'active', accountStatus: 'active' }),
    };
    if (to === 'college') {
      const name = institutionName || p?.institutionName || p?.collegeName || '';
      status = user.emailVerified ? 'pending' : AWAITING_EMAIL;
      tx.set(ref, {
        ...common, collegeId: uid, institutionName: name, collegeName: name,
        // A student's institutionId points at the college that tracks them. It
        // is set aside so this account can never see that college's students.
        candidateInstitutionId: p?.institutionId || null, candidateCollegeName: p?.collegeName || '',
        institutionId: crypto.randomUUID(), collegeApprovalStatus: status, collegeApprovalReason: '',
        collegeRejectionReason: '', collegeSubmittedAt: now,
      }, { merge: true });
    } else {
      tx.set(ref, {
        ...common, collegeId: null, institutionId: p?.candidateInstitutionId || null,
        collegeName: p?.candidateCollegeName ?? p?.collegeName ?? '', officerOf: null,
        collegeApprovalStatus: null, collegeApprovalReason: '', collegeRejectionReason: '', accountStatus: 'active',
      }, { merge: true });
    }
    tx.delete(db.collection(REQUESTS).doc(uid));
    tx.create(activityRef, {
      adminUserId: actor.uid, actorName: actor.fullName || actor.email || '', actorRole: actor.adminLevel, action: 'account_type_corrected',
      targetRecordId: uid, targetName: preview.institutionName || preview.fullName || preview.email,
      previousStatus: from, newStatus: to, reason, result: 'success', createdAt: FieldValue.serverTimestamp(),
    });
  });
  await recordSecurityEvent(firebaseAdmin, {
    actorUid: actor.uid, eventType: 'account_type_corrected', targetResourceId: uid,
    previousStatus: preview.from, newStatus: to, reason, result: 'success',
  });
  return { uid, role: to, collegeApprovalStatus: status, eventId: activityRef.id };
}

module.exports = { REQUESTS, previewAccountType, changeAccountType };
