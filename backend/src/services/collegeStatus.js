const { config } = require('../config/env');

const AWAITING_EMAIL = 'awaiting_email_verification';
const OPEN_STATUSES = [AWAITING_EMAIL, 'pending'];

/**
 * The status to show and enforce. A request is saved at signup, before the
 * email is verified, and moves to review by itself once Firebase says it is.
 * Pass `undefined` for [emailVerified] when it is not known.
 */
function collegeStatus(profile, emailVerified) {
  const stored = String(profile?.collegeApprovalStatus || 'pending').trim().toLowerCase();
  if (stored === AWAITING_EMAIL && emailVerified === true) return 'pending';
  if (stored === 'pending' && emailVerified === false) return AWAITING_EMAIL;
  return stored;
}

/** Saves the move from email verification to admin review, once, and audits it. */
async function settleCollegeStatus(firebaseAdmin, { uid, profile, emailVerified, requestId = '' }) {
  if (profile?.role !== 'college' || profile.collegeApprovalStatus !== AWAITING_EMAIL || emailVerified !== true) {
    return profile;
  }
  const db = firebaseAdmin.firestore();
  const ref = db.collection(config.profileCollection).doc(uid);
  const now = new Date().toISOString();
  const moved = await db.runTransaction(async (tx) => {
    const current = (await tx.get(ref)).data();
    if (current?.role !== 'college' || current.collegeApprovalStatus !== AWAITING_EMAIL) return false;
    tx.update(ref, { collegeApprovalStatus: 'pending', collegeSubmittedAt: now });
    return true;
  });
  if (moved) {
    await logCollegeEvent(firebaseAdmin, {
      uid, profile, action: 'college_email_verified', previousStatus: AWAITING_EMAIL, newStatus: 'pending', requestId,
    });
  }
  return (await ref.get()).data();
}

/** A college's own action, in the admin's activity log and the security log. */
async function logCollegeEvent(firebaseAdmin, { uid, profile, action, previousStatus = '', newStatus = '', requestId = '' }) {
  const { writeActivity } = require('./adminStore');
  const { recordSecurityEvent } = require('./auditService');
  const { logFailure } = require('./requestErrors');
  const name = profile?.institutionName || profile?.collegeName || profile?.email || '';
  await Promise.all([
    writeActivity(firebaseAdmin, {
      adminUserId: uid, actorName: profile?.fullName || profile?.email || '', actorRole: 'college',
      action, targetId: uid, targetName: name, previousStatus, newStatus, result: 'success',
    }).catch((error) => logFailure(error, {}, 'COLLEGE_ACTIVITY')),
    recordSecurityEvent(firebaseAdmin, {
      actorUid: uid, eventType: action, targetResourceId: uid, previousStatus, newStatus, requestId, result: 'success',
    }),
  ]);
}

module.exports = { AWAITING_EMAIL, OPEN_STATUSES, collegeStatus, settleCollegeStatus, logCollegeEvent };
