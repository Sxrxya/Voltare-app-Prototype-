const crypto = require('node:crypto');
const express = require('express');
const { z } = require('zod');
const { requireFirebaseAuth, getFirebaseAdmin } = require('../middleware/auth');
const { ensureTeableAccount } = require('../services/teableClient');
const { mapTeableAccountToAuthUser } = require('../services/accountMapper');
const { PROFILE_COLLECTION } = require('../services/adminStore');
const { publicAccess } = require('../services/adminAccess');
const { INVALID_EMAIL_MESSAGE, validateCollegeEmail } = require('../services/collegeEmailPolicy');
const { detailsState } = require('../services/candidateDetails');
const { AWAITING_EMAIL, collegeStatus, settleCollegeStatus, logCollegeEvent } = require('../services/collegeStatus');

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
    registrationNumber: z.string().trim().max(80).optional(),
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

// An approved college keeps these up to date itself. The institution's name and
// affiliation are what the administrator verified, so only they can change them.
const collegeEditableSchema = profileSchema.pick({
  fullName: true, phone: true, representativeDesignation: true, institutionAddress: true,
  collegeWebsite: true, city: true, state: true,
}).extend({ fullName: z.string().trim().min(1).max(120).optional() }).strict();
const COLLEGE_LOCKED_FIELDS = ['institutionName', 'collegeName', 'universityAffiliation'];

function serializeProfile(uid, email, profile, role, emailVerified) {
  const isCollege = role === 'college';
  const approval = isCollege ? collegeStatus(profile, emailVerified) : null;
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
    collegeVerified: !isCollege || approval === 'approved',
    collegeApprovalStatus: approval,
    collegeRejectionReason: isCollege ? profile.collegeRejectionReason || null : null,
    // Why the administrator rejected, suspended or returned this registration.
    collegeStatusReason: ['rejected', 'suspended', 'needs_info'].includes(approval)
      ? profile.collegeApprovalReason || profile.collegeRejectionReason || null
      : null,
    representativeDesignation: isCollege ? profile.representativeDesignation || null : null,
    institutionAddress: isCollege ? profile.institutionAddress || null : null,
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

const adminAccessOf = (req) => (req.user.adminAccess ? { adminAccess: publicAccess(req.user.adminAccess) } : {});

function roleForRequest(req, profile) {
  // The app opens the admin portal for this role; `adminAccess` says what is in it.
  if (['superAdmin', 'administrator'].includes(req.user.role)) return 'super_admin';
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
      ? await settleCollegeStatus(firebaseAdmin, {
        uid: req.user.uid, profile: doc.data(), emailVerified: req.user.emailVerified, requestId: req.requestId,
      })
      : { fullName: req.user.fullName || 'Voltare User' };
    const role = roleForRequest(req, profile);
    return res.json({
      profileExists: doc.exists,
      user: { ...serializeProfile(req.user.uid, req.user.email, profile, role, req.user.emailVerified), ...adminAccessOf(req) },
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
      message: INVALID_EMAIL_MESSAGE,
    });
  }

  // Released apps ask here first. Any real address may register; the
  // administrator reviews the institution, not its email domain.
  const check = validateCollegeEmail(parsed.data.email);
  if (!check.allowed) {
    return res.status(400).json({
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
    let created = false;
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
              'College accounts register and sign in with email and password. Use Forgot Password to set one if you signed up with Google.',
          };
          return;
        }
        const emailCheck = validateCollegeEmail(req.user.email);
        if (!emailCheck.allowed) {
          validationError = { status: 400, error: emailCheck.code, message: emailCheck.message };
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
        registrationNumber: parsed.data.registrationNumber || '',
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
        // Saved straight away so a request is never lost between signing up and
        // opening the verification link.
        collegeApprovalStatus: role !== 'college' ? null : req.user.emailVerified ? 'pending' : AWAITING_EMAIL,
        ...(role === 'college' ? { collegeSubmittedAt: new Date().toISOString() } : {}),
        createdAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
        updatedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
      };
      transaction.create(reference, savedProfile);
      created = true;
    });

    if (validationError) {
      return res.status(validationError.status).json({
        error: validationError.error,
        message: validationError.message,
      });
    }

    const role = roleForRequest(req, savedProfile);
    if (role === 'college' && created) {
      await logCollegeEvent(firebaseAdmin, {
        uid: req.user.uid, profile: savedProfile, action: 'college_registration',
        newStatus: savedProfile.collegeApprovalStatus, requestId: req.requestId,
      });
    } else if (role === 'college') {
      savedProfile = await settleCollegeStatus(firebaseAdmin, {
        uid: req.user.uid, profile: savedProfile, emailVerified: req.user.emailVerified, requestId: req.requestId,
      });
    }
    if (role === 'candidate') {
      res.locals.failureStage='ACCOUNT_PROVISION';
      const account = await ensureTeableAccount(req.user, savedProfile);
      res.locals.failureStage='PROFILE_MAPPING';
      if(req.user.emailVerified && req.user.role==='candidate'){
        try {await require('../services/identity').assignIdentity(req.user);}
        catch(error){if(error.publicCode!=='DETAILS_REQUIRED')require('../services/requestErrors').logFailure(error,req,'IDENTITY');}
      }
      return res.json({ user: { ...mapTeableAccountToAuthUser(account, req.user), ...detailsState(savedProfile) } });
    }
    return res.status(200).json({
      user: { ...serializeProfile(req.user.uid, req.user.email, savedProfile, role, req.user.emailVerified), ...adminAccessOf(req) },
    });
  } catch (err) {
    return next(err);
  }
});

router.patch('/profile', requireFirebaseAuth, async (req, res, next) => {
  try {
    const isCollege = req.user.role === 'college';
    if (isCollege && req.user.collegeApprovalStatus !== 'approved') {
      return res.status(403).json({
        error: 'COLLEGE_APPROVAL_PENDING',
        message: 'You can edit your college profile once your registration is approved.',
      });
    }
    if (isCollege && COLLEGE_LOCKED_FIELDS.some((key) => req.body?.[key] !== undefined)) {
      return res.status(403).json({
        error: 'COLLEGE_FIELD_LOCKED',
        message: 'Contact the Voltare administrator to change the verified institution details.',
      });
    }
    const editableProfileSchema = isCollege ? collegeEditableSchema : profileSchema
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
    if (isCollege) {
      await logCollegeEvent(firebaseAdmin, {
        uid: req.user.uid, profile: updated, action: 'college_profile_updated', requestId: req.requestId,
      });
    }
    return res.json({
      user: { ...serializeProfile(req.user.uid, req.user.email, updated, role, req.user.emailVerified), ...adminAccessOf(req) },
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
    const changes = { ...parsed.data };
    // Admin screens and the app read either name, so they are kept the same.
    const name = changes.institutionName || changes.collegeName;
    if (name) changes.institutionName = changes.collegeName = name;
    const newStatus = req.user.emailVerified ? 'pending' : AWAITING_EMAIL;
    let failure = null;
    let previousStatus = '';
    await firebaseAdmin.firestore().runTransaction(async (tx) => {
      const current = (await tx.get(reference)).data();
      previousStatus = collegeStatus(current);
      failure = current?.role !== 'college'
        ? [404, 'COLLEGE_NOT_FOUND', 'College registration not found.']
        : !['rejected', 'needs_info'].includes(previousStatus)
          ? [409, 'INVALID_RESUBMIT_STATE', 'Only rejected or additional-info requests can be resubmitted.']
          : null;
      if (failure) return;
      tx.update(reference, {
        ...changes,
        collegeApprovalStatus: newStatus,
        collegeApprovalReason: '',
        collegeRejectionReason: '',
        collegeSubmittedAt: new Date().toISOString(),
        resubmittedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
        updatedAt: firebaseAdmin.firestore.FieldValue.serverTimestamp(),
      });
    });
    if (failure) return res.status(failure[0]).json({ error: failure[1], message: failure[2] });
    const updated = (await reference.get()).data();
    await logCollegeEvent(firebaseAdmin, {
      uid: req.user.uid, profile: updated, action: 'college_resubmitted', previousStatus, newStatus, requestId: req.requestId,
    });
    return res.json({
      user: serializeProfile(req.user.uid, req.user.email, updated, 'college', req.user.emailVerified),
    });
  } catch (err) {
    return next(err);
  }
});

module.exports = { profilesRouter: router, serializeProfile };
