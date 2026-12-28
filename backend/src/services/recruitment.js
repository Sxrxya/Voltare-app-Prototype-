const { config } = require('../config/env');
const { getFirebaseAdmin } = require('../middleware/auth');
const { queryRecords, fetchAllRecords, getRecord, createRecords } = require('./teable/teableService');
const { teableRequest } = require('./teable/teableHttp');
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
// Teable users responsible for an application: Assigned To Screen, both
// interviewers and the interviewer lead.
const assigneeFields = ['flde5IBtZLaeLfvj3db', 'fldQZWT9T54ue2Sc5o2', 'fldkJkOoBSLtfF5ErOG', 'fldMz1eu7F0UKRy7zxD'];

const exact = (fieldId, value) => ({ conjunction: 'and', filterSet: [{ fieldId, operator: 'is', value }] });
const fieldIds = { fieldKeyType: 'id' };
const normalizeEmail = (email) => String(email || '').trim().toLowerCase();
const linkIds = (value) => (Array.isArray(value) ? value : [value])
  .map((item) => (typeof item === 'string' ? item : item?.id)).filter(Boolean);
const refFor = (db, uid) => db.collection('voltareCandidateLinks').doc(documentKey(uid));

// Teable's `is` operator is case-sensitive and 80 master rows store mixed-case
// emails. `contains` is case-insensitive; the exact normalized comparison below
// discards superstring matches, so ownership still requires an exact email.
async function rowsByEmail(tableId, fieldId, email) {
  const { records } = await queryRecords(tableId, {
    ...fieldIds, take: 100, forceRefresh: true,
    filter: { conjunction: 'and', filterSet: [{ fieldId, operator: 'contains', value: email }] },
  });
  if (records.length >= 100) throw workflowError(409, 'CANDIDATE_MATCH_AMBIGUOUS', 'Candidate identity needs review.');
  return records.filter((row) => normalizeEmail(row.fields[fieldId]) === email);
}

function verifiedEmail(user) {
  if (!user.emailVerified || !normalizeEmail(user.email)) {
    throw workflowError(403, 'EMAIL_VERIFICATION_REQUIRED', 'Verify your Firebase email and sign in again to access applications.');
  }
  return normalizeEmail(user.email);
}

/** False only when Teable says the record is gone; any other failure is passed on. */
async function recordExists(id) {
  try {
    return !!(await getRecord(table.candidates, id, fieldIds));
  } catch (error) {
    if (error.status === 404) return false;
    throw error;
  }
}

const completeId = (id) => !!id && !id.endsWith('-') && !id.startsWith('-') && !id.includes('--');

function sameOwner(rows, candidate) {
  const email=normalizeEmail(candidate.fields[candidateField.email]);
  return !!email && rows.length>0 && rows.length<100 && rows.some(r=>r.id===candidate.id) &&
    rows.every(r=>normalizeEmail(r.fields[candidateField.email])===email);
}
function canonicalCandidate(rows,email,existingId) {
  if(!rows.length)return null;
  if(rows.length>=100 || rows.some(r=>normalizeEmail(r.fields[candidateField.email])!==email)){
    throw workflowError(409,'CANDIDATE_MATCH_AMBIGUOUS','Candidate identity needs review.');
  }
  const rank=r=>{
    const id=String(r.fields[candidateField.uniqueId]||'');
    return completeId(id) ? 1:0;
  };
  const primary=existingId?rows.find(r=>r.id===existingId):
    [...rows].sort((a,b)=>rank(b)-rank(a)||String(a.createdTime||'').localeCompare(String(b.createdTime||''))||a.id.localeCompare(b.id))[0];
  if(!primary)throw workflowError(409,'CANDIDATE_EMAIL_CHANGED','Your linked candidate email needs review.');
  return {...primary,aliases:rows.filter(r=>r.id!==primary.id)};
}
async function resolveCandidate(user, { createFields } = {}) {
  const email = verifiedEmail(user);
  const db = getFirebaseAdmin().firestore();
  const uidRef = refFor(db, user.uid);
  let binding = (await uidRef.get()).data();
  let removed = null;
  async function findExisting() {
    const records = await rowsByEmail(table.candidates, candidateField.email, email);
    if (!records.length) {
      // Both Applications fields are lookups. Only a verified link to the master
      // can establish ownership. Never adopt an ID from an unlinked row.
      const apps = await rowsByEmail(table.applications, 'fldw3QYV88RTG7Ddl3k', email);
      const links = new Set();
      for (const app of apps) {
        const ids = linkIds(app.fields[appField.candidate]);
        if (ids.length!==1) throw workflowError(409,'CANDIDATE_MATCH_AMBIGUOUS','Check the website candidate link.');
        links.add(ids[0]);
      }
      for (const id of links) records.push(await getRecord(table.candidates,id,fieldIds));
      if (!records.length) {
        const secondary = await rowsByEmail(table.candidates, 'fldbXnn9YAQ7pCO1G0f', email);
        if (secondary.length) throw workflowError(409,'CANDIDATE_MATCH_AMBIGUOUS','Confirm your primary email with recruitment.');
      }
    }
    if (binding && !records.some((row) => row.id === binding.candidateId) && !(await recordExists(binding.candidateId))) {
      // Recruitment removed the record this account was linked to. The verified
      // email decides again, instead of locking the person out for good.
      removed = binding.candidateId;
      binding = undefined;
    }
    if(binding&&!records.length)throw workflowError(409,'CANDIDATE_EMAIL_CHANGED','Contact recruitment to review your email.');
    return canonicalCandidate(records,email,binding?.candidateId);
  }
  let candidate = await findExisting();
  if (!candidate && createFields) {
    candidate = await guardedCreate(db, removed ? documentKey('candidate', email, removed) : documentKey('candidate', email), {
      findExisting, staleAfterMs: 2 * 60 * 1000,
      create: async () => (await createRecords(table.candidates, [
        { ...createFields, [candidateField.email]: email },
      ], { ...fieldIds, typecast: false, actor: user }))[0],
    });
  }
  if (!candidate) return null;
  const refs=[candidate,...(candidate.aliases||[])].map(row=>db.collection('voltareCandidateOwners').doc(row.id));
  await db.runTransaction(async (tx) => {
    const [uidLink,...owners]=await Promise.all([uidRef,...refs].map(ref=>tx.get(ref)));
    if(owners.some(o=>o.exists&&o.data().uid!==user.uid)||(uidLink.exists&&![candidate.id,removed].includes(uidLink.data().candidateId))){
      throw workflowError(409,'CANDIDATE_LINK_CONFLICT','Recruitment must review your candidate account link.');
    }
    owners.forEach((o,i)=>{if(!o.exists)tx.set(refs[i],{uid:user.uid});});
    if(!uidLink.exists||uidLink.data().candidateId!==candidate.id)tx.set(uidRef,{candidateId:candidate.id});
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

async function loadRoles({ openOnly = true, refresh = false } = {}) {
  return require('./cache').read('roles',[table.roles,openOnly?config.teableRolesViewId:null,
    roleField.title,roleField.jobId,roleField.status,openOnly],config.rolesCacheTtl,async()=>{
    const records = await fetchAllRecords(table.roles, {
      ...fieldIds, pageSize:100, forceRefresh:true,
      ...(openOnly ? {viewId:config.teableRolesViewId} : {}),
    });
    const roles=records.map(toRole);
    return openOnly ? roles.filter(role=>role.status==='Open'&&role.title) : roles;
  },{refresh,valid:value=>Array.isArray(value)&&value.every(role=>typeof role.id==='string')});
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

/**
 * Roles as candidates may see them: the job title only, never the client. When
 * a title repeats, the public Job ID tells the openings apart. `company` stays
 * as an empty string because released apps read it.
 */
function candidateRoles(roles) {
  const total = new Map();
  for (const { title } of roles) total.set(title.toLowerCase(), (total.get(title.toLowerCase()) || 0) + 1);
  const seen = new Map();
  return roles.map(({ id, title, jobId, status }) => {
    const key = title.toLowerCase();
    const position = (seen.get(key) || 0) + 1;
    seen.set(key, position);
    const label = total.get(key) === 1 ? title : `${title} (${jobId ? 'Job ID ' + jobId : 'Opening ' + position})`;
    return { id, title, label, company: '', jobId, status };
  });
}

async function roleSelection(wixRecordId, {refresh=false}={}) {
  const [roles, allRoles, jobs] = await Promise.all([
    loadRoles({refresh}), loadRoles({ openOnly: false,refresh }), queryAllJobs({ forceRefresh: refresh }),
  ]);
  const primary = mapPrimary(wixRecordId, jobs, allRoles);
  if (primary.status === 'matched' && !roles.some((r) => r.id === primary.roleId)) {
    return { roles, primary: { status: 'ineligible', jobId: primary.jobId } };
  }
  return { roles, primary };
}

async function validateLinks(row) {
  const roles = linkIds(row.fields[appField.role]);
  const candidates = linkIds(row.fields[appField.candidate]);
  if (roles.length!==1 || candidates.length!==1) {
    throw workflowError(409,'APPLICATION_LINKS_MISSING','Review the role and candidate links first.');
  }
  const role=toRole(await getRecord(table.roles,roles[0],fieldIds));
  if (!role.title || !role.jobId) throw workflowError(409,'ROLE_UNAVAILABLE','Map the job before updating this application.');
  return role;
}

async function getCandidateApplications(candidate) {
  const records=[candidate,...(candidate.aliases||[])];
  const ids=[...new Set(records.flatMap(c=>linkIds(c.fields[candidateField.applications])))];
  const rows = [];
  for (let index = 0; index < ids.length; index += 10) {
    const page = await Promise.all(ids.slice(index, index + 10).map((id) =>
      getRecord(table.applications, id, fieldIds)));
    rows.push(...page.filter((row) => records.some(c=>linkIds(row.fields[appField.candidate]).includes(c.id))));
  }
  return rows;
}

const assignedTo = (row, email) => assigneeFields.some((id) =>
  [row.fields[id]].flat().some((person) => normalizeEmail(person?.email) === email));

/** Teable filters people by user ID, so the verified email is resolved first. */
async function assignedApplications(email, { take, skip }) {
  const { users = [] } = await teableRequest('/base/' + encodeURIComponent(config.teableApplicationsBaseId || 'bsesUY9Q271AsPSQxd9') +
    '/collaborators/users?take=100&search=' + encodeURIComponent(email));
  const person = users.find((item) => normalizeEmail(item.email) === email);
  if (!person) return [];
  const { records } = await queryRecords(table.applications, { ...fieldIds, take, skip, forceRefresh: true,
    filter: { conjunction: 'or', filterSet: assigneeFields.map((fieldId) => ({ fieldId, operator: 'is', value: person.id })) },
    orderBy: [{ fieldId: appField.number, order: 'desc' }] });
  return records;
}

// "BackUp" is recruitment's own shortlist wording; candidates read it as pending.
const publicResult = (value) => (value === 'BackUp' ? 'Under Review' : value || '');

/** Called with [uid] for the candidate's own list and without it for admins. */
function applicationResponse(row, role, candidate, uid) {
  const fields = row.fields || {};
  const stage = fields[appField.stage] || '';
  const decision = fields[appField.round2] || fields[appField.round1] || fields[appField.decision];
  // Recruiters often set the decision without a stage, so either one counts.
  let applicationStatus = 'Submitted';
  if (decision === 'Rejected') applicationStatus = 'Rejected';
  else if (fields[appField.round2] === 'Selected') applicationStatus = 'Selected';
  else if (decision === 'Selected' || stage === 'Round 1' || stage === 'Round 2') applicationStatus = 'Shortlisted';
  else if (stage || decision) applicationStatus = 'Under Review';
  const shown = uid ? publicResult : (value) => value || '';

  return {
    applicationId: row.id, applicationNumber: fields[appField.number] ?? null,
    candidateId: uid, candidateName: candidate?.fields?.[candidateField.name] || '',
    candidateEmail: candidate?.fields?.[candidateField.email] || '',
    roleId: role?.id || '', wixJobRecordId: '', jobId: role?.jobId || '',
    jobTitleSnapshot: role?.title || fields[appField.role]?.title || 'Role unavailable',
    companyNameSnapshot: uid ? '' : role?.company || '', // clients are never named to candidates
    resumeName: fields[appField.resume]?.[0]?.name || '',
    stage, decision: shown(decision), applicationStatus,
    results: { screening: shown(fields[appField.decision]), round1: shown(fields[appField.round1]), round2: shown(fields[appField.round2]) },
    submissionSource: fields[appField.websiteSubmission] ? 'fillout_external' : '',
    submittedAt: row.createdTime || '', updatedAt: row.lastModifiedTime || row.createdTime || '',
  };
}

async function getCandidateReport(candidate, keyType = 'name', releasedId = null) {
  const uniqueId = candidate?.fields?.[candidateField.uniqueId];
  if (!completeId(uniqueId)) return null;
  const column = keyType === 'id' ? 'fldUhMjn5z6Qv7M1sLW' : 'Unique ID';
  const holders = async (id) => (await queryRecords(table.candidates,
    { ...fieldIds, filter: exact(candidateField.uniqueId, id), take: 100, forceRefresh: true })).records;
  const [owners, released] = await Promise.all([holders(uniqueId),
    releasedId ? getRecord(table.vci, releasedId, { fieldKeyType: keyType }) : null]);
  if (!sameOwner(owners, candidate)) return null;
  // Reports carry the ID as it was when they were written. An earlier ID of this
  // same record counts as long as nobody else holds it now.
  const mine = async (id) => id === uniqueId || ((candidate.previousIds || []).includes(id) &&
    (await holders(id)).every((row) => normalizeEmail(row.fields[candidateField.email]) === normalizeEmail(candidate.fields[candidateField.email])));
  if (released) return await mine(String(released.fields[column] || '').trim()) ? released : null;
  // Every assessment is kept as its own row under the Unique ID, so without a
  // pinned release the most recent one is the current report.
  for (const id of [uniqueId, ...[...(candidate.previousIds || [])].reverse()]) {
    const { records } = await queryRecords(table.vci, { fieldKeyType: keyType, filter: exact('fldUhMjn5z6Qv7M1sLW', id), take: 100, forceRefresh: true });
    const [report] = records.filter((row) => String(row.fields[column] || '').trim() === id)
      .sort((a, b) => String(b.createdTime || '').localeCompare(String(a.createdTime || '')));
    if (report && await mine(id)) return report;
  }
  return null;
}

module.exports = {
  table, roleField, candidateField, appField, fieldIds, exact, linkIds, verifiedEmail, rowsByEmail, normalizeEmail, sameOwner, recordExists, completeId, canonicalCandidate,
  resolveCandidate, validateLinks, toRole, loadRoles, mapPrimary, roleSelection, candidateRoles, getCandidateApplications,
  assignedTo, assignedApplications, applicationResponse, publicResult, getCandidateReport,
};
