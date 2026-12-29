const { config } = require('../config/env');
const { OPEN_STATUSES, collegeStatus } = require('./collegeStatus');
const { isoDate } = require('./adminStore');
const { can } = require('./adminAccess');
const { REQUESTS } = require('./accountType');
const { DELETIONS, labelFor, isEraseDue } = require('./recruitmentErasure');

const LIMIT = 250;
const SHOWN = 8;
const REVIEW_REASONS = {
  CORRECTION_REQUEST: 'Asked for a correction', PROFILE_CORRECTION: 'Changed profile details',
  REGISTRATION_CONFLICT: 'Registration number does not match', ID_REVIEW: 'Candidate ID needs review',
  ID_SHARED: 'Candidate ID is already used by someone else', ID_INCOMPLETE: 'Candidate record is missing details',
  CANDIDATE_MATCH_AMBIGUOUS: 'More than one candidate record', CANDIDATE_LINK_CONFLICT: 'Record linked to another account',
  CANDIDATE_EMAIL_CHANGED: 'Email address changed', WRITE_PENDING_REVIEW: 'A save was not confirmed',
};

function deletionTask(row) {
  if (row.status === 'processing') return 'Deletion was interrupted';
  if (isEraseDue(row)) {
    const reason = row.hold ? 'The postponement has ended' : row.retention?.withdrawnAt ? 'Consent was withdrawn'
      : { granted: 'The retention period has ended', declined: 'Did not agree to retention' }[row.retention?.decision];
    return [reason, 'recruitment records must be erased'].filter(Boolean).join(': ');
  }
  if (row.appAccountRows?.length) return 'The app account row must be removed';
  return 'Clear the erased rows from the Teable trash';
}

/** Everything waiting for an administrator. Reads only the open items, so it can be polled. */
async function actionQueue(firebaseAdmin, access) {
  const db = firebaseAdmin.firestore();
  const read = (query) => query.limit(LIMIT).get().then(({ docs }) => docs.map((doc) => ({ id: doc.id, ...doc.data() })));
  const [open, roster, vci, identity, sync, types, deletions] = await Promise.all([
    read(db.collection(config.profileCollection).where('collegeApprovalStatus', 'in', OPEN_STATUSES)),
    read(db.collection('collegeRosterSuggestions').where('status', '==', 'Pending')),
    read(db.collection('vciRequests').where('status', 'in', ['Pending', 'Approved', 'Scheduled', 'Publishing'])),
    read(db.collection('identityReviews')),
    read(db.collection('candidateSyncQueue')),
    read(db.collection(REQUESTS)),
    read(db.collection(DELETIONS).where('dueAt', '<=', new Date().toISOString())),
  ]);
  const colleges = open.filter((row) => row.role === 'college');
  const verified = new Map();
  for (let i = 0; i < colleges.length; i += 100) {
    const { users } = await firebaseAdmin.auth().getUsers(colleges.slice(i, i + 100).map(({ id }) => ({ uid: id })));
    users.forEach((user) => verified.set(user.uid, user.emailVerified === true));
  }
  // A profile whose sign-in no longer exists cannot be reviewed.
  const registered = colleges.filter((row) => verified.has(row.id))
    .map((row) => ({ ...row, status: collegeStatus(row, verified.get(row.id)) }));
  const college = (row) => ({ id: row.id, title: row.institutionName || row.collegeName || row.email || 'College',
    subtitle: [row.fullName, row.email].filter(Boolean).join(' · '), at: row.collegeSubmittedAt || isoDate(row.createdAt) });
  const group = (rows, item) => ({
    count: rows.length,
    items: rows.map(item).sort((a, b) => String(b.at || '').localeCompare(String(a.at || ''))).slice(0, SHOWN),
  });
  const queue = {
    generatedAt: new Date().toISOString(),
    groups: {
      colleges: group(registered.filter((row) => row.status === 'pending'), college),
      awaitingEmail: group(registered.filter((row) => row.status !== 'pending'), college),
      roster: group(roster, (row) => ({ id: row.id, title: row.email, subtitle: row.college || '', at: row.submittedAt })),
      vci: group(vci, (row) => ({ id: row.id, title: row.name || row.email || row.candidateId || 'Candidate',
        subtitle: `${row.type === 'Reassessment' ? 'Reassessment' : 'First assessment'} · ${row.status}`, at: row.requestedAt })),
      identity: group([...identity, ...sync.map((row) => ({ ...row, reason: 'SYNC' }))], (row) => ({ id: row.id,
        title: row.email || 'Candidate record not updated', at: row.requestedAt || row.updatedAt,
        subtitle: REVIEW_REASONS[row.reason] || (row.reason === 'SYNC' ? 'Profile change waiting to be saved' : 'Correction request') })),
      accountTypes: group(types, (row) => ({ id: row.id, title: row.institutionName || row.email,
        subtitle: `${row.email} · registered as a candidate`, at: row.requestedAt })),
      deletions: group(deletions, (row) => ({ id: row.id, title: row.candidateId ? `Candidate ID ${row.candidateId}` : labelFor(row.id),
        subtitle: deletionTask(row), at: row.dueAt })),
    },
  };
  // Only what this administrator can open.
  const owner = { colleges: 'colleges', awaitingEmail: 'colleges', roster: 'colleges', vci: 'vci', identity: 'candidates' };
  for (const key of Object.keys(queue.groups)) {
    if (owner[key] ? !can(access, owner[key]) : access.level !== 'super_admin') delete queue.groups[key];
  }
  return queue;
}

module.exports = { actionQueue };
