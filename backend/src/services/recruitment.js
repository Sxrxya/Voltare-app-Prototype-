const { config } = require('../config/env');
const { getFirebaseAdmin } = require('../middleware/auth');
const { queryRecords, fetchAllRecords, getRecord, createRecords } = require('./teable/teableService');
const { queryAllJobs } = require('./wixClient');
const { documentKey, guardedCreate, workflowError } = require('./operationGuard');

const table = {
  roles: config.teableTableRoles,
  candidates: 'tblbUWLPd10UbY025q0',
  applications: config.teableTableApplications || 'tblOQzfqKH2JZ30Tbpy',
  vci: 'tblLTbFYqs8BVfQNwtJ',
};
const roleField = {
  title: config.teableRoleTitleFieldId, company: 'fldqNjVnafDdl7xcPUp',
  jobId: config.teableRoleJobIdFieldId, status: config.teableRoleStatusFieldId,
};
const candidateField = {
  name: 'fld4fN9oqdDwI0zkRl1', email: 'fldYJcE9XsUcYV5nyJQ', roll: 'fldh0jMSwso4mdpimm8',
  degree: 'fldRvutafUEBAaPEzaP', college: 'fldb5RhYbiWnE06XtKd', phone: 'fldDbBOnKYVJRzVeIoC',
  resume: 'fld7E5bV6im7nC1Iu8i', uniqueId: 'fldw9AAsR5vj14fJJDq',
  applications: 'fldqfXp36f90lZjpj3y',
};
const appField = {
  candidate: 'fldl9TO1q70bMSV2o8k', role: 'fldTHGnf7WgoimKznDD', stage: 'fldA1oorJmXejYa10gK',
  decision: 'fld6pZElN5DgoTIWAM6', round1: 'fldGyNBNbOqC7ZIts9c', round2: 'fldBj2gdroUrvYLrAza',
  resume: 'fldgso6B4Bau7OkCgV0', websiteSubmission: 'fldIGbv3FHzl7JDFeAY', number: 'fldmK1cj5kNZN0XuzaE',
};

const exact = (fieldId, value) => ({ conjunction: 'and', filterSet: [{ fieldId, operator: 'is', value }] });
const fieldIds = { fieldKeyType: 'id' };
const normalizeEmail = (email) => String(email || '').trim().toLowerCase();
const linkIds = (value) => (Array.isArray(value) ? value : [value])
  .map((item) => (typeof item === 'string' ? item : item?.id)).filter(Boolean);
const refFor = (db, uid) => db.collection('voltareCandidateLinks').doc(documentKey(uid));

function verifiedEmail(user) {
  if (!user.emailVerified || !normalizeEmail(user.email)) {
    throw workflowError(403, 'EMAIL_VERIFICATION_REQUIRED', 'Verify your Firebase email and sign in again to access applications.');
  }
  return normalizeEmail(user.email);
}

async function resolveCandidate(user, { createFields } = {}) {
  const email = verifiedEmail(user);
  const db = getFirebaseAdmin().firestore();
  const uidRef = refFor(db, user.uid);
  const binding = (await uidRef.get()).data();
  if (binding) {
    const candidate = await getRecord(table.candidates, binding.candidateId, fieldIds);
    if (normalizeEmail(candidate.fields[candidateField.email]) !== email) {
      throw workflowError(409, 'CANDIDATE_EMAIL_CHANGED', 'Contact recruitment to review the email on your linked candidate record.');
    }
    return candidate;
  }

  async function findExisting() {
    const { records } = await queryRecords(table.candidates, {
      ...fieldIds, filter: exact(candidateField.email, email), take: 2, forceRefresh: true,
    });
    if (records.length > 1) {
      throw workflowError(409, 'CANDIDATE_MATCH_AMBIGUOUS', 'Recruitment must review multiple records for your email.');
    }
    const candidate = records[0];
    return normalizeEmail(candidate?.fields?.[candidateField.email]) === email ? candidate : null;
  }

  let candidate = await findExisting();
  if (!candidate && createFields) {
    candidate = await guardedCreate(db, documentKey('candidate', email), {
      findExisting,
      create: async () => (await createRecords(table.candidates, [
        { ...createFields, [candidateField.email]: email },
      ], { ...fieldIds, typecast: false, actor: user }))[0],
    });
  }
  if (!candidate) return null;
  const ownerRef = db.collection('voltareCandidateOwners').doc(candidate.id);
  await db.runTransaction(async (tx) => {
    const [owner, uidLink] = await Promise.all([tx.get(ownerRef), tx.get(uidRef)]);
    if ((owner.exists && owner.data().uid !== user.uid) ||
        (uidLink.exists && uidLink.data().candidateId !== candidate.id)) {
      throw workflowError(409, 'CANDIDATE_LINK_CONFLICT', 'Recruitment must review your candidate account link.');
    }
    tx.set(ownerRef, { uid: user.uid });
    tx.set(uidRef, { candidateId: candidate.id });
  });
  return candidate;
}

function toRole(record) {
  const f = record.fields || {};
  return {
    id: record.id, title: String(f[roleField.title] || '').trim(),
    company: String(f[roleField.company] || '').trim(),
    jobId: String(f[roleField.jobId] || '').trim(), status: f[roleField.status] || '',
  };
}

async function loadRoles({ openOnly = true } = {}) {
  const records = await fetchAllRecords(table.roles, {
    ...fieldIds, pageSize: 100, forceRefresh: true,
    ...(openOnly ? { viewId: config.teableRolesViewId } : {}),
  });
  const roles = records.map(toRole);
  return openOnly ? roles.filter((role) => role.status === 'Open' && role.title) : roles;
}

function mapPrimary(wixRecordId, jobs, roles) {
  const wixJob = jobs.find((job) => job._id === wixRecordId);
  if (!wixJob) return { status: 'wix_not_found' };
  const jobId = String(wixJob.job_id || '').trim();
  if (!jobId) return { status: 'missing' };
  const matches = roles.filter((role) => role.jobId === jobId);
  if (matches.length > 1 || jobs.filter((job) => String(job.job_id || '').trim() === jobId).length !== 1) {
    return { status: 'ambiguous', jobId };
  }
  const role = matches[0];
  if (!role) return { status: 'missing', jobId };
  if (role.status !== 'Open' || !role.title) return { status: 'ineligible', jobId };
  return { status: 'matched', jobId, roleId: role.id };
}

async function roleSelection(wixRecordId) {
  const [roles, allRoles, jobs] = await Promise.all([
    loadRoles(), loadRoles({ openOnly: false }), queryAllJobs({ forceRefresh: true }),
  ]);
  const primary = mapPrimary(wixRecordId, jobs, allRoles);
  if (primary.status === 'matched' && !roles.some((r) => r.id === primary.roleId)) {
    return { roles, primary: { status: 'ineligible', jobId: primary.jobId } };
  }
  return { roles, primary };
}

async function getCandidateApplications(candidate) {
  const ids = linkIds(candidate.fields[candidateField.applications]);
  const rows = [];
  for (let index = 0; index < ids.length; index += 10) {
    const page = await Promise.all(ids.slice(index, index + 10).map((id) =>
      getRecord(table.applications, id, fieldIds)));
    rows.push(...page.filter((row) => linkIds(row.fields[appField.candidate]).includes(candidate.id)));
  }
  return rows;
}

function applicationResponse(row, role, candidate, uid) {
  const fields = row.fields || {};
  const stage = fields[appField.stage] || '';
  const decision = fields[appField.round2] || fields[appField.round1] || fields[appField.decision];
  let applicationStatus = 'Submitted';
  if (decision === 'Rejected') applicationStatus = 'Rejected';
  else if (fields[appField.round2] === 'Selected') applicationStatus = 'Selected';
  else if (stage === 'Round 1' || stage === 'Round 2') applicationStatus = 'Under Review';
  else if (stage === 'Screening') applicationStatus = 'Under Review';

  return {
    applicationId: row.id, applicationNumber: fields[appField.number] ?? null,
    candidateId: uid, candidateName: candidate?.fields?.[candidateField.name] || '',
    candidateEmail: candidate?.fields?.[candidateField.email] || '',
    roleId: role?.id || '', wixJobRecordId: '', jobId: role?.jobId || '',
    jobTitleSnapshot: role?.title || fields[appField.role]?.title || 'Role unavailable',
    companyNameSnapshot: role?.company || '', resumeName: fields[appField.resume]?.[0]?.name || '',
    stage, decision: decision || '', applicationStatus,
    submissionSource: fields[appField.websiteSubmission] ? 'fillout_external' : '',
    submittedAt: row.createdTime || '', updatedAt: row.lastModifiedTime || row.createdTime || '',
  };
}

async function getCandidateReport(candidate, keyType = 'name') {
  const uniqueId = candidate?.fields?.[candidateField.uniqueId];
  if (!uniqueId || uniqueId.endsWith('-') || uniqueId.startsWith('-') || uniqueId.includes('--')) return null;
  const [candidates, reports] = await Promise.all([
    queryRecords(table.candidates, { ...fieldIds, filter: exact(candidateField.uniqueId, uniqueId), take: 2, forceRefresh: true }),
    queryRecords(table.vci, { fieldKeyType: keyType, filter: exact('fldUhMjn5z6Qv7M1sLW', uniqueId), take: 2, forceRefresh: true }),
  ]);
  if (candidates.records.length !== 1 || candidates.records[0].id !== candidate.id || reports.records.length !== 1) return null;
  return reports.records[0];
}

module.exports = {
  table, roleField, candidateField, appField, fieldIds, exact, linkIds, verifiedEmail,
  resolveCandidate, toRole, loadRoles, mapPrimary, roleSelection, getCandidateApplications,
  applicationResponse, getCandidateReport,
};
