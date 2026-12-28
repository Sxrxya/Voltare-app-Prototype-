// Synchronises permitted app-profile fields to the candidate's bound Master
// Candidate record. Identity fields (Unique ID inputs: year, type, cycle,
// degree, department, roll number; email) are never written here.
const { candidateField: f, table, fieldIds, normalizeEmail } = require('./recruitment');
const { getRecord, updateRecord } = require('./teable/teableService');
const { sameDegree } = require('./applicantMatch');

const DEPARTMENT = 'fldlonW3XmI88nxZJlK'; // Master Department_Name (text), verified via Applications lookup
const QUEUE = 'candidateSyncQueue';
const REVIEWS = 'identityReviews';

const text = (v) => (typeof v === 'string' ? v.trim().replace(/\s+/g, ' ') : '');

/** Pure: decides which master fields change and which values need admin review. */
function planMasterSync(master, input) {
  const patch = {};
  const corrections = {};
  const college = text(input.collegeName);
  if (college && college !== text(master[f.college])) patch[f.college] = college;
  // 2,792 of 2,802 stored numbers are 10-digit national numbers: normalise to
  // that form and skip anything else rather than store a differently shaped value.
  const digits = String(input.phone || '').replace(/[\s()+-]/g, '').replace(/^(91(?=\d{10}$)|0(?=\d{10}$))/, '');
  if (/^[6-9]\d{9}$/.test(digits) && Number(digits) !== master[f.phone]) patch[f.phone] = Number(digits);
  // The name identifies the person, so only a blank one is filled. Degree and
  // department are parts of the Unique ID, so recruitment changes them.
  const name = text(input.fullName);
  if (name && name.toLowerCase() !== text(master[f.name]).toLowerCase()) {
    if (!text(master[f.name])) patch[f.name] = name; else corrections.fullName = name;
  }
  const degree = text(input.degree);
  if (degree && !sameDegree(degree, master[f.degree])) corrections.degree = degree;
  const department = text(input.department);
  if (department && department.toLowerCase() !== text(master[DEPARTMENT]).toLowerCase()) corrections.department = department;
  return { patch, corrections };
}

async function syncMasterProfile({ db, user, profile, input }) {
  if (!user.emailVerified || !profile?.candidateRecord) return { status: 'skipped' };
  const queueRef = db.collection(QUEUE).doc(user.uid);
  const queued = (await queueRef.get()).data()?.input || {};
  const merged = { ...queued, ...Object.fromEntries(Object.entries(input).filter(([, v]) => v != null && v !== '')) };
  try {
    const master = await getRecord(table.candidates, profile.candidateRecord, fieldIds);
    // The bound record must still belong to this verified email.
    if (normalizeEmail(master.fields[f.email]) !== normalizeEmail(user.email)) {
      await db.collection(REVIEWS).doc(user.uid).set({
        email: user.email, reason: 'MASTER_EMAIL_MISMATCH', updatedAt: new Date().toISOString(),
      }, { merge: true });
      return { status: 'review' };
    }
    const { patch, corrections } = planMasterSync(master.fields, merged);
    if (Object.keys(patch).length) {
      await updateRecord(table.candidates, master.id, patch, { ...fieldIds, typecast: false, actor: user });
    }
    if (Object.keys(corrections).length) {
      await db.collection(REVIEWS).doc(user.uid).set({
        email: user.email, reason: 'PROFILE_CORRECTION', requested: corrections,
        candidateRecord: master.id, requestedAt: new Date().toISOString(),
      }, { merge: true });
    }
    if (Object.keys(queued).length) await queueRef.delete();
    return { status: Object.keys(corrections).length ? 'review' : 'synced', fields: Object.keys(patch).length };
  } catch (error) {
    // Firestore and the app account are already saved: queue the master update
    // so the next profile save retries it, and surface it to admins.
    await queueRef.set({ input: merged, error: error.publicCode || error.code || error.status || 'ERROR',
      updatedAt: new Date().toISOString() });
    return { status: 'pending' };
  }
}

module.exports = { planMasterSync, syncMasterProfile, DEPARTMENT };
