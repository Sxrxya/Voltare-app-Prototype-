const { z } = require('zod');
const { getFirebaseAdmin } = require('../middleware/auth');
const { config } = require('../config/env');
const { candidateField: f, resolveCandidate } = require('./recruitment');
const { completeRoll, rollMatches } = require('./applicantMatch');
const { workflowError } = require('./operationGuard');

const DEPARTMENT = 'fldlonW3XmI88nxZJlK';
const line = (label, min, max) => z.string({ required_error: `Enter your ${label}.` })
  .trim().min(min, `Enter your ${label}.`).max(max, `Your ${label} is too long.`);
const compact = (value) => String(value ?? '').replace(/[^A-Za-z0-9]/g, '');

// Everything the candidate ID and a recruiter need. The same rules apply to an
// email sign-up and to someone who came in with Google.
const detailsSchema = z.object({
  fullName: line('full name', 2, 120),
  phone: line('phone number', 1, 32).regex(/^\+?[0-9 ()-]+$/, 'Enter a valid phone number.')
    .refine((n) => /^\d{10,15}$/.test(n.replace(/\D/g, '')), 'Enter a valid phone number.'),
  collegeName: line('college name', 2, 180),
  degree: line('degree', 2, 60),
  department: line('department', 2, 80),
  graduationYear: z.number({ required_error: 'Choose your graduation year.' }).int().min(1990).max(2040),
  registrationNumber: line('registration number', 4, 80)
    .refine((n) => compact(n).length >= 4 && /\d/.test(n), 'Enter your full college registration number.'),
  linkedinUrl: z.string().trim().max(300).optional(),
}).strict();

const REQUIRED = ['fullName', 'phone', 'collegeName', 'degree', 'department', 'graduationYear', 'registrationNumber'];
const missingDetails = (profile) => REQUIRED.filter((key) => !String(profile?.[key] ?? '').trim());

/** What the app needs to know when it opens a candidate account. */
const detailsState = (profile) => ({
  detailsRequired: missingDetails(profile).length > 0,
  registrationNumber: profile?.registrationNumber || '',
});

const profileRef = (uid) => getFirebaseAdmin().firestore().collection(config.profileCollection).doc(uid);

/** Saved answers, completed from the person's own recruitment record. */
async function readDetails(user) {
  const profile = (await profileRef(user.uid).get()).data() || {};
  const details = Object.fromEntries([...REQUIRED, 'linkedinUrl'].map((key) => [key, profile[key] ?? '']));
  if (details.fullName === 'Voltare User') details.fullName = '';
  if (user.emailVerified) {
    const row = await resolveCandidate(user).catch((error) => { if (!error.publicCode) throw error; return null; });
    if (row) {
      const own = { fullName: row.fields[f.name], phone: row.fields[f.phone], collegeName: row.fields[f.college],
        degree: row.fields[f.degree], department: row.fields[DEPARTMENT], registrationNumber: completeRoll(row.fields[f.roll]) };
      for (const [key, value] of Object.entries(own)) if (!details[key] && value) details[key] = String(value);
    }
  }
  return { details, missing: missingDetails(profile) };
}

/** Saves the answers and issues the candidate ID from them. */
async function saveDetails(user, details) {
  const ref = profileRef(user.uid);
  const db = getFirebaseAdmin().firestore();
  await db.runTransaction(async (tx) => {
    const profile = (await tx.get(ref)).data();
    if (profile?.role !== 'candidate') throw workflowError(409, 'NOT_A_CANDIDATE', 'These details belong to a candidate account.');
    // Once an ID exists these answers are part of it, so recruitment changes them.
    if (profile.candidateUniqueId && !missingDetails(profile).length) {
      throw workflowError(409, 'DETAILS_SAVED', 'Your details are already saved. Use “Request a correction” on your profile to change them.');
    }
    tx.update(ref, { ...details, detailsCompletedAt: new Date().toISOString() });
  });
  if (!user.emailVerified) return null;
  const candidate = await require('./identity').assignIdentity(user);
  if (!rollMatches(candidate.fields[f.roll], details.registrationNumber)) {
    await db.collection('identityReviews').doc(user.uid).set({
      email: user.email, reason: 'REGISTRATION_CONFLICT', requested: { registrationNumber: details.registrationNumber },
      candidateRecord: candidate.id, requestedAt: new Date().toISOString(),
    }, { merge: true });
  }
  return candidate;
}

module.exports = { detailsSchema, missingDetails, detailsState, readDetails, saveDetails, compact };
