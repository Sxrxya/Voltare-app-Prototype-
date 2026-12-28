const { randomUUID } = require('node:crypto');
const express = require('express');
const { z } = require('zod');
const { requireFirebaseAuth, getFirebaseAdmin } = require('../middleware/auth');
const { findAccountByFirebaseUid } = require('../services/teableClient');
const { createRecords, getRecord, updateRecord } = require('../services/teable/teableService');
const { resolveApplicant } = require('../services/identity');
const { planMasterSync } = require('../services/candidateSync');
const { rollMatches, completeRoll } = require('../services/applicantMatch');
const { documentKey, guardedCreate, workflowError, definiteRejection } = require('../services/operationGuard');
const { queryAllJobs } = require('../services/wixClient');
const { logFailure } = require('../services/requestErrors');
const { pdf, readAttachment, replaceAttachment } = require('../services/recruitmentFiles');
const {
  table, candidateField, appField, fieldIds, linkIds, resolveCandidate, toRole, loadRoles,
  roleSelection, candidateRoles, getCandidateApplications, applicationResponse, verifiedEmail,
} = require('../services/recruitment');

// A crashed instance must not lock a candidate out, and an unconfirmed Teable
// create may be repeated once an accepted one would certainly be readable.
const LOCK_LEASE_MS = 5 * 60 * 1000;
const UNCONFIRMED_AFTER_MS = 2 * 60 * 1000;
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
    z.object({ recordResumeId: z.string().min(1).max(100) }).strict(),
    z.object({
      fileName: z.string().trim().min(1).max(160),
      contentBase64: z.string().min(1).max(6990508).regex(/^[A-Za-z0-9+/]+={0,2}$/),
    }).strict(),
  ]),
}).strict();

// The signed-in owner's own record, so a website candidate does not have to
// retype (or re-upload) what recruitment already holds. Never blocks the form.
async function applicantDetails(user) {
  try {
    const candidate = await resolveCandidate(user);
    if (!candidate) return null;
    const f = candidate.fields;
    const resume = f[candidateField.resume]?.[0];
    return {
      name: f[candidateField.name] || '', registrationNumber: completeRoll(f[candidateField.roll]),
      phone: f[candidateField.phone] ? String(f[candidateField.phone]) : '',
      collegeName: f[candidateField.college] || '', degree: f[candidateField.degree] || '',
      resume: resume ? { id: resume.id, name: resume.name } : null,
    };
  } catch (error) {
    if (!error.publicCode) logFailure(error, {}, 'APPLICANT_PREFILL');
    return null;
  }
}

router.get('/application-roles', async (req, res, next) => {
  try {
    const wixId = z.string().trim().min(1).max(120).parse(req.query.wixRecordId);
    res.set('Cache-Control', 'no-store');
    const [selection, applicant] = await Promise.all([roleSelection(wixId), applicantDetails(req.user)]);
    return res.json({ ...selection, roles: candidateRoles(selection.roles), applicant });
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

// Checks the typed details against the owned record, then fills blank contact
// fields and saves the resume. Roll number and degree feed the permanent
// Unique ID, so a difference is queued for recruitment and never written.
async function prepareCandidate(db, user, candidate, data) {
  try {
    const master = candidate.fields;
    const independent = master.fldH3OH8JVWagOFTK8y === 'IND';
    const owned = [candidate, ...(candidate.aliases || [])];
    if (!independent && !owned.some((row) => rollMatches(row.fields[candidateField.roll], data.registrationNumber))) {
      await queueReview(db, user, candidate, 'REGISTRATION_CONFLICT', { registrationNumber: data.registrationNumber });
      const known = completeRoll(master[candidateField.roll]);
      throw workflowError(409, 'CANDIDATE_DETAILS_CONFLICT',
        'This registration number does not match the one Voltare has on file' + (known ? ' (ending ' + known.slice(-4) + ')' : '') +
        '. Correct it and submit again, or wait for recruitment to review the change.');
    }
    if (independent) {
      await db.collection('candidateRegistrations').doc(user.uid).set({
        registrationNumber: data.registrationNumber, degree: data.degree, submissionId: data.submissionId,
      }, { merge: true });
    }
    const { patch, corrections } = planMasterSync(master, {
      fullName: data.name, collegeName: data.collegeName, phone: data.phone, degree: data.degree,
    });
    // Applying completes a record; changing a recorded value belongs to Edit Profile.
    for (const key of Object.keys(patch)) if (master[key]) delete patch[key];
    if (Object.keys(corrections).length) await queueReview(db, user, candidate, 'PROFILE_CORRECTION', corrections);
    const onRecord = 'recordResumeId' in data.resume;
    if (onRecord && !master[candidateField.resume]?.some((item) => item.id === data.resume.recordResumeId)) {
      throw workflowError(409, 'SAVED_RESUME_CHANGED', 'Your resume on file has changed. Tap Refresh or upload a PDF.');
    }
    const file = onRecord ? null : await resumeFile(data.resume, user);
    if (Object.keys(patch).length) {
      await updateRecord(table.candidates, candidate.id, patch, { ...fieldIds, typecast: false, actor: user });
    }
    if (file) {
      await replaceAttachment(table.candidates, await getRecord(table.candidates, candidate.id, fieldIds), candidateField.resume, file, user);
    }
  } catch (error) {
    if (error.publicMessage) throw Object.assign(error, { stage: 'prepare' });
    logFailure(error, {}, 'APPLICATION_DETAILS');
    throw Object.assign(workflowError(502, 'DETAILS_NOT_SAVED', 'Your details or resume could not be saved, so nothing was submitted. Please submit again.'),
      { stage: 'prepare' });
  }
}

function queueReview(db, user, candidate, reason, requested) {
  return db.collection('identityReviews').doc(user.uid).set({
    email: user.email, reason, requested, candidateRecord: candidate.id, requestedAt: new Date().toISOString(),
  }, { merge: true });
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
  const lease = randomUUID();
  await db.runTransaction(async (tx) => {
    const held = (await tx.get(lock)).data();
    if (held && Date.now() - Date.parse(held.startedAt) < LOCK_LEASE_MS) {
      throw workflowError(409, 'WRITE_IN_PROGRESS', 'Your previous submission is still being processed. Wait a moment, then check My Applications.');
    }
    tx.set(lock, { startedAt: new Date().toISOString(), lease });
  });

  try {
    const current = (await receipt.get()).data();
    if (current && current.hash !== hash) {
      throw workflowError(409, 'SUBMISSION_CHANGED', 'Start a new submission after editing the application.');
    }
    if (current?.complete) return current.results;
    const selection = await roleSelection(data.wixRecordId,{refresh:true});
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
    const candidate = await resolveApplicant(req.user);
    const readCandidate = () => getRecord(table.candidates, candidate.id, fieldIds);
    const priorRows = await getCandidateApplications(candidate);
    let prepared = current?.resumePrepared === true;
    const prepare = async () => {
      if (prepared) return;
      await prepareCandidate(db, req.user, candidate, data);
      await receipt.set({ resumePrepared: true }, { merge: true });
      prepared = true;
    };

    for (const choice of pending) {
      const { roleId } = choice;
      const oldResult = results.findIndex((result) => result.roleId === roleId);
      const rowsForRole = priorRows.filter((row) => linkIds(row.fields[appField.role]).includes(roleId));
      const previousIds = rowsForRole.map((row) => row.id).sort();
      const attemptRef = receipt.collection('roles').doc(roleId);
      let attempt = (await attemptRef.get()).data();
      let result;
      try {
        if (attempt && !(Date.now() - Date.parse(attempt.startedAt) <= UNCONFIRMED_AFTER_MS) &&
            rowsForRole.every((row) => attempt.before.includes(row.id))) {
          await attemptRef.delete();
          attempt = undefined;
        }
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
            await prepare();
            const latestRole = toRole(await getRecord(table.roles, roleId, fieldIds));
            if (latestRole.status !== 'Open' || !latestRole.title) {
              result = { status: 'ineligible' };
            } else {
              const before = new Set(previousIds);
              const operation = documentKey('application', candidate.id, roleId, previousIds);
              const row = await guardedCreate(db, operation, {
                staleAfterMs: UNCONFIRMED_AFTER_MS,
                findExisting: async () => {
                  const rows = (await getCandidateApplications(await readCandidate())).filter((item) =>
                    linkIds(item.fields[appField.role]).includes(roleId) && !before.has(item.id));
                  if (rows.length > 1) throw workflowError(409, 'APPLICATION_MATCH_AMBIGUOUS', 'Recruitment must review multiple applications for the role.');
                  return rows[0];
                },
                create: async () => {
                  await attemptRef.create({ before: previousIds, rank: choice.rank, startedAt: new Date().toISOString() });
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
        // Nothing can be created for any role until these details are resolved,
        // so report them once as the request's error instead of once per role.
        if (error.stage === 'prepare' && !results.some((item) => item.status === 'submitted')) throw error;
        logFailure(error, req, 'APPLICATION_ROLE');
        const hasAttempt = (await attemptRef.get()).exists;
        result = hasAttempt
          ? { status: 'retry', message: 'Not confirmed yet. Wait two minutes, then submit again to check.' }
          : { status: 'retry', message: error.publicMessage || 'This role could not be saved. Please submit again.' };
      }
      if (oldResult < 0) results.push({ ...choice, ...result });
      else results[oldResult] = { ...choice, ...result };
      await receipt.set({ results }, { merge: true });
    }
    results.sort((a, b) => a.rank - b.rank);
    await receipt.set({ results, complete: results.every((result) => !['retry', 'pending_review'].includes(result.status)) }, { merge: true });
    return results;
  } finally {
    await db.runTransaction(async (tx) => {
      if ((await tx.get(lock)).data()?.lease === lease) tx.delete(lock);
    });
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
    // Receipts saved by earlier versions still hold the client's name.
    const shown = results.map((item) => (item.application
      ? { ...item, application: { ...item.application, companyNameSnapshot: '' } } : item));
    return res.status(results.every((item) => item.status === 'submitted') ? 201 : 200).json({ results: shown });
  } catch (error) {
    return next(error);
  }
});

module.exports = router;
