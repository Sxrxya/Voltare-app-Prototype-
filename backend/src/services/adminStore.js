const { config } = require('../config/env');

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

  if (
    user.customClaims?.admin === true ||
    ['admin', 'superadmin', 'super_admin'].includes(claimRole) ||
    (user.emailVerified === true && config.adminEmails.includes(email))
  ) {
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
  return {
    id: user.uid,
    email: user.email || '',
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
    collegeApprovalStatus:
      role === 'college' ? profile.collegeApprovalStatus || 'pending' : '',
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
    (!search||`${user.fullName} ${user.email}`.toLowerCase().includes(search)));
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

async function writeActivity(firebaseAdmin, { adminUserId, action, targetId, result }) {
  const db = firebaseAdmin.firestore();
  const record = {
    adminUserId,
    action,
    targetRecordId: targetId,
    result,
    createdAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
  };
  const reference = await db.collection(ACTIVITY_COLLECTION).add(record);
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
    pending: 'college_reactivated',
  };
  const updateData = {
    collegeApprovalStatus: status,
    collegeApprovalReason: reason || '',
    collegeReviewedBy: adminUserId,
    collegeReviewedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
    updatedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
  };
  if (status === 'rejected') {
    updateData.collegeRejectionReason = reason || '';
  } else if (status === 'approved') {
    updateData.accountStatus = 'active';
    updateData.status = 'active';
    updateData.collegeRejectionReason = '';
    if (institutionId) {
      updateData.institutionId = institutionId;
    }
  } else if (status === 'suspended') {
    updateData.accountStatus = 'suspended';
  }

  const batch = db.batch();
  batch.update(profileRef, updateData);
  batch.create(activityRef, {
    adminUserId,
    action: actionMap[status] || 'college_status_updated',
    targetRecordId: targetId,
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
  { adminUserId, targetId, role, email, status }
) {
  const disabled = status === 'inactive';
  const activityId = await writeActivity(firebaseAdmin, {
    adminUserId,
    action: disabled ? 'account_deactivated' : 'account_reactivated',
    targetId,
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
  writeActivity,
  setCollegeApprovalWithAudit,
  setAccountStatusWithAudit,
};
