const crypto = require('node:crypto');
const express = require('express');
const { z } = require('zod');
const { config } = require('../config/env');
const { requireFirebaseAuth, getFirebaseAdmin } = require('../middleware/auth');
const { ensureTeableAccount } = require('../services/teableClient');
const { mapTeableAccountToAuthUser } = require('../services/accountMapper');
const { PROFILE_COLLECTION } = require('../services/adminStore');
const { recordSecurityEvent } = require('../services/auditService');
const {
  EMAIL_NOT_VERIFIED_MESSAGE,
  validateCollegeEmail,
} = require('../services/collegeEmailPolicy');

const router = express.Router();

const collegeEmailSchema = z
  .object({
    email: z.string().trim().min(3).max(254),
  })
  .strict();

const profileSchema = z
  .object({
    accountType: z.enum(['candidate', 'college']).default('candidate'),
    fullName: z.string().trim().max(120).optional(),
    phone: z.string().trim().max(32).optional(),
    collegeName: z.string().trim().max(180).optional(),
    degree: z.string().trim().max(120).optional(),
    department: z.string().trim().max(120).optional(),
    graduationYear: z.number().int().min(1950).max(2100).optional(),
    linkedinUrl: z.string().trim().max(400).optional(),
    institutionName: z.string().trim().max(180).optional(),
    representativeDesignation: z.string().trim().max(120).optional(),
    institutionAddress: z.string().trim().max(500).optional(),
    collegeWebsite: z.string().trim().max(300).optional(),
    city: z.string().trim().max(100).optional(),
    state: z.string().trim().max(100).optional(),
    universityAffiliation: z.string().trim().max(180).optional(),
  })
  .strict();

function serializeProfile(uid, email, profile, role) {
  const isCollege = role === 'college';
  const accountStatus = String(
    profile.accountStatus || profile.status || 'active'
  ).toLowerCase();
  return {
    id: uid,
    email,
    role: role === 'super_admin' ? 'super_admin' : role,
    accountStatus: accountStatus === 'inactive' ? 'suspended' : accountStatus,
    fullName: profile.fullName || 'Voltare User',
    phone: profile.phone || '',
    collegeId: isCollege ? profile.collegeId || uid : null,
    institutionId: isCollege ? profile.institutionId || profile.collegeId || uid : null,
    collegeName: profile.collegeName || profile.institutionName || null,
    collegeVerified: !isCollege || profile.collegeApprovalStatus === 'approved',
    collegeApprovalStatus: isCollege
      ? profile.collegeApprovalStatus || 'pending'
      : null,
    collegeRejectionReason: isCollege ? profile.collegeRejectionReason || null : null,
    degree: profile.degree || null,
    department: profile.department || null,
    graduationYear: profile.graduationYear || null,
    linkedinUrl: profile.linkedinUrl || null,
    collegeWebsite: profile.collegeWebsite || null,
    city: profile.city || null,
    state: profile.state || null,
    universityAffiliation: profile.universityAffiliation || null,
    resumeId: profile.resumeId || null,
    resumeName: profile.resumeName || null,
    skills: profile.skills || null,
    hasCompletedVci: profile.hasCompletedVci !== false,
    companyName: profile.companyName || null,
    isDemoAccount: false,
  };
}

function roleForRequest(req, profile) {
  if (req.user.role === 'superAdmin') return 'super_admin';
  if (req.user.role === 'recruiter') return 'recruiter';
  if (profile?.role === 'college' || profile?.role === 'recruiter') {
    return profile.role;
  }
  return 'candidate';
}

router.get(['/profile', '/auth/me'], requireFirebaseAuth, async (req, res, next) => {
  try {
    let firebaseAdmin;
    try {
      firebaseAdmin = getFirebaseAdmin();
    } catch (adminErr) {
      if (
        adminErr?.publicCode === 'FIREBASE_ADMIN_UNAVAILABLE' &&
        req.user.role !== 'superAdmin' &&
        req.user.role !== 'recruiter'
      ) {
        const account = await ensureTeableAccount(req.user);
        return res.json({
          profileExists: true,
          user: mapTeableAccountToAuthUser(account, req.user),
        });
      }
      throw adminErr;
    }
    const doc = require('../middleware/auth').requestProfile(req) || await firebaseAdmin
      .firestore()
      .collection(PROFILE_COLLECTION)
      .doc(req.user.uid)
      .get();
    const profile = doc.exists
      ? doc.data()
      : { fullName: req.user.fullName || 'Voltare User' };
    const role = roleForRequest(req, profile);
    return res.json({
      profileExists: doc.exists,
      user: serializeProfile(req.user.uid, req.user.email, profile, role),
    });
  } catch (err) {
    return next(err);
  }
});

router.post('/college/validate-email', (req, res) => {
  const parsed = collegeEmailSchema.safeParse(req.body);
  if (!parsed.success) {
    return res.status(400).json({
      allowed: false,
      error: 'INVALID_COLLEGE_EMAIL',
      message: 'Enter a valid official organisation email address.',
    });
  }

  const check = validateCollegeEmail(parsed.data.email, config.collegeAllowedDomains);
  if (!check.allowed) {
    return res.status(check.code === 'INVALID_COLLEGE_EMAIL' ? 400 : 403).json({
      allowed: false,
      error: check.code,
      message: check.message,
    });
  }

  return res.json({ allowed: true });
});

router.post('/profile/bootstrap', requireFirebaseAuth, async (req, res, next) => {
  try {
    const parsed = profileSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        error: 'INVALID_PROFILE',
        message: 'Profile fields are invalid.',
      });
    }

    let firebaseAdmin;
    try {
      firebaseAdmin = getFirebaseAdmin();
    } catch (adminErr) {
      if (
        adminErr?.publicCode === 'FIREBASE_ADMIN_UNAVAILABLE' &&
        parsed.data.accountType === 'candidate' &&
        req.user.role !== 'superAdmin' &&
        req.user.role !== 'recruiter'
      ) {
        const account = await ensureTeableAccount(req.user, parsed.data);
        return res.json({ user: mapTeableAccountToAuthUser(account, req.user) });
      }
      throw adminErr;
    }
    res.locals.failureStage='FIRESTORE_PROFILE';
    const db = firebaseAdmin.firestore();
    const reference = db.collection(PROFILE_COLLECTION).doc(req.user.uid);
    const requestedRole = parsed.data.accountType;
    let savedProfile;
    let validationError = null;

    await db.runTransaction(async (transaction) => {
      const existing = await transaction.get(reference);
      if (existing.exists) {
        savedProfile = existing.data();
        return;
      }

      const role = req.user.role === 'recruiter'
        ? 'recruiter'
        : requestedRole;

      if (role === 'college') {
        if (req.user.signInProvider === 'google.com') {
          validationError = {
            status: 403,
            error: 'COLLEGE_GOOGLE_DISABLED',
            message:
              'College accounts must register and sign in with official institutional email and password.',
          };
          return;
        }
        const emailCheck = validateCollegeEmail(
          req.user.email,
          config.collegeAllowedDomains
        );
        if (!emailCheck.allowed) {
          validationError = {
            status: emailCheck.code === 'INVALID_COLLEGE_EMAIL' ? 400 : 403,
            error: emailCheck.code,
            message: emailCheck.message,
          };
          return;
        }
        if (req.user.emailVerified !== true) {
          validationError = {
            status: 403,
            error: 'COLLEGE_EMAIL_NOT_VERIFIED',
            message: EMAIL_NOT_VERIFIED_MESSAGE,
          };
          return;
        }
      }

      savedProfile = {
        role,
        status: 'active',
        accountStatus: 'active',
        email: req.user.email,
        fullName: parsed.data.fullName || req.user.fullName || 'Voltare User',
        phone: parsed.data.phone || '',
        collegeName: parsed.data.collegeName || '',
        degree: parsed.data.degree || '',
        department: parsed.data.department || '',
        graduationYear: parsed.data.graduationYear || null,
        linkedinUrl: parsed.data.linkedinUrl || '',
        collegeId: role === 'college' ? req.user.uid : null,
        institutionId: role === 'college' ? crypto.randomUUID() : null,
        institutionName: parsed.data.institutionName || '',
        representativeDesignation: parsed.data.representativeDesignation || '',
        institutionAddress: parsed.data.institutionAddress || '',
        collegeWebsite: parsed.data.collegeWebsite || '',
        city: parsed.data.city || '',
        state: parsed.data.state || '',
        universityAffiliation: parsed.data.universityAffiliation || '',
        collegeApprovalStatus: role === 'college' ? 'pending' : null,
        createdAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
        updatedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
      };
      transaction.create(reference, savedProfile);
    });

    if (validationError) {
      return res.status(validationError.status).json({
        error: validationError.error,
        message: validationError.message,
      });
    }

    const role = roleForRequest(req, savedProfile);
    if (role === 'college') {
      await recordSecurityEvent(firebaseAdmin, {
        actorUid: req.user.uid,
        eventType: 'college_registration',
        targetResourceId: req.user.uid,
        newStatus: 'pending',
        requestId: req.requestId || '',
        result: 'success',
      });
    }
    if (role === 'candidate') {
      res.locals.failureStage='ACCOUNT_PROVISION';
      const account = await ensureTeableAccount(req.user, savedProfile);
      res.locals.failureStage='PROFILE_MAPPING';
      if(req.user.emailVerified && req.user.role==='candidate'){
        try {await require('../services/identity').assignIdentity(req.user);}
        catch(error){require('../services/requestErrors').logFailure(error,req,'IDENTITY');}
      }
      return res.json({ user: mapTeableAccountToAuthUser(account, req.user) });
    }
    return res.status(200).json({
      user: serializeProfile(req.user.uid, req.user.email, savedProfile, role),
    });
  } catch (err) {
    return next(err);
  }
});

router.patch('/profile', requireFirebaseAuth, async (req, res, next) => {
  try {
    const editableProfileSchema = profileSchema
      .omit({ accountType: true })
      .partial()
      .strict();
    const parsed = editableProfileSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        error: 'INVALID_PROFILE',
        message: 'Profile fields are invalid.',
      });
    }

    const firebaseAdmin = getFirebaseAdmin();
    const reference = firebaseAdmin
      .firestore()
      .collection(PROFILE_COLLECTION)
      .doc(req.user.uid);
    const snapshot = await reference.get();
    if (!snapshot.exists) {
      return res.status(404).json({
        error: 'PROFILE_NOT_FOUND',
        message: 'Create a profile before updating it.',
      });
    }

    const changes = parsed.data;
    delete changes.accountType;
    await reference.update({
      ...changes,
      updatedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
    });
    const updated = (await reference.get()).data();
    const role = roleForRequest(req, updated);
    return res.json({
      user: serializeProfile(req.user.uid, req.user.email, updated, role),
    });
  } catch (err) {
    return next(err);
  }
});

router.post('/profile/college-resubmit', requireFirebaseAuth, async (req, res, next) => {
  try {
    const editableCollegeSchema = profileSchema
      .omit({ accountType: true })
      .partial()
      .strict();
    const parsed = editableCollegeSchema.safeParse(req.body || {});
    if (!parsed.success) {
      return res.status(400).json({
        error: 'INVALID_PROFILE',
        message: 'Check the submitted institution details.',
      });
    }

    const firebaseAdmin = getFirebaseAdmin();
    const reference = firebaseAdmin
      .firestore()
      .collection(PROFILE_COLLECTION)
      .doc(req.user.uid);
    const snapshot = await reference.get();
    if (!snapshot.exists || snapshot.data()?.role !== 'college') {
      return res.status(404).json({
        error: 'COLLEGE_NOT_FOUND',
        message: 'College registration not found.',
      });
    }
    const current = snapshot.data();
    const currentStatus = String(current.collegeApprovalStatus || 'pending').toLowerCase();
    if (currentStatus !== 'rejected' && currentStatus !== 'needs_info') {
      return res.status(409).json({
        error: 'INVALID_RESUBMIT_STATE',
        message: 'Only rejected or additional-info requests can be resubmitted.',
      });
    }

    await reference.update({
      ...parsed.data,
      collegeApprovalStatus: 'pending',
      collegeRejectionReason: '',
      resubmittedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
      updatedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
    });
    await recordSecurityEvent(firebaseAdmin, {
      actorUid: req.user.uid,
      eventType: 'college_resubmitted',
      targetResourceId: req.user.uid,
      previousStatus: currentStatus,
      newStatus: 'pending',
      requestId: req.requestId || '',
      result: 'success',
    });

    const updated = (await reference.get()).data();
    return res.json({
      user: serializeProfile(req.user.uid, req.user.email, updated, 'college'),
    });
  } catch (err) {
    return next(err);
  }
});

module.exports = { profilesRouter: router, serializeProfile };
