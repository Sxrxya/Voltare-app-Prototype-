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
} = require('../services/adminStore');
const { AUDIT_COLLECTION, recordSecurityEvent } = require('../services/auditService');
const { sendCollegeApprovalNotification } = require('../services/fcmService');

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
const userQuerySchema = z.object({
  role: z.enum(['candidate', 'recruiter']).optional(),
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
  return snapshot.docs.map((doc) => {
    const record = doc.data();
    return {
      id: doc.id,
      adminUserId: record.adminUserId || '',
      action: record.action || '',
      targetRecordId: record.targetRecordId || '',
      result: record.result || '',
      createdAt: isoDate(record.createdAt),
    };
  });
}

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
    return res.json({
      user: {
        id: req.user.uid,
        email: req.user.email,
        fullName: profile.fullName || authUser.displayName || req.user.email,
        role: 'super_admin',
      },
    });
  } catch (err) {
    return next(err);
  }
});

router.get('/admin/overview', ...adminOnly, async (_req, res, next) => {
  try {
    const firebaseAdmin = getFirebaseAdmin();
    const users = await listManagedUsers({ firebaseAdmin });
    const colleges = users.filter((user) => user.role === 'college');
    const recentRegistrations = users
      .filter((user) => user.createdAt)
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
        candidates: users.filter((user) => user.role === 'candidate').length,
        recruiters: users.filter((user) => user.role === 'recruiter').length,
        colleges: colleges.length,
        pendingColleges: colleges.filter(
          (user) => user.collegeApprovalStatus === 'pending'
        ).length,
        approvedColleges: colleges.filter(
          (user) => user.collegeApprovalStatus === 'approved'
        ).length,
        activeJobs: null,
      },
      recentRegistrations,
      recentActivity: await readActivity(firebaseAdmin),
      availability: {
        activeJobs: 'Wix CMS writes and status schema are deferred.',
      },
    });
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
        (parsed.data.status === 'rejected' || parsed.data.status === 'suspended') &&
        !String(parsed.data.reason || '').trim()
      ) {
        return res.status(400).json({
          error: 'REASON_REQUIRED',
          message: 'A reason is required when rejecting or suspending a college.',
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

      const profileData = profile.data();
      const previousStatus = profileData.collegeApprovalStatus || 'pending';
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
        }
      );

      if (statusChanged && parsed.data.status === 'suspended') {
        await firebaseAdmin.auth().revokeRefreshTokens(req.params.uid).catch(() => {});
      }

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

      let notification = {
        sentCount: 0,
        failureCount: 0,
        skipped: true,
        reason: statusChanged ? 'not_sent' : 'duplicate_status',
      };
      if (statusChanged && ['approved', 'rejected', 'suspended'].includes(parsed.data.status)) {
        try {
          notification = await sendCollegeApprovalNotification(firebaseAdmin, {
            uid: req.params.uid,
            status: parsed.data.status,
            eventId,
          });
        } catch (_notifyErr) {
          notification = {
            sentCount: 0,
            failureCount: 0,
            skipped: true,
            reason: 'delivery_failed',
          };
        }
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

    await setAccountStatusWithAudit(firebaseAdmin, {
      adminUserId: req.user.uid,
      targetId: req.params.uid,
      role,
      email: authUser.email || '',
      status: parsed.data.status,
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

    const activityRef = await firebaseAdmin
      .firestore()
      .collection(ACTIVITY_COLLECTION)
      .add({
        adminUserId: req.user.uid,
        action: 'account_deleted',
        targetRecordId: req.params.uid,
        result: 'pending',
        createdAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
      });

    try {
      await firebaseAdmin.auth().deleteUser(req.params.uid);
      if (profileSnapshot.exists) await profileRef.delete();
      await activityRef.update({ result: 'success' });
    } catch (err) {
      await activityRef.update({ result: 'failed' });
      throw err;
    }

    return res.status(204).end();
  } catch (err) {
    return next(err);
  }
});

router.get('/admin/activity', ...adminOnly, requirePermission('audit.read'), async (_req, res, next) => {
  try {
    return res.json({ items: await readActivity(getFirebaseAdmin()) });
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
    return res.json({
      items: snapshot.docs.map((doc) => {
        const data = doc.data();
        return {
          ...data,
          timestamp: isoDate(data.timestamp),
        };
      }),
    });
  } catch (err) {
    return next(err);
  }
});

module.exports = { adminRouter: router, readActivity };
