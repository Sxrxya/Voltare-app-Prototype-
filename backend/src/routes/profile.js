const express = require('express');
const { z } = require('zod');
const { requireFirebaseAuth } = require('../middleware/auth');
const {
  APP_ACCOUNTS_FIELDS,
  findAccountByFirebaseUid,
  getAccountByRecordId,
  createAccount,
  updateAccount,
  uploadAttachmentToAccount,
} = require('../services/teableClient');
const {
  mapTeableAccountToAuthUser,
  mapProfilePatchToTeableFields,
} = require('../services/accountMapper');

const router = express.Router();

const profilePatchSchema = z.object({
  fullName: z.string().trim().min(1).max(120).optional(),
  phone: z.string().trim().max(40).optional(),
  collegeName: z.string().trim().max(180).nullable().optional(),
  department: z.string().trim().max(120).nullable().optional(),
  graduationYear: z.coerce.number().int().min(1980).max(2040).nullable().optional(),
  linkedinUrl: z.string().trim().max(300).nullable().optional(),
  skills: z.string().trim().max(2000).nullable().optional(),
});

const uploadFileSchema = z.object({
  fileName: z.string().trim().min(1).max(160),
  mimeType: z.string().trim().min(3).max(120),
  contentBase64: z.string().min(1),
});

const pendingAccountCreations = new Map();

async function ensureTeableAccount(reqUser) {
  const existing = await findAccountByFirebaseUid(reqUser.uid);
  if (existing) return existing;

  if (pendingAccountCreations.has(reqUser.uid)) {
    return pendingAccountCreations.get(reqUser.uid);
  }

  const creationPromise = (async () => {
    const recheck = await findAccountByFirebaseUid(reqUser.uid);
    if (recheck) return recheck;
    return createAccount({
      firebase_uid: reqUser.uid,
      email: reqUser.email,
      role: reqUser.role || 'candidate',
      full_name: reqUser.name || (reqUser.email ? reqUser.email.split('@')[0] : 'Candidate'),
      has_completed_vci: false,
    });
  })();

  pendingAccountCreations.set(reqUser.uid, creationPromise);
  try {
    return await creationPromise;
  } finally {
    pendingAccountCreations.delete(reqUser.uid);
  }
}

router.get('/profile', requireFirebaseAuth, async (req, res, next) => {
  try {
    const record = await ensureTeableAccount(req.user);
    return res.json({
      user: mapTeableAccountToAuthUser(record, req.user),
    });
  } catch (err) {
    return next(err);
  }
});

router.patch('/profile', requireFirebaseAuth, async (req, res, next) => {
  try {
    const parsed = profilePatchSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        error: 'VALIDATION_ERROR',
        message: parsed.error.issues[0]?.message || 'Invalid profile fields.',
      });
    }

    const record = await ensureTeableAccount(req.user);
    const teableFields = mapProfilePatchToTeableFields(parsed.data);
    const updated =
      Object.keys(teableFields).length > 0
        ? await updateAccount(record.id, teableFields)
        : record;

    return res.json({
      user: mapTeableAccountToAuthUser(updated, req.user),
    });
  } catch (err) {
    return next(err);
  }
});

router.post('/profile/avatar', requireFirebaseAuth, async (req, res, next) => {
  try {
    const parsed = uploadFileSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        error: 'VALIDATION_ERROR',
        message: 'Invalid image payload.',
      });
    }

    const { fileName, mimeType, contentBase64 } = parsed.data;
    if (!mimeType.startsWith('image/')) {
      return res.status(400).json({
        error: 'INVALID_MIME_TYPE',
        message: 'Profile picture must be an image file.',
      });
    }

    const buffer = Buffer.from(contentBase64, 'base64');
    if (buffer.length > 5 * 1024 * 1024) {
      return res.status(413).json({
        error: 'FILE_TOO_LARGE',
        message: 'Profile picture must be 5 MB or smaller.',
      });
    }

    const record = await ensureTeableAccount(req.user);
    await updateAccount(
      record.id,
      { [APP_ACCOUNTS_FIELDS.profilePic]: [] },
      { fieldKeyType: 'id' }
    );
    await uploadAttachmentToAccount(record.id, APP_ACCOUNTS_FIELDS.profilePic, {
      fileName,
      mimeType,
      buffer,
    });
    const refreshed = await getAccountByRecordId(record.id);

    return res.json({
      user: mapTeableAccountToAuthUser(refreshed, req.user),
    });
  } catch (err) {
    return next(err);
  }
});

router.post('/resumes/upload', requireFirebaseAuth, async (req, res, next) => {
  try {
    const parsed = uploadFileSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        error: 'VALIDATION_ERROR',
        message: 'Invalid resume payload.',
      });
    }

    const { fileName, mimeType, contentBase64 } = parsed.data;
    const buffer = Buffer.from(contentBase64, 'base64');
    if (buffer.length > 5 * 1024 * 1024) {
      return res.status(413).json({
        error: 'FILE_TOO_LARGE',
        message: 'Resume must be 5 MB or smaller.',
      });
    }

    const record = await ensureTeableAccount(req.user);
    await updateAccount(
      record.id,
      { [APP_ACCOUNTS_FIELDS.resume]: [] },
      { fieldKeyType: 'id' }
    );
    await uploadAttachmentToAccount(record.id, APP_ACCOUNTS_FIELDS.resume, {
      fileName,
      mimeType,
      buffer,
    });
    const refreshed = await getAccountByRecordId(record.id);
    const user = mapTeableAccountToAuthUser(refreshed, req.user);

    return res.json({
      resume: {
        resumeId: user.resumeId || `res_${Date.now()}`,
        ownerId: req.user.uid,
        fileName: user.resumeName || fileName,
        mimeType,
        sizeBytes: buffer.length,
        uploadedAt: new Date().toISOString(),
        contentBase64: '',
      },
      user,
    });
  } catch (err) {
    return next(err);
  }
});

router.delete('/resumes/:resumeId', requireFirebaseAuth, async (req, res, next) => {
  try {
    const record = await ensureTeableAccount(req.user);
    const updated = await updateAccount(
      record.id,
      { [APP_ACCOUNTS_FIELDS.resume]: [] },
      { fieldKeyType: 'id' }
    );
    return res.json({
      user: mapTeableAccountToAuthUser(updated, req.user),
    });
  } catch (err) {
    return next(err);
  }
});

module.exports = router;
