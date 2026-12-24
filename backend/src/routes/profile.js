const express = require('express');
const { z } = require('zod');
const { requireFirebaseAuth } = require('../middleware/auth');
const { config } = require('../config/env');
const { getRecord } = require('../services/teable/teableService');
const { pdf, readAttachment, replaceAttachment } = require('../services/recruitmentFiles');
const {
  APP_ACCOUNTS_FIELDS,
  ensureTeableAccount,
  getAccountByRecordId,
  updateAccount,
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
  degree: z.string().trim().max(120).nullable().optional(),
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

router.get('/profile', requireFirebaseAuth, async (req, res, next) => {
  try {
    if (req.user.role !== 'candidate') return next('router');
    const db=require('../middleware/auth').getFirebaseAdmin().firestore();
    const profile=await db.collection(config.profileCollection).doc(req.user.uid).get();
    if(!profile.exists)return res.json({profileExists:false});
    if(profile.data().role!=='candidate')return next('router');
    const record = await ensureTeableAccount(req.user);
    return res.json({
      profileExists:true,
      user: mapTeableAccountToAuthUser(record, req.user),
    });
  } catch (err) {
    return next(err);
  }
});

router.patch('/profile', requireFirebaseAuth, async (req, res, next) => {
  try {
    if (req.user.role !== 'candidate') return next('router');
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

    const db = require('../middleware/auth').getFirebaseAdmin().firestore();
    const ref = db.collection(config.profileCollection).doc(req.user.uid);
    const profile = (await ref.get()).data();
    if (profile?.role === 'candidate' && Object.keys(parsed.data).length) {
      await ref.update(parsed.data);
      if (req.user.emailVerified && profile.candidateRecord) {
        const {resolveCandidate,candidateField:f,table,fieldIds}=require('../services/recruitment');
        const candidate=await resolveCandidate(req.user);
        if (candidate?.id===profile.candidateRecord) {
          const patch={};
          if (parsed.data.fullName) patch[f.name]=parsed.data.fullName;
          if (parsed.data.collegeName!==undefined) patch[f.college]=parsed.data.collegeName;
          if (parsed.data.department!==undefined) patch.fldlonW3XmI88nxZJlK=parsed.data.department;
          if (/^\d{7,15}$/.test(parsed.data.phone||'')) patch[f.phone]=Number(parsed.data.phone);
          if (Object.keys(patch).length) await require('../services/teable/teableService').updateRecord(
            table.candidates,candidate.id,patch,{...fieldIds,typecast:false,actor:req.user});
        }
      }
    }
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
    const current = await getRecord(config.teableTableAppAccounts, record.id, { fieldKeyType: 'id' });
    await replaceAttachment(config.teableTableAppAccounts, current, APP_ACCOUNTS_FIELDS.profilePic, {
      fileName, mimeType, buffer,
    }, req.user);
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
    const current = await getRecord(config.teableTableAppAccounts, record.id, { fieldKeyType: 'id' });
    await replaceAttachment(config.teableTableAppAccounts, current, APP_ACCOUNTS_FIELDS.resume, pdf(fileName, buffer), req.user);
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

router.get('/resumes/:resumeId/download', requireFirebaseAuth, async (req, res, next) => {
  try {
    const record = await ensureTeableAccount(req.user);
    const attachment = record.fields.resume?.find((item) => item.id === req.params.resumeId);
    const buffer = await readAttachment(attachment);
    res.set('Cache-Control', 'private, no-store');
    return res.attachment(attachment.name || 'resume.pdf').type('application/octet-stream').send(buffer);
  } catch (error) {
    return next(error);
  }
});

router.delete('/resumes/:resumeId', requireFirebaseAuth, async (req, res, next) => {
  try {
    const record = await ensureTeableAccount(req.user);
    const attachments = record.fields.resume || [];
    if (!attachments.some((item) => item.id === req.params.resumeId)) {
      return res.status(404).json({ error: 'RESUME_NOT_FOUND' });
    }
    const updated = await updateAccount(
      record.id,
      { [APP_ACCOUNTS_FIELDS.resume]: attachments.filter((item) => item.id !== req.params.resumeId)
        .map(({ id, name, token }) => ({ id, name, token })) },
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
