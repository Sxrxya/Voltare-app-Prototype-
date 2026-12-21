const express = require('express');
const { z } = require('zod');
const { config } = require('../config/env');
const { requireFirebaseAuth, getFirebaseAdmin } = require('../middleware/auth');
const { ensureTeableAccount } = require('../services/teableClient');
const { mapTeableAccountToAuthUser } = require('../services/accountMapper');
const { PROFILE_COLLECTION } = require('../services/adminStore');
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
    department: z.string().trim().max(120).optional(),
    graduationYear: z.number().int().min(1950).max(2100).optional(),
    linkedinUrl: z.string().trim().max(400).optional(),
    institutionName: z.string().trim().max(180).optional(),
    representativeDesignation: z.string().trim().max(120).optional(),
    institutionAddress: z.string().trim().max(500).optional(),
  })
  .strict();

function serializeProfile(uid, email, profile, role) {
  const isCollege = role === 'college';
  return {
    id: uid,
    email,
    role: role === 'super_admin' ? 'super_admin' : role,
    fullName: profile.fullName || 'Voltare User',
    phone: profile.phone || '',
    collegeId: isCollege ? profile.collegeId || uid : null,
    collegeName: profile.collegeName || profile.institutionName || null,
    collegeVerified: !isCollege || profile.collegeApprovalStatus === 'approved',
    collegeApprovalStatus: isCollege
      ? profile.collegeApprovalStatus || 'pending'
      : null,
    department: profile.department || null,
    graduationYear: profile.graduationYear || null,
    linkedinUrl: profile.linkedinUrl || null,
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
    const doc = await firebaseAdmin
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
        email: req.user.email,
        fullName: parsed.data.fullName || req.user.fullName || 'Voltare User',
        phone: parsed.data.phone || '',
        collegeName: parsed.data.collegeName || '',
        department: parsed.data.department || '',
        graduationYear: parsed.data.graduationYear || null,
        collegeId: role === 'college' ? req.user.uid : null,
        institutionName: parsed.data.institutionName || '',
        representativeDesignation: parsed.data.representativeDesignation || '',
        institutionAddress: parsed.data.institutionAddress || '',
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
    if (role === 'candidate') {
      const account = await ensureTeableAccount(req.user, savedProfile);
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

module.exports = { profilesRouter: router, serializeProfile };
