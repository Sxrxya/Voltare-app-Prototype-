const express = require('express');
const { z } = require('zod');
const { requireFirebaseAuth, getFirebaseAdmin } = require('../middleware/auth');
const { findAccountByFirebaseUid } = require('../services/teableClient');
const { createRecords, getRecord, updateRecord } = require('../services/teable/teableService');
const { documentKey, guardedCreate, workflowError, definiteRejection } = require('../services/operationGuard');
const { queryAllJobs } = require('../services/wixClient');
const { pdf, readAttachment, replaceAttachment } = require('../services/recruitmentFiles');
const {
  table, candidateField, appField, fieldIds, linkIds, resolveCandidate, toRole, loadRoles,
  roleSelection, getCandidateApplications, applicationResponse, verifiedEmail,
} = require('../services/recruitment');

const router = express.Router();
router.use(['/applications','/application-roles'],requireFirebaseAuth,(req,res,next)=>req.user.role==='candidate'?next():res.sendStatus(403));
const recordId = z.string().regex(/^rec[a-zA-Z0-9]{10,30}$/);
const bodySchema = z.object({
  submissionId: z.string().uuid(),
  wixRecordId: z.string().trim().min(1).max(120),
  name: z.string().trim().min(1).max(120),
  registrationNumber: z.string().trim().min(1).max(80),
  phone: z.string().trim().regex(/^\+?[0-9 ()-]+$/).refine((n) => /^\d{7,15}$/.test(n.replace(/\D/g, ''))),
  collegeName: z.string().trim().min(1).max(180),
  degree: z.string().trim().min(1).max(100),
  roles: z.object({ first: recordId, second: recordId.optional(), third: recordId.optional() }).strict(),
  disclaimerAccepted: z.literal(true),
  resume: z.union([
    z.object({ savedResumeId: z.string().min(1).max(100) }).strict(),
    z.object({
      fileName: z.string().trim().min(1).max(160),
      contentBase64: z.string().min(1).max(6990508).regex(/^[A-Za-z0-9+/]+={0,2}$/),
    }).strict(),
  ]),
}).strict();

router.get('/application-roles', async (req, res, next) => {
  try {
    const wixId = z.string().trim().min(1).max(120).parse(req.query.wixRecordId);
    res.set('Cache-Control', 'no-store');
    return res.json(await roleSelection(wixId));
  } catch (error) {
    if (error instanceof z.ZodError) return res.status(400).json({ error: 'WIX_RECORD_REQUIRED' });
    return next(error);
  }
});

router.get('/applications', async (req, res, next) => {
  try {
    const candidate = await resolveCandidate(req.user);
    if (!candidate) return res.json({ applications: [] });
    const [records, roles, jobs] = await Promise.all([
      getCandidateApplications(candidate), loadRoles({ openOnly: false }),
      queryAllJobs().catch(() => []),
    ]);
    const byId = new Map(roles.map((role) => [role.id, role]));
    const ownerDb = getFirebaseAdmin().firestore();
    const applications = await Promise.all(records.map(async (row) => {
      const roleId = linkIds(row.fields[appField.role])[0];
      const result = applicationResponse(row, byId.get(roleId), candidate, req.user.uid);
      const matches = jobs.filter((job) => result.jobId && job.job_id?.trim() === result.jobId);
      if (matches.length === 1) result.wixJobRecordId = matches[0]._id;
      const grant = (await ownerDb.collection('voltareReapplications').doc(documentKey(candidate.id, roleId)).get()).data();
      result.canReapply = grant?.afterApplicationId === row.id &&
        records.filter((item) => linkIds(item.fields[appField.role]).includes(roleId))
          .every((item) => (grant.existingIds || []).includes(item.id));
      return result;
    }));
    res.set('Cache-Control', 'private, no-store');
    return res.json({ applications: applications.sort((a, b) => b.submittedAt.localeCompare(a.submittedAt)) });
  } catch (error) {
    return next(error);
  }
});

async function resumeFile(input, user) {
  if ('fileName' in input) return pdf(input.fileName, Buffer.from(input.contentBase64, 'base64'));
  const account = await findAccountByFirebaseUid(user.uid);
  const attachment = account?.fields?.resume?.find((item) => item.id === input.savedResumeId);
  if (!attachment) throw workflowError(400, 'SAVED_RESUME_CHANGED', 'Choose your current saved resume or upload a PDF.');
  return pdf(attachment.name, await readAttachment(attachment));
}

async function submit(req, data, choices) {
  const db = getFirebaseAdmin().firestore();
  const receipt = db.collection('voltareApplicationSubmissions').doc(documentKey(req.user.uid, data.submissionId));
  const hash = documentKey(data);
  const previous = (await receipt.get()).data();
  if (previous && previous.hash !== hash) {
    throw workflowError(409, 'SUBMISSION_CHANGED', 'Start a new submission after editing the application.');
  }
  if (previous?.complete) return previous.results;

  const lock = db.collection('voltareApplicationLocks').doc(documentKey(req.user.uid));
  await db.runTransaction(async (tx) => {
    if ((await tx.get(lock)).exists) throw workflowError(409, 'WRITE_IN_PROGRESS', 'An application is already being submitted.');
    tx.create(lock, { startedAt: new Date().toISOString() });
  });

  try {
    const current = (await receipt.get()).data();
    if (current && current.hash !== hash) {
      throw workflowError(409, 'SUBMISSION_CHANGED', 'Start a new submission after editing the application.');
    }
    if (current?.complete) return current.results;
    const selection = await roleSelection(data.wixRecordId);
    if (selection.primary.status === 'wix_not_found') {
      throw workflowError(404, 'WIX_JOB_NOT_FOUND', 'Refresh Jobs and select an existing listing.');
    }
    if (selection.primary.status !== 'matched') {
      throw workflowError(409,'ROLE_UNAVAILABLE','This listing is currently unavailable for applications.');
    }
    if (selection.primary.status === 'matched' && selection.primary.roleId !== choices[0].roleId) {
      throw workflowError(409, 'PRIMARY_ROLE_CHANGED', 'Refresh roles to select the current role for this Wix job.');
    }

    const eligible = new Map(selection.roles.map((role) => [role.id, role]));
    const results = current?.results || [];
    const pending = choices.filter(({ roleId }) => !results.some((result) => result.roleId === roleId && !['retry', 'pending_review'].includes(result.status)));
    if (!current) await receipt.create({ hash, results, complete: false });

    const valid = pending.filter(({ roleId }) => eligible.has(roleId));
    if (valid.length === 0 && !current?.resumePrepared && !current?.results?.length) {
      for (const choice of pending) results.push({ ...choice, status: 'ineligible' });
      await receipt.set({ results, complete: true }, { merge: true });
      return results;
    }
    const fields = {
      [candidateField.name]: data.name, [candidateField.roll]: data.registrationNumber,
      [candidateField.college]: data.collegeName, [candidateField.degree]: data.degree,
      [candidateField.phone]: Number(data.phone.replace(/\D/g, '')),
    };
    const candidate=await require('../services/identity').assignIdentity(req.user);
    if(!candidate)throw workflowError(409,'ID_PENDING','Please contact recruitment to verify your candidate ID before applying.');
    let file;
    const readCandidate = () => getRecord(table.candidates, candidate.id, fieldIds);
    const priorRows = await getCandidateApplications(candidate);
    let savedResume = current?.resumePrepared === true;

    for (const choice of pending) {
      const { roleId } = choice;
      const oldResult = results.findIndex((result) => result.roleId === roleId);
      const rowsForRole = priorRows.filter((row) => linkIds(row.fields[appField.role]).includes(roleId));
      const previousIds = rowsForRole.map((row) => row.id).sort();
      const attemptRef = receipt.collection('roles').doc(roleId);
      const attempt = (await attemptRef.get()).data();
      let result;
      try {
        if (attempt) {
          const previousSet = new Set(attempt.before);
          const newer = rowsForRole.filter((row) => !previousSet.has(row.id));
          if (newer.length === 1) {
            result = { status: 'submitted', application: applicationResponse(newer[0], eligible.get(roleId), candidate, req.user.uid) };
          } else {
            result = { status: 'pending_review' };
          }
        } else if (!eligible.has(roleId)) {
          result = { status: 'ineligible' };
        } else {
          const grantRef = db.collection('voltareReapplications').doc(documentKey(candidate.id, roleId));
          const grant = (await grantRef.get()).data();
          const canReapply = rowsForRole.length > 0 && grant?.afterApplicationId &&
            previousIds.includes(grant.afterApplicationId) &&
            rowsForRole.every((row) => (grant.existingIds || []).includes(row.id));
          if (rowsForRole.length && !canReapply) {
            result = { status: 'already_applied' };
          } else {
            if (!savedResume) {
              const {degreeCode} = require('../services/identity');
              const existingDegree = degreeCode(candidate.fields[candidateField.degree]);
              const existingRoll = String(candidate.fields[candidateField.roll] || '').trim().toUpperCase();
              const independent = candidate.fields.fldH3OH8JVWagOFTK8y === 'IND';
              const mismatch = !independent && existingRoll && existingRoll !== data.registrationNumber.trim().toUpperCase();
              if (mismatch || (existingDegree && existingDegree !== 'NA' && existingDegree !== degreeCode(data.degree))) {
                throw workflowError(409,'CANDIDATE_DETAILS_CONFLICT', 'Request a correction in Profile for your ' + (mismatch ? 'registration number.' : 'degree.'));
              }
              if (independent) {
                await db.collection('candidateRegistrations').doc(req.user.uid).set({
                  registrationNumber:data.registrationNumber,degree:data.degree,submissionId:data.submissionId
                },{merge:true});
              }
              file ||= await resumeFile(data.resume, req.user);
              delete fields[candidateField.roll];
              delete fields[candidateField.degree];
              await updateRecord(table.candidates, candidate.id, fields, { ...fieldIds, typecast: false, actor: req.user });
              await replaceAttachment(table.candidates, await readCandidate(), candidateField.resume, file, req.user);
              await receipt.set({ resumePrepared: true }, { merge: true });
              savedResume = true;
            }
            const latestRole = toRole(await getRecord(table.roles, roleId, fieldIds));
            if (latestRole.status !== 'Open' || !latestRole.title) {
              result = { status: 'ineligible' };
            } else {
              const before = new Set(previousIds);
              const operation = documentKey('application', candidate.id, roleId, previousIds);
              const row = await guardedCreate(db, operation, {
                findExisting: async () => {
                  const rows = (await getCandidateApplications(await readCandidate())).filter((item) =>
                    linkIds(item.fields[appField.role]).includes(roleId) && !before.has(item.id));
                  if (rows.length > 1) throw workflowError(409, 'APPLICATION_MATCH_AMBIGUOUS', 'Recruitment must review multiple applications for the role.');
                  return rows[0];
                },
                create: async () => {
                  await attemptRef.create({ before: previousIds, rank: choice.rank });
                  try {
                    return (await createRecords(table.applications, [{
                      [appField.candidate]: { id: candidate.id }, [appField.role]: { id: roleId },
                      [appField.stage]: 'Screening',
                    }], { ...fieldIds, typecast: false, actor: req.user }))[0];
                  } catch (error) {
                    if (definiteRejection(error)) await attemptRef.delete();
                    throw error;
                  }
                },
              });
              result = { status: 'submitted', application: applicationResponse(row, latestRole, candidate, req.user.uid) };
            }
          }
        }
      } catch (error) {
        const hasAttempt = (await attemptRef.get()).exists;
        result = hasAttempt
          ? { status: 'retry', message: 'Teable has not confirmed this role. Retry to check its result.' }
          : { status: 'retry', message: error.publicMessage || 'This role could not be saved. Please retry.' };
      }
      if (oldResult < 0) results.push({ ...choice, ...result });
      else results[oldResult] = { ...choice, ...result };
      await receipt.set({ results }, { merge: true });
    }
    results.sort((a, b) => a.rank - b.rank);
    await receipt.set({ results, complete: results.every((result) => !['retry', 'pending_review'].includes(result.status)) }, { merge: true });
    return results;
  } finally {
    await lock.delete();
  }
}

router.post('/applications', async (req, res, next) => {
  try {
    verifiedEmail(req.user);
    const parsed = bodySchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'VALIDATION_ERROR', message: 'Check the required fields, phone number, roles, and resume.' });
    }
    const data = parsed.data;
    const choices = [data.roles.first, data.roles.second, data.roles.third]
      .map((roleId, index) => ({ roleId, rank: index + 1 })).filter(({ roleId }) => roleId);
    if (new Set(choices.map(({ roleId }) => roleId)).size !== choices.length) {
      return res.status(400).json({ error: 'DUPLICATE_ROLES', message: 'Choose a different role for each preference.' });
    }
    const results = await submit(req, data, choices);
    res.set('Cache-Control', 'private, no-store');
    return res.status(results.every((item) => item.status === 'submitted') ? 201 : 200).json({ results });
  } catch (error) {
    return next(error);
  }
});

module.exports = router;
