const crypto = require('node:crypto');
const express = require('express');
const { z } = require('zod');
const {
  requireFirebaseAuth,
  requirePermission,
  requireAdmin,
  requireBrowserOrigin,
  getFirebaseAdmin,
} = require('../middleware/auth');
const {
  PROFILE_COLLECTION,
  ACTIVITY_COLLECTION,
  isoDate,
  roleForUser,
  mapManagedUser,
  listManagedUsers,
  setCollegeApprovalWithAudit,
  setAccountStatusWithAudit,
  activityRecord,
  writeActivity,
} = require('../services/adminStore');
const { can, publicAccess } = require('../services/adminAccess');
const { AUDIT_COLLECTION, recordSecurityEvent } = require('../services/auditService');
const { notifyCollege } = require('../services/recruitmentNotifications');
const { AWAITING_EMAIL, collegeStatus, settleCollegeStatus } = require('../services/collegeStatus');
const { workflowError } = require('../services/operationGuard');
const { previewAccountType, changeAccountType, REQUESTS } = require('../services/accountType');
const { actionQueue } = require('../services/adminQueue');
const { usersCsv } = require('../services/userExport');
const { logFailure } = require('../services/requestErrors');

const router = express.Router();
const adminOnly = [requireFirebaseAuth, requireAdmin, requireBrowserOrigin];
const approvalSchema = z
  .object({
    status: z.enum(['approved', 'rejected', 'suspended', 'needs_info', 'pending']),
    reason: z.string().trim().max(500).optional(),
  })
  .strict();
const accountStatusSchema = z.object({
  status: z.enum(['active', 'inactive']),
}).strict();
const uidSchema = z.string().regex(/^[a-zA-Z0-9_-]{1,128}$/);
const accountTypeSchema = z.object({
  to: z.enum(['candidate', 'college']),
  reason: z.string().trim().min(3).max(500),
  institutionName: z.string().trim().max(180).optional(),
  confirmApplications: z.boolean().optional(),
}).strict();
const userQuerySchema = z.object({
  role: z.enum(['candidate', 'recruiter', 'college']).optional(),
  query: z.string().trim().max(120).optional(),
  status: z.enum(['active', 'inactive']).optional(),
});

async function readActivity(firebaseAdmin, limit = 30) {
  const snapshot = await firebaseAdmin
    .firestore()
    .collection(ACTIVITY_COLLECTION)
    .orderBy('createdAt', 'desc')
    .limit(limit)
    .get();
  const records = snapshot.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
  const names = await accountNames(firebaseAdmin, records.flatMap((record) => [
    record.actorName ? '' : record.adminUserId, record.targetName ? '' : record.targetRecordId,
  ]));
  return records.map((record) => ({
    id: record.id,
    adminUserId: record.adminUserId || '',
    actorEmail: record.actorEmail || '',
    facts: record.facts || [],
    changes: record.changes || [],
    actorName: record.actorName || names.get(record.adminUserId) || '',
    actorRole: record.actorRole || 'admin',
    action: record.action || '',
    targetRecordId: record.targetRecordId || '',
    targetName: record.targetName || names.get(record.targetRecordId) || '',
    previousStatus: record.previousStatus || '',
    newStatus: record.newStatus || '',
    reason: record.reason || '',
    result: record.result || '',
    createdAt: isoDate(record.createdAt),
  }));
}

/** Names for account IDs saved in older entries. Teable record IDs are skipped. */
async function accountNames(firebaseAdmin, values) {
  const uids = [...new Set(values.filter((value) => uidSchema.safeParse(value).success && !/^rec[a-zA-Z0-9]{10,}$/.test(value)))];
  const names = new Map();
  for (let i = 0; i < uids.length; i += 100) {
    const batch = uids.slice(i, i + 100);
    const collection = firebaseAdmin.firestore().collection(PROFILE_COLLECTION);
    const [{ users }, profiles] = await Promise.all([
      firebaseAdmin.auth().getUsers(batch.map((uid) => ({ uid }))),
      firebaseAdmin.firestore().getAll(...batch.map((uid) => collection.doc(uid))),
    ]);
    users.forEach((user) => names.set(user.uid, user.displayName || user.email || ''));
    profiles.forEach((doc) => {
      const p = doc.data();
      const name = p && (p.role === 'college' && (p.institutionName || p.collegeName) || p.fullName);
      if (name && name !== 'Voltare User') names.set(doc.id, name);
    });
  }
  return names;
}

const actorName = (req) => req.user.fullName || req.user.email;
const targetNameOf = (profile, user) => profile?.institutionName || profile?.collegeName || profile?.fullName || user?.email || '';

router.get('/admin/session', ...adminOnly, async (req, res, next) => {
  try {
    const firebaseAdmin = getFirebaseAdmin();
    const authUser = await firebaseAdmin.auth().getUser(req.user.uid);
    const profileSnapshot = await firebaseAdmin
      .firestore()
      .collection(PROFILE_COLLECTION)
      .doc(req.user.uid)
      .get();
    const profile = profileSnapshot.exists ? profileSnapshot.data() : {};
    // Once per sign-in, however often the page is opened with it.
    await firebaseAdmin.firestore().collection(ACTIVITY_COLLECTION).doc(`signin_${req.user.uid}_${req.user.authTime}`).create(activityRecord(firebaseAdmin, {
      adminUserId: req.user.uid, actorName: actorName(req), actorEmail: req.user.email, actorRole: req.user.adminLevel, action: 'administrator_signed_in',
      targetId: req.user.uid, targetName: profile.fullName || req.user.email, result: 'success',
    })).catch((error) => { if (error.code !== 6) logFailure(error, req, 'ADMIN_SIGN_IN_ACTIVITY'); });
    return res.json({
      user: {
        id: req.user.uid,
        email: req.user.email,
        fullName: profile.fullName || authUser.displayName || req.user.email,
        role: 'super_admin',
        adminAccess: publicAccess(req.user.adminAccess),
      },
    });
  } catch (err) {
    return next(err);
  }
});

router.get('/admin/overview', ...adminOnly, async (req, res, next) => {
  try {
    const firebaseAdmin = getFirebaseAdmin();
    const [users, activeJobs] = await Promise.all([
      listManagedUsers({ firebaseAdmin }),
      require('../services/jobAvailability').listings().then(rows=>rows.filter(job=>job.canApply).length).catch(()=>null)
    ]);
    const colleges = users.filter((user) => user.role === 'college');
    const sees = (module) => can(req.user.adminAccess, module);
    const moduleOf = { candidate: 'candidates', recruiter: 'recruiters', college: 'colleges' };
    const recentRegistrations = users
      .filter((user) => user.createdAt && (moduleOf[user.role] ? sees(moduleOf[user.role]) : req.user.adminLevel === 'super_admin'))
      .slice(0, 8)
      .map(({ id, email, fullName, role, createdAt }) => ({
        id,
        email,
        fullName,
        role,
        createdAt,
      }));
    return res.json({
      counts: {
        ...(sees('candidates') ? { candidates: users.filter((user) => user.role === 'candidate').length } : {}),
        ...(sees('recruiters') ? { recruiters: users.filter((user) => user.role === 'recruiter').length } : {}),
        ...(sees('colleges') ? {
        colleges: colleges.length,
        pendingColleges: colleges.filter(
          (user) => user.collegeApprovalStatus === 'pending'
        ).length,
        awaitingColleges: colleges.filter(
          (user) => user.collegeApprovalStatus === AWAITING_EMAIL
        ).length,
        approvedColleges: colleges.filter(
          (user) => user.collegeApprovalStatus === 'approved'
        ).length,
        } : {}),
        activeJobs,
      },
      recentRegistrations,
      recentActivity: req.user.adminLevel === 'super_admin' ? await readActivity(firebaseAdmin) : [],
      availability: {
        activeJobs: activeJobs==null?'Could not load active jobs. Refresh to retry.':'',
      },
    });
  } catch (err) {
    return next(err);
  }
});

router.get('/admin/action-queue', ...adminOnly, async (req, res, next) => {
  try {
    res.set('Cache-Control', 'private, no-store');
    // The open portal asks every minute, so this also tells it of changed access.
    return res.json({ ...await actionQueue(getFirebaseAdmin(), req.user.adminAccess), access: publicAccess(req.user.adminAccess) });
  } catch (err) {
    return next(err);
  }
});

router.get('/admin/users/export', ...adminOnly, requirePermission('users.manage'), async (req, res, next) => {
  try {
    const parsed = userQuerySchema.safeParse(req.query);
    if (!parsed.success) return res.status(400).json({ error: 'INVALID_QUERY', message: 'Invalid user filters.' });
    const firebaseAdmin = getFirebaseAdmin();
    const { role, query = '', status = '' } = parsed.data;
    const users = await listManagedUsers({ firebaseAdmin, role, query, status });
    // Personal data leaves the app here, so an export that cannot be recorded is refused.
    await writeActivity(firebaseAdmin, {
      adminUserId: req.user.uid, actorName: actorName(req), actorRole: req.user.adminLevel, action: 'accounts_exported', targetId: role || 'all',
      targetName: `${users.length} ${role || 'user'} account${users.length === 1 ? '' : 's'}`,
      reason: [query && `Search: ${query}`, status && `Status: ${status}`].filter(Boolean).join(', '), result: 'success',
    });
    res.set('Cache-Control', 'private, no-store');
    res.attachment(`voltare-${role || 'all'}-accounts-${new Date().toISOString().slice(0, 10)}.csv`);
    return res.type('text/csv; charset=utf-8').send(usersCsv(users));
  } catch (err) {
    return next(err);
  }
});

router.get('/admin/users/:uid/account-type', ...adminOnly, requirePermission('users.manage'), async (req, res, next) => {
  try {
    const uid = uidSchema.safeParse(req.params.uid);
    const to = z.enum(['candidate', 'college']).safeParse(req.query.to);
    if (!uid.success || !to.success) return res.status(400).json({ error: 'INVALID_QUERY', message: 'Choose an account and its correct type.' });
    return res.json(await previewAccountType(getFirebaseAdmin(), uid.data, to.data));
  } catch (err) {
    return next(err);
  }
});

router.post('/admin/users/:uid/account-type', ...adminOnly, requirePermission('users.manage'), async (req, res, next) => {
  try {
    const uid = uidSchema.safeParse(req.params.uid);
    const parsed = accountTypeSchema.safeParse(req.body);
    if (!uid.success || !parsed.success || uid.data === req.user.uid) {
      return res.status(400).json({ error: 'INVALID_ACCOUNT_TYPE', message: 'Give the correct account type and a reason.' });
    }
    const result = await changeAccountType(getFirebaseAdmin(), { uid: uid.data, ...parsed.data, actor: req.user });
    if (result.role === 'college') {
      await notifyCollege({ uid: uid.data, status: 'pending', eventId: result.eventId })
        .catch((error) => logFailure(error, req, 'COLLEGE_NOTIFICATION'));
    }
    return res.json(result);
  } catch (err) {
    return next(err);
  }
});

/** Closes a request to change an account's type without changing it. */
router.delete('/admin/account-type-requests/:uid', ...adminOnly, async (req, res, next) => {
  try {
    const uid = uidSchema.safeParse(req.params.uid);
    if (!uid.success) return res.sendStatus(400);
    const firebaseAdmin = getFirebaseAdmin();
    const ref = firebaseAdmin.firestore().collection(REQUESTS).doc(uid.data);
    const request = (await ref.get()).data();
    if (!request) return res.sendStatus(404);
    await ref.delete();
    await writeActivity(firebaseAdmin, { adminUserId: req.user.uid, actorName: actorName(req), actorRole: req.user.adminLevel, action: 'account_type_request_closed',
      targetId: uid.data, targetName: request.institutionName || request.email, result: 'success' });
    return res.json({ closed: true });
  } catch (err) {
    return next(err);
  }
});

router.get('/admin/users', ...adminOnly, async (req, res, next) => {
  try {
    const parsed = userQuerySchema.safeParse(req.query);
    if (!parsed.success) {
      return res.status(400).json({
        error: 'INVALID_QUERY',
        message: 'Invalid user filters.',
      });
    }

    const users = await listManagedUsers({
      firebaseAdmin: getFirebaseAdmin(),
      role: parsed.data.role,
      query: parsed.data.query || '',
      status: parsed.data.status || '',
    });
    return res.json({ items: users });
  } catch (err) {
    return next(err);
  }
});

router.get('/admin/colleges', ...adminOnly, async (_req, res, next) => {
  try {
    const users = await listManagedUsers({
      firebaseAdmin: getFirebaseAdmin(),
      role: 'college',
    });
    return res.json({ items: users });
  } catch (err) {
    return next(err);
  }
});

router.patch(
  '/admin/colleges/:uid/approval',
  ...adminOnly,
  requirePermission('colleges.approve'),
  async (req, res, next) => {
    try {
      const parsed = approvalSchema.safeParse(req.body);
      if (!parsed.success || req.params.uid === req.user.uid) {
        return res.status(400).json({
          error: 'INVALID_APPROVAL',
          message: 'Approval request is invalid.',
        });
      }
      if (
        ['rejected', 'suspended', 'needs_info'].includes(parsed.data.status) &&
        !String(parsed.data.reason || '').trim()
      ) {
        return res.status(400).json({
          error: 'REASON_REQUIRED',
          message: 'Give a reason. The college sees it in the app.',
        });
      }

      const firebaseAdmin = getFirebaseAdmin();
      const db = firebaseAdmin.firestore();
      const profileRef = db.collection(PROFILE_COLLECTION).doc(req.params.uid);
      const profile = await profileRef.get();
      if (!profile.exists || profile.data().role !== 'college') {
        return res.status(404).json({
          error: 'COLLEGE_NOT_FOUND',
          message: 'College registration was not found.',
        });
      }

      const authUser = await firebaseAdmin.auth().getUser(req.params.uid);
      const profileData = await settleCollegeStatus(firebaseAdmin, {
        uid: req.params.uid, profile: profile.data(), emailVerified: authUser.emailVerified, requestId: req.requestId,
      });
      const previousStatus = collegeStatus(profileData, authUser.emailVerified);
      if (parsed.data.status === 'approved' && !authUser.emailVerified) {
        throw workflowError(409, 'EMAIL_NOT_VERIFIED', 'This college has not verified its email address yet, so it cannot be approved.');
      }
      const institutionId = profileData.institutionId || crypto.randomUUID();
      const { statusChanged, eventId } = await setCollegeApprovalWithAudit(
        firebaseAdmin,
        {
          adminUserId: req.user.uid,
          targetId: req.params.uid,
          profileRef,
          status: parsed.data.status,
          previousStatus,
          reason: parsed.data.reason || '',
          institutionId,
          actorName: actorName(req), actorRole: req.user.adminLevel,
          targetName: targetNameOf(profileData, authUser),
        }
      );
      // A suspended college stays signed in so the app can say why. Every
      // request checks the saved status, so it can do nothing else.

      if (statusChanged) {
        await recordSecurityEvent(firebaseAdmin, {
          actorUid: req.user.uid,
          eventType: `college_${parsed.data.status}`,
          targetResourceId: req.params.uid,
          previousStatus,
          newStatus: parsed.data.status,
          reason: parsed.data.reason || '',
          requestId: req.requestId || '',
          result: 'success',
        });
      }

      let notification = { skipped: true, reason: 'duplicate_status' };
      if (statusChanged) {
        notification = await notifyCollege({ uid: req.params.uid, status: parsed.data.status, eventId })
          .catch((error) => {
            logFailure(error, req, 'COLLEGE_NOTIFICATION'); // the decision is already saved
            return { skipped: true, reason: 'delivery_failed' };
          });
      }

      return res.json({
        college: mapManagedUser(
          await firebaseAdmin.auth().getUser(req.params.uid),
          (await profileRef.get()).data()
        ),
        notification,
      });
    } catch (err) {
      return next(err);
    }
  }
);

router.patch('/admin/users/:uid/status', ...adminOnly, async (req, res, next) => {
  try {
    const parsed = accountStatusSchema.safeParse(req.body);
    if (!parsed.success || req.params.uid === req.user.uid) {
      return res.status(400).json({
        error: 'INVALID_ACCOUNT_STATUS',
        message: 'Account status request is invalid.',
      });
    }

    const firebaseAdmin = getFirebaseAdmin();
    const authUser = await firebaseAdmin.auth().getUser(req.params.uid);
    const profileRef = firebaseAdmin
      .firestore()
      .collection(PROFILE_COLLECTION)
      .doc(req.params.uid);
    const profileSnapshot = await profileRef.get();
    const profile = profileSnapshot.exists ? profileSnapshot.data() : {};
    const role = roleForUser(authUser, profile);
    if (!['candidate', 'recruiter'].includes(role)) {
      return res.status(403).json({
        error: 'ACCOUNT_STATUS_FORBIDDEN',
        message: 'Only candidate and recruiter accounts can be changed here.',
      });
    }
    if (!can(req.user.adminAccess, `${role}s`, 'edit')) {
      return res.status(403).json({ error: 'ACCESS_LEVEL', message: 'You do not have access to this module.' });
    }

    await setAccountStatusWithAudit(firebaseAdmin, {
      adminUserId: req.user.uid,
      targetId: req.params.uid,
      role,
      email: authUser.email || '',
      status: parsed.data.status,
      actorName: actorName(req), actorRole: req.user.adminLevel,
      targetName: targetNameOf({ fullName: profile.fullName }, authUser),
    });
    return res.json({
      user: mapManagedUser(
        await firebaseAdmin.auth().getUser(req.params.uid),
        (await profileRef.get()).data()
      ),
    });
  } catch (err) {
    return next(err);
  }
});

router.delete('/admin/users/:uid', ...adminOnly, async (req, res, next) => {
  try {
    if (req.params.uid === req.user.uid) {
      return res.status(400).json({
        error: 'SELF_DELETE_FORBIDDEN',
        message: 'Administrators cannot delete their own account here.',
      });
    }

    const firebaseAdmin = getFirebaseAdmin();
    const authUser = await firebaseAdmin.auth().getUser(req.params.uid);
    const profileRef = firebaseAdmin
      .firestore()
      .collection(PROFILE_COLLECTION)
      .doc(req.params.uid);
    const profileSnapshot = await profileRef.get();
    const profile = profileSnapshot.exists ? profileSnapshot.data() : {};
    const role = roleForUser(authUser, profile);
    if (role === 'super_admin') {
      return res.status(403).json({
        error: 'ADMIN_DELETE_FORBIDDEN',
        message: 'Administrator accounts cannot be deleted from this screen.',
      });
    }

    if (!['candidate','recruiter'].includes(role)) return res.sendStatus(403);
    await setAccountStatusWithAudit(firebaseAdmin,{
      adminUserId:req.user.uid,targetId:req.params.uid,role,email:authUser.email||'',status:'inactive',
      actorName: actorName(req), actorRole: req.user.adminLevel,targetName:targetNameOf({fullName:profile.fullName},authUser)
    });
    return res.status(204).end();
  } catch (err) {
    return next(err);
  }
});

router.get('/admin/activity', ...adminOnly, requirePermission('audit.read'), async (req, res, next) => {
  try {
    const limit = Math.min(200, Math.max(1, Number.parseInt(req.query.limit, 10) || 30));
    return res.json({ items: await readActivity(getFirebaseAdmin(), limit) });
  } catch (err) {
    return next(err);
  }
});

router.get('/admin/audit-logs', ...adminOnly, requirePermission('audit.read'), async (_req, res, next) => {
  try {
    const snapshot = await getFirebaseAdmin()
      .firestore()
      .collection(AUDIT_COLLECTION)
      .orderBy('timestamp', 'desc')
      .limit(50)
      .get();
    const events = snapshot.docs.map((doc) => doc.data());
    const names = await accountNames(getFirebaseAdmin(), events.flatMap((event) => [event.actorUid, event.targetResourceId]));
    return res.json({
      items: events.map((event) => ({
        ...event,
        actorName: names.get(event.actorUid) || '',
        targetName: names.get(event.targetResourceId) || '',
        timestamp: isoDate(event.timestamp),
      })),
    });
  } catch (err) {
    return next(err);
  }
});

module.exports = { adminRouter: router, readActivity };
