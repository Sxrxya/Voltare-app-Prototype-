const express = require('express');
const { z } = require('zod');
const { requireFirebaseAuth } = require('../middleware/auth');
const { queryRecords, fetchAllRecords, getRecord, createRecords, updateRecord, uploadAttachment } = require('../services/teable/teableService');

const router = express.Router();
const TABLE = { applications: 'tblOQzfqKH2JZ30Tbpy', candidates: 'tblbUWLPd10UbY025q0', roles: 'tblbZoYPRJX9a974Ksn' };
const F = { appEmail: 'fldw3QYV88RTG7Ddl3k', appCandidate: 'fldl9TO1q70bMSV2o8k', appRole: 'fldTHGnf7WgoimKznDD', candidateEmail: 'fldYJcE9XsUcYV5nyJQ', roleJobId: 'fldJpB3GAcNfJxA2KIK' };
const byField = (fieldId, value) => ({ conjunction: 'and', filterSet: [{ fieldId, operator: 'is', value }] });
const emailOf = (req) => req.user.email?.trim().toLowerCase();
const bodySchema = z.object({
  name: z.string().trim().min(1).max(120), registrationNumber: z.string().trim().min(1).max(80),
  phone: z.string().regex(/^\+?[0-9 ]{7,20}$/), collegeName: z.string().trim().min(1).max(180),
  degree: z.string().trim().min(1).max(100), preferredRoleJobIds: z.array(z.string().trim().min(1)).min(1).max(3),
  disclaimerAccepted: z.literal(true),
  resume: z.object({ fileName: z.string().min(1).max(160), mimeType: z.string().min(3).max(120), contentBase64: z.string().min(1) }),
});

router.get('/applications', requireFirebaseAuth, async (req, res, next) => {
  try {
    const email = emailOf(req);
    if (!email) return res.status(403).json({ error: 'EMAIL_REQUIRED' });
    const records = await fetchAllRecords(TABLE.applications, { filter: byField(F.appEmail, email), fieldKeyType: 'id', pageSize: 100, forceRefresh: true });
    const applications = await Promise.all(records.map(async (record) => {
      const fields = record.fields || {};
      const linkedRole = fields[F.appRole]?.[0];
      const roleId = typeof linkedRole === 'string' ? linkedRole : linkedRole?.id;
      const role = roleId ? await getRecord(TABLE.roles, roleId, { fieldKeyType: 'id' }) : null;
      const rf = role?.fields || {};
      return {
        applicationId: record.id, candidateId: req.user.uid, candidateName: fields.fldL93o9Us7adQ6stsX || '',
        candidateEmail: email, wixJobRecordId: '', jobId: rf[F.roleJobId] || '',
        jobTitleSnapshot: rf.fldnhByP5CIsVJ1Vfoj || '', companyNameSnapshot: rf.fldqNjVnafDdl7xcPUp || '',
        resumeName: '', applicationStatus: 'Submitted', submissionSource: 'native',
        submittedAt: record.createdTime || '', updatedAt: record.lastModifiedTime || record.createdTime || '',
      };
    }));
    return res.json({ applications });
  } catch (err) { return next(err); }
});

router.post('/applications', requireFirebaseAuth, async (req, res, next) => {
  try {
    const email = emailOf(req);
    if (!email) return res.status(403).json({ error: 'EMAIL_REQUIRED' });
    const parsed = bodySchema.safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ error: 'VALIDATION_ERROR', message: parsed.error.issues[0]?.message });
    const data = parsed.data;
    if (new Set(data.preferredRoleJobIds).size !== data.preferredRoleJobIds.length) return res.status(400).json({ error: 'DUPLICATE_ROLES' });
    const buffer = Buffer.from(data.resume.contentBase64, 'base64');
    if (!buffer.length || buffer.length > 5 * 1024 * 1024) return res.status(413).json({ error: 'INVALID_RESUME_SIZE' });
    const roles = [];
    for (const jobId of data.preferredRoleJobIds) {
      const found = await queryRecords(TABLE.roles, { filter: byField(F.roleJobId, jobId), fieldKeyType: 'id', take: 1 });
      if (!found.records[0]) return res.status(400).json({ error: 'ROLE_NOT_FOUND', jobId });
      roles.push(found.records[0]);
    }
    const candidates = await queryRecords(TABLE.candidates, { filter: byField(F.candidateEmail, email), fieldKeyType: 'id', take: 1, forceRefresh: true });
    const candidateFields = {
      fld4fN9oqdDwI0zkRl1: data.name, fldh0jMSwso4mdpimm8: data.registrationNumber,
      fldYJcE9XsUcYV5nyJQ: email, fldDbBOnKYVJRzVeIoC: Number(data.phone.replace(/\D/g, '')),
      fldb5RhYbiWnE06XtKd: data.collegeName, fldRvutafUEBAaPEzaP: data.degree,
    };
    const existing = candidates.records[0];
    const candidate = existing
      ? await updateRecord(TABLE.candidates, existing.id, candidateFields, { fieldKeyType: 'id', actor: req.user })
      : (await createRecords(TABLE.candidates, [candidateFields], { fieldKeyType: 'id', actor: req.user }))[0];
    await uploadAttachment(TABLE.candidates, candidate.id, 'fld7E5bV6im7nC1Iu8i', { fileName: data.resume.fileName, mimeType: data.resume.mimeType, buffer, actor: req.user });
    const rows = roles.map((role) => ({
      [F.appEmail]: email, fldL93o9Us7adQ6stsX: data.name,
      [F.appCandidate]: [{ id: candidate.id }], [F.appRole]: [{ id: role.id }],
    }));
    const applications = await createRecords(TABLE.applications, rows, { fieldKeyType: 'id', actor: req.user });
    return res.status(201).json({ applications });
  } catch (err) { return next(err); }
});

module.exports = router;
