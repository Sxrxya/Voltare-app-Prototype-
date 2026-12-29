const { config } = require('../config/env');
const { collegeStatus } = require('./collegeStatus');
const { emailDomainType } = require('./collegeEmailPolicy');
const { resolveAccess, isPrimaryEmail } = require('./adminAccess');

const PROFILE_COLLECTION = config.profileCollection;
const ACTIVITY_COLLECTION = config.adminActivityCollection;
const ALLOWED_PROFILE_ROLES = new Set(['candidate', 'recruiter', 'college']);

function isoDate(value) {
  if (!value) return '';
  if (typeof value.toDate === 'function') return value.toDate().toISOString();
  const parsed = new Date(value);
  return Number.isNaN(parsed.getTime()) ? '' : parsed.toISOString();
}

function roleForUser(user, profile = {}) {
  const email = String(user.email || '').trim().toLowerCase();
  const claimRole = String(user.customClaims?.role || '').trim().toLowerCase();

  // Every administrator, whatever their level: none of them is managed as a
  // candidate, recruiter or college account.
  if (resolveAccess({ uid: user.uid, email, emailVerified: user.emailVerified, claims: user.customClaims || {} }, profile) ||
      isPrimaryEmail(email, user.emailVerified)) {
    return 'super_admin';
  }
  if (
    claimRole === 'recruiter' ||
    config.recruiterEmails.includes(email) ||
    profile.role === 'recruiter'
  ) {
    return 'recruiter';
  }
  if (ALLOWED_PROFILE_ROLES.has(profile.role)) return profile.role;
  if (claimRole === 'college') return 'college';
  return 'candidate';
}

function mapManagedUser(user, profile = {}) {
  const role = roleForUser(user, profile);
  const isCollege = role === 'college';
  return {
    id: user.uid,
    email: user.email || '',
    emailVerified: user.emailVerified === true,
    candidateUniqueId: profile.candidateUniqueId || '',
    identityReview: !!profile.identityReview,
    fullName: profile.fullName || user.displayName || '',
    role,
    status: user.disabled || profile.status === 'inactive' ? 'inactive' : 'active',
    providers: (user.providerData || []).map((provider) => provider.providerId),
    createdAt: isoDate(user.metadata?.creationTime || profile.createdAt),
    phone: profile.phone || user.phoneNumber || '',
    collegeId: profile.collegeId || '',
    collegeName: profile.collegeName || profile.institutionName || '',
    department: profile.department || '',
    graduationYear: profile.graduationYear || null,
    linkedinUrl: profile.linkedinUrl || '',
    companyName: profile.companyName || '',
    designation: profile.representativeDesignation || '',
    address: profile.institutionAddress || '',
    collegeApprovalStatus: isCollege ? collegeStatus(profile, user.emailVerified) : '',
    ...(isCollege ? {
      emailType: emailDomainType(user.email, config.collegeAllowedDomains),
      statusReason: profile.collegeApprovalReason || profile.collegeRejectionReason || '',
      website: profile.collegeWebsite || '',
      city: profile.city || '',
      state: profile.state || '',
      universityAffiliation: profile.universityAffiliation || '',
      institutionId: profile.institutionId || '',
      submittedAt: profile.collegeSubmittedAt || isoDate(profile.createdAt),
      reviewedAt: isoDate(profile.collegeReviewedAt),
      additionalOfficer: Boolean(profile.officerOf),
      previousRole: profile.previousRole || '',
    } : {}),
  };
}

const pendingUsers = new WeakMap();
async function listManagedUsers({firebaseAdmin,role,query='',status=''}) {
  let pending=pendingUsers.get(firebaseAdmin);
  if(!pending){
    pending=scanManagedUsers(firebaseAdmin);
    pendingUsers.set(firebaseAdmin,pending);
    pending.finally(()=>{if(pendingUsers.get(firebaseAdmin)===pending)pendingUsers.delete(firebaseAdmin);}).catch(()=>{});
  }
  const users=await pending;
  const search=query.trim().toLowerCase();
  return users.filter(user=>(!role||user.role===role)&&(!status||user.status===status)&&
    (!search||[user.fullName,user.email,user.collegeName,user.candidateUniqueId,user.phone].join(' ').toLowerCase().includes(search)));
}
async function scanManagedUsers(firebaseAdmin) {
  const db = firebaseAdmin.firestore();
  const auth = firebaseAdmin.auth();
  const matches = [];
  let pageToken;

  do {
    const page = await auth.listUsers(1000, pageToken);
    const profileRefs = page.users.map((user) =>
      db.collection(PROFILE_COLLECTION).doc(user.uid)
    );
    const profileDocs = profileRefs.length > 0 ? await db.getAll(...profileRefs) : [];

    for (let index = 0; index < page.users.length; index += 1) {
      const profile = profileDocs[index]?.exists ? profileDocs[index].data() : {};
      const user = mapManagedUser(page.users[index], profile);
      matches.push(user);
    }

    pageToken = page.pageToken;
  } while (pageToken);

  return matches.sort((a, b) => b.createdAt.localeCompare(a.createdAt));
}

// Names are saved with the entry so the log still reads well after an account
// is renamed or deleted.
const shown = (value) => {
  const text = (Array.isArray(value) ? value.join(', ') : String(value ?? '')).replace(/\s+/g, ' ').trim();
  return text.length > 300 ? text.slice(0, 299) + '…' : text;
};
/** `facts` say what the entry is about; `changes` say what is different now. */
const activityDetails = ({ facts = {}, changes = [], ...details }) => {
  const saved = Object.fromEntries(
    ['actorName', 'actorRole', 'actorEmail', 'targetName', 'previousStatus', 'newStatus', 'reason']
      .filter((key) => details[key]).map((key) => [key, String(details[key]).slice(0, 500)])
  );
  const known = Object.entries(facts).map(([label, value]) => ({ label, value: shown(value) })).filter(({ value }) => value);
  if (known.length) saved.facts = known.slice(0, 20);
  if (changes.length) saved.changes = changes.slice(0, 20);
  return saved;
};

/** What differs between two versions, for the fields named in `labels`. */
function changesBetween(labels, before, after) {
  return Object.entries(labels)
    .map(([key, label]) => ({ label, from: shown(before?.[key]), to: shown(after?.[key]), same: String(before?.[key] ?? '') === String(after?.[key] ?? '') }))
    .filter(({ same }) => !same).map(({ label, from, to }) => ({ label, from, to }));
}

function activityRecord(firebaseAdmin, { adminUserId, action, targetId, result, ...details }) {
  return {
    adminUserId,
    action,
    targetRecordId: targetId,
    result,
    ...activityDetails(details),
    createdAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
  };
}

async function writeActivity(firebaseAdmin, entry) {
  const reference = await firebaseAdmin.firestore().collection(ACTIVITY_COLLECTION).add(activityRecord(firebaseAdmin, entry));
  return reference.id;
}

async function setCollegeApprovalWithAudit(
  firebaseAdmin,
  {
    adminUserId,
    targetId,
    profileRef,
    status,
    previousStatus,
    reason = '',
    institutionId = '',
    actorName = '',
    actorRole = '',
    targetName = '',
  }
) {
  const normalizedPrev = String(previousStatus || '').trim().toLowerCase();
  if (normalizedPrev === status) {
    return { statusChanged: false, eventId: null };
  }

  const db = firebaseAdmin.firestore();
  const activityRef = db.collection(ACTIVITY_COLLECTION).doc();
  const actionMap = {
    approved: 'college_approved',
    rejected: 'college_rejected',
    suspended: 'college_suspended',
    needs_info: 'college_info_requested',
    pending: 'college_returned_to_review',
  };
  const updateData = {
    collegeApprovalStatus: status,
    collegeApprovalReason: reason || '',
    collegeReviewedBy: adminUserId,
    collegeReviewedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
    updatedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
  };
  updateData.collegeRejectionReason = status === 'rejected' ? reason || '' : '';
  // Every decision except suspension lifts an earlier suspension, or a
  // rejected or returned college could not open the app to respond.
  updateData.accountStatus = status === 'suspended' ? 'suspended' : 'active';
  if (status === 'approved') {
    updateData.status = 'active';
    if (institutionId) {
      updateData.institutionId = institutionId;
    }
  }

  const batch = db.batch();
  batch.update(profileRef, updateData);
  batch.create(activityRef, {
    adminUserId,
    action: actionMap[status] || 'college_status_updated',
    targetRecordId: targetId,
    ...activityDetails({ actorName, actorRole, targetName }),
    previousStatus: normalizedPrev,
    newStatus: status,
    reason: reason || '',
    result: 'success',
    createdAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
  });
  await batch.commit();
  return { statusChanged: true, eventId: activityRef.id || null };
}

async function setAccountStatusWithAudit(
  firebaseAdmin,
  { adminUserId, targetId, role, email, status, actorName = '', actorRole = '', targetName = '' }
) {
  const disabled = status === 'inactive';
  const activityId = await writeActivity(firebaseAdmin, {
    adminUserId,
    action: disabled ? 'account_deactivated' : 'account_reactivated',
    targetId,
    actorName,
    actorRole,
    targetName,
    previousStatus: disabled ? 'active' : 'inactive',
    newStatus: status,
    facts: { Email: email, 'Account type': role },
    result: 'pending',
  });
  const db = firebaseAdmin.firestore();
  const activityRef = db.collection(ACTIVITY_COLLECTION).doc(activityId);
  const profileRef = db.collection(PROFILE_COLLECTION).doc(targetId);
  let authUpdated = false;

  try {
    await firebaseAdmin.auth().updateUser(targetId, { disabled });
    authUpdated = true;
    await profileRef.set(
      {
        role,
        email,
        status,
        updatedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
    await activityRef.update({ result: 'success' });
  } catch (error) {
    await activityRef.update({
      result: authUpdated ? 'partial' : 'failed',
    });
    throw error;
  }
}

module.exports = {
  PROFILE_COLLECTION,
  ACTIVITY_COLLECTION,
  isoDate,
  roleForUser,
  mapManagedUser,
  listManagedUsers,
  activityRecord,
  writeActivity,
  changesBetween,
  setCollegeApprovalWithAudit,
  setAccountStatusWithAudit,
};
