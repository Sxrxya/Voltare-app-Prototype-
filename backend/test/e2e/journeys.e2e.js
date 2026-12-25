// End-to-end journeys through the real Express app, Firebase Auth/Firestore
// emulators (demo- project: never contacts production) and in-memory Teable/Wix.
// Run with: npm run test:e2e   (starts the emulators itself)
const test = require('node:test');
const assert = require('node:assert/strict');
const { FakeTeable, FakeWix, install, TEABLE } = require('./fakeServices');

const ORIGIN = 'https://voltare-app.web.app';
const PROJECT = 'demo-voltare-e2e';
Object.assign(process.env, {
  NODE_ENV: 'test', FIREBASE_PROJECT_ID: PROJECT, GCLOUD_PROJECT: PROJECT,
  FIRESTORE_EMULATOR_HOST: process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8085',
  FIREBASE_AUTH_EMULATOR_HOST: process.env.FIREBASE_AUTH_EMULATOR_HOST || '127.0.0.1:9099',
  TEABLE_BASE_URL: TEABLE, TEABLE_API_TOKEN: 'teable_e2e', TEABLE_READ_API_TOKEN: '', TEABLE_WRITE_API_TOKEN: '',
  TEABLE_BASE_ID: 'bse38Z4EtJctTvvPQcl', TEABLE_TABLE_APP_ACCOUNTS: 'tbljkkKvmd3BdKTuXA0',
  TEABLE_TABLE_APPLICATIONS: 'tblOQzfqKH2JZ30Tbpy', TEABLE_TABLE_ROLES: 'tblbZoYPRJX9a974Ksn',
  TEABLE_ROLE_TITLE_FIELD_ID: 'fldnhByP5CIsVJ1Vfoj', TEABLE_ROLE_JOB_ID_FIELD_ID: 'fldJpB3GAcNfJxA2KIK',
  TEABLE_ROLE_STATUS_FIELD_ID: 'fldXhx1a5kyySX0vPwF', TEABLE_ROLES_VIEW_ID: 'viwQtj42QZMwjHWNWgc',
  TEABLE_ATTACHMENT_HOSTS: 'teable.fake', WIX_API_KEY: 'wix_e2e', WIX_SITE_ID: 'site_e2e', WIX_COLLECTION: 'Jobswebsite',
  ADMIN_EMAILS: 'admin@voltare-e2e.test', ADMIN_UIDS: '', ALLOWED_ORIGINS: ORIGIN,
  REQUIRE_MFA_FOR_PRIVILEGED: 'true', COLLEGE_ALLOWED_DOMAINS: 'ac.in', JOBS_CACHE_TTL_MS: '1',
});

const teable = new FakeTeable();
const wix = new FakeWix();
const guard = install({ teable, wix });
const T = { acc: 'tbljkkKvmd3BdKTuXA0', cand: 'tblbUWLPd10UbY025q0', apps: 'tblOQzfqKH2JZ30Tbpy', roles: 'tblbZoYPRJX9a974Ksn', vci: 'tblLTbFYqs8BVfQNwtJ' };
const C = { name: 'fld4fN9oqdDwI0zkRl1', email: 'fldYJcE9XsUcYV5nyJQ', roll: 'fldh0jMSwso4mdpimm8', degree: 'fldRvutafUEBAaPEzaP',
  college: 'fldb5RhYbiWnE06XtKd', phone: 'fldDbBOnKYVJRzVeIoC', uid: 'fldw9AAsR5vj14fJJDq', year: 'fldyIOYprlPWL0vcYJV',
  type: 'fldH3OH8JVWagOFTK8y', cycle: 'fld1Zd9Vh3iLX0r4HRM', spec: 'fldmvuj1L5P3zT4KWkX', dept: 'fldlonW3XmI88nxZJlK' };
const SCORE_NAMES = ['Professionalism', 'Communication', 'Reasoning', 'Aptitude', 'Leadership', 'Skills', 'Academic', 'Projects', 'Experience', 'Role Fit'];
const PDF = Buffer.from('%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF').toString('base64');

let base, server, admin, db;
const tokens = {};

async function emulatorUser(email, { verified = true, mfa = false } = {}) {
  const user = await admin.auth().createUser({ email, password: 'Passw0rd!e2e', emailVerified: verified });
  return refreshToken(user.uid, email, { mfa });
}
async function refreshToken(uid, email, { mfa = false } = {}) {
  if (mfa) { // Emulator accepts unsigned tokens; this one carries a second factor claim.
    const u = await admin.auth().getUser(uid); const now = Math.floor(Date.now() / 1000);
    const enc = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
    tokens[email] = enc({ alg: 'none', typ: 'JWT' }) + '.' + enc({ iss: 'https://securetoken.google.com/' + PROJECT, aud: PROJECT,
      auth_time: now, iat: now, exp: now + 3600, sub: uid, user_id: uid, email, email_verified: u.emailVerified,
      firebase: { sign_in_provider: 'password', sign_in_second_factor: 'totp', identities: { email: [email] } } }) + '.';
  } else {
    const r = await fetch(`http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=e2e`,
      { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ email, password: 'Passw0rd!e2e', returnSecureToken: true }) });
    tokens[email] = (await r.json()).idToken;
  }
  return uid;
}
async function api(email, method, path, body) {
  const r = await fetch(base + '/api' + path, { method, headers: { authorization: 'Bearer ' + tokens[email], origin: ORIGIN,
    ...(body !== undefined ? { 'content-type': 'application/json' } : {}) }, body: body === undefined ? undefined : JSON.stringify(body) });
  const text = await r.text();
  let json; try { json = JSON.parse(text); } catch { json = text; }
  return { status: r.status, body: json };
}
const fields = (tableId, id) => teable.view(tableId, teable.raw(tableId, id), 'id').fields;
const uuid = () => require('crypto').randomUUID();

// ---------- fixtures ----------
let roleOpen, roleClosed, roleUnmapped, wixOpen, wixClosed, wixOrphan, webCandidate, webReport;
test.before(async () => {
  const sockets = await Promise.all([process.env.FIRESTORE_EMULATOR_HOST, process.env.FIREBASE_AUTH_EMULATOR_HOST].map((h) =>
    fetch('http://' + h + '/').then(() => true, () => false)));
  assert.ok(sockets.every(Boolean), 'Firebase emulators are not running (use npm run test:e2e)');
  admin = require('firebase-admin');
  const { createApp } = require('../../src/server');
  server = createApp().listen(0); await new Promise((r) => server.once('listening', r));
  base = 'http://127.0.0.1:' + server.address().port;
  const { getFirebaseAdmin } = require('../../src/middleware/auth');
  db = getFirebaseAdmin().firestore();

  roleOpen = teable.seed(T.roles, { fldnhByP5CIsVJ1Vfoj: 'Data Analyst', fldqNjVnafDdl7xcPUp: 'Acme', fldJpB3GAcNfJxA2KIK: 'E2E_DA_0001', fldXhx1a5kyySX0vPwF: 'Open' });
  roleClosed = teable.seed(T.roles, { fldnhByP5CIsVJ1Vfoj: 'HR Intern', fldqNjVnafDdl7xcPUp: 'Acme', fldJpB3GAcNfJxA2KIK: 'E2E_HR_0001', fldXhx1a5kyySX0vPwF: 'Closed' });
  roleUnmapped = teable.seed(T.roles, { fldnhByP5CIsVJ1Vfoj: 'Sales Associate', fldqNjVnafDdl7xcPUp: 'Beta', fldXhx1a5kyySX0vPwF: 'Open' });
  wixOpen = wix.seed({ job_id: 'E2E_DA_0001', job_title: 'Data Analyst', location: 'Chennai', domain: 'Data', job_type: 'Full-time', full_jd_display: '<p>Analyse</p>' });
  wixClosed = wix.seed({ job_id: 'E2E_HR_0001', job_title: 'HR Intern', location: 'Chennai', domain: 'HR', job_type: 'Intern', full_jd_display: '<p>HR</p>' });
  wixOrphan = wix.seed({ job_id: 'E2E_MR_0003', job_title: 'Marketing', location: 'Remote', domain: 'Marketing', job_type: 'Intern', full_jd_display: '<p>M</p>' });
  // Website (Fillout) candidate whose master email is stored in mixed case.
  webCandidate = teable.seed(T.cand, { [C.name]: 'Web Candidate', [C.email]: 'Web.Candidate@Example.com', [C.roll]: '21CS1234',
    [C.degree]: 'B.Tech', [C.year]: '2026', [C.type]: 'SIST', [C.cycle]: 'B1', [C.college]: 'Sathyabama', [C.phone]: 9000000001 });
  teable.seed(T.apps, { fldl9TO1q70bMSV2o8k: [webCandidate], fldTHGnf7WgoimKznDD: [roleOpen], fldA1oorJmXejYa10gK: 'Screening', fldIGbv3FHzl7JDFeAY: 'fillout-1' });
  const sc = { Professionalism: 7, Communication: 6.5, Reasoning: 7.25, Aptitude: 6, Leadership: 5.5, Skills: 8, Academic: 7, Projects: 6, Experience: 5, 'Role Fit': 7.5 };
  webReport = teable.seed(T.vci, { fldUhMjn5z6Qv7M1sLW: '2026-SIST-B1-B.Tech-NA-1234', ...Object.fromEntries(SCORE_NAMES.map((n) => [teable.table(T.vci).byName.get(n).id, sc[n]])),
    fldYyXKBZpSMCccD29i: 30, flddOURWxyRwKCQpY5j: 65.75, flduxwliRpGPKcKF6qX: 69.45, fldmwvfmVngTuxucnz8: 'Generated' });
});
test.after(async () => { server?.close(); guard.restore(); await Promise.all(admin?.apps.map((a) => a.delete()) || []); });

// ---------- Candidate ----------
test('candidate: website identity is reused, profile syncs safely, history and duplicates are enforced', async () => {
  const email = 'web.candidate@example.com';
  const uid = await emulatorUser(email);
  const s = await api(email, 'POST', '/auth/session', { deviceLabel: 'e2e', platform: 'web' });
  assert.ok([200, 201].includes(s.status), JSON.stringify(s.body));
  const boot = await api(email, 'POST', '/profile/bootstrap', { accountType: 'candidate', fullName: 'Web Candidate', degree: 'B.Tech' });
  assert.equal(boot.status, 200, JSON.stringify(boot.body));
  const id = await api(email, 'GET', '/candidate-id');
  assert.deepEqual(id.body, { id: '2026-SIST-B1-B.Tech-NA-1234', review: false }, 'mixed-case master email must resolve to the existing ID');
  assert.equal(teable.find(T.cand, (f) => String(f[C.email]).toLowerCase() === email).length, 1, 'no duplicate master row');

  const patch = await api(email, 'PATCH', '/profile', { collegeName: 'Sathyabama Institute', department: 'CSE', phone: '+91 90000 00002', fullName: 'Web Candidate Renamed' });
  assert.equal(patch.status, 200, JSON.stringify(patch.body));
  assert.equal(patch.body.masterSync, 'review');
  const m = fields(T.cand, webCandidate);
  assert.equal(m[C.college], 'Sathyabama Institute'); assert.equal(m[C.dept], 'CSE'); assert.equal(m[C.phone], 9000000002);
  assert.equal(m[C.name], 'Web Candidate', 'name change is routed to review');
  assert.equal(m[C.uid], '2026-SIST-B1-B.Tech-NA-1234');
  const cleared = await api(email, 'PATCH', '/profile', { collegeName: null, department: '' });
  assert.equal(cleared.status, 200);
  assert.equal(fields(T.cand, webCandidate)[C.college], 'Sathyabama Institute', 'null never clears master values');
  assert.ok((await db.collection('identityReviews').doc(uid).get()).data()?.requested?.fullName);

  const jobs = await api(email, 'GET', '/jobs?refresh=true');
  assert.equal(jobs.status, 200, JSON.stringify(jobs.body));
  const byId = Object.fromEntries((jobs.body.jobs || jobs.body.items || []).map((j) => [j.wixRecordId, j]));
  assert.equal(byId[wixOpen]?.canApply, true); assert.notEqual(byId[wixOrphan]?.canApply, true);
  const history = await api(email, 'GET', '/applications');
  assert.equal(history.body.applications.length, 1, 'website application is visible in the app');
  const dup = await api(email, 'POST', '/applications', application(wixOpen, roleOpen, '21CS1234', 'B.tech'));
  assert.equal(dup.body.results?.[0]?.status, 'already_applied', JSON.stringify(dup.body));
  const wrongRoll = await api(email, 'POST', '/applications', application(wixOpen, roleOpen, '99XX0000', 'B.Tech'));
  assert.equal(wrongRoll.body.results?.[0]?.status, 'already_applied');
  const closed = await api(email, 'POST', '/applications', application(wixClosed, roleClosed, '21CS1234', 'B.Tech'));
  assert.equal(closed.status, 409); assert.equal(closed.body.error, 'ROLE_UNAVAILABLE');
});

function application(wixRecordId, roleId, roll, degree) {
  return { submissionId: uuid(), wixRecordId, name: 'Applicant', registrationNumber: roll, phone: '9000000003', collegeName: 'College',
    degree, roles: { first: roleId }, disclaimerAccepted: true, resume: { fileName: 'cv.pdf', contentBase64: PDF } };
}

let newCandidateUid, newCandidateId;
test('candidate: new signup gets one IND identity, applies once, requests and receives a VCI', async () => {
  const email = 'fresh.student@example.com';
  newCandidateUid = await emulatorUser(email);
  const boot = await api(email, 'POST', '/profile/bootstrap', { accountType: 'candidate', fullName: 'Fresh Student', degree: 'B.Tech', collegeName: 'Anna University' });
  assert.equal(boot.status, 200, JSON.stringify(boot.body));
  newCandidateId = (await api(email, 'GET', '/candidate-id')).body.id;
  assert.match(newCandidateId, /^\d{4}-IND-B[12]-B\.Tech-NA-\d{4}$/);
  const rows = teable.find(T.cand, (f) => f[C.email] === email);
  assert.equal(rows.length, 1);
  const row = fields(T.cand, rows[0].id);
  assert.equal(row[C.degree], 'B.Tech', 'degree stored as typed'); assert.equal(row[C.spec], undefined, 'specialization left blank');

  const roles = await api(email, 'GET', '/application-roles?wixRecordId=' + wixOpen);
  assert.equal(roles.body.primary.status, 'matched');
  const body = application(wixOpen, roleOpen, 'REG-0042', 'B.Tech');
  const first = await api(email, 'POST', '/applications', body);
  assert.equal(first.status, 201, JSON.stringify(first.body));
  const again = await api(email, 'POST', '/applications', body);
  assert.deepEqual(again.body.results.map((r) => r.status), ['submitted'], 'same submission is idempotent');
  const second = await api(email, 'POST', '/applications', { ...body, submissionId: uuid() });
  assert.equal(second.body.results[0].status, 'already_applied');
  assert.equal(teable.find(T.apps, (f) => f.fldl9TO1q70bMSV2o8k?.id === rows[0].id).length, 1, 'exactly one Teable application');
  const tracking = await api(email, 'GET', '/applications');
  assert.equal(tracking.body.applications.length, 1);
  assert.equal(tracking.body.applications[0].applicationStatus, 'Under Review');
  assert.equal(tracking.body.applications[0].stage, 'Screening');

  const pending = await api(email, 'GET', '/vci');
  assert.equal(pending.body.status, 'pending');
  const req = await api(email, 'POST', '/vci/review');
  assert.equal(req.status, 200, JSON.stringify(req.body));
  assert.equal((await api(email, 'POST', '/vci/review')).body.requested, true, 'repeat request is idempotent');
  assert.equal((await db.collection('vciRequests').doc(newCandidateUid).get()).data().type, 'Initial');
});

// ---------- Admin ----------
const ADMIN = 'admin@voltare-e2e.test';
test('admin: MFA, users, jobs, applications, identity reviews and VCI assessment release', async () => {
  const adminUid = await emulatorUser(ADMIN);
  assert.equal((await api(ADMIN, 'GET', '/admin/session')).status, 403, 'MFA required for the admin portal');
  await refreshToken(adminUid, ADMIN, { mfa: true });
  assert.equal((await api(ADMIN, 'GET', '/admin/session')).status, 200);
  const users = await api(ADMIN, 'GET', '/admin/users?role=candidate');
  assert.equal(users.status, 200, JSON.stringify(users.body));
  const candidates = users.body.users || users.body.items;
  assert.ok(candidates.some((u) => u.candidateUniqueId === newCandidateId));
  const overview = await api(ADMIN, 'GET', '/admin/overview');
  assert.equal(overview.body.counts.activeJobs, 1);

  // Suspend and reactivate a candidate (no deletion).
  const suspend = await api(ADMIN, 'PATCH', '/admin/users/' + newCandidateUid + '/status', { status: 'inactive' });
  assert.equal(suspend.status, 200, JSON.stringify(suspend.body));
  assert.equal((await api('fresh.student@example.com', 'GET', '/applications')).status, 403);
  assert.equal((await api(ADMIN, 'PATCH', '/admin/users/' + newCandidateUid + '/status', { status: 'active' })).status, 200);
  await refreshToken(newCandidateUid, 'fresh.student@example.com');
  assert.equal((await api(ADMIN, 'DELETE', '/admin/users/' + newCandidateUid)).status, 204);
  assert.ok((await admin.auth().getUser(newCandidateUid)).uid, 'remove only suspends; the account still exists');
  await api(ADMIN, 'PATCH', '/admin/users/' + newCandidateUid + '/status', { status: 'active' });
  await refreshToken(newCandidateUid, 'fresh.student@example.com');

  // Jobs: publish a listing for an open unpublished role, close it, delete the listing.
  teable.seed(T.roles, { fldnhByP5CIsVJ1Vfoj: 'Ops Lead', fldqNjVnafDdl7xcPUp: 'Acme', fldJpB3GAcNfJxA2KIK: 'E2E_OP_0001', fldXhx1a5kyySX0vPwF: 'Open' });
  const created = await api(ADMIN, 'POST', '/admin/jobs', { jobId: 'E2E_OP_0001', jobTitle: 'Ops Lead', domain: 'Ops', location: 'Chennai', jobType: 'Full-time', summary: 'Run ops', sections: [] });
  assert.ok([200, 201].includes(created.status), JSON.stringify(created.body));
  const wixId = created.body.job?.wixRecordId || created.body.wixRecordId;
  assert.ok(wix.items.has(wixId));
  const close = await api(ADMIN, 'PATCH', '/admin/jobs/' + wixId, { isOpen: false });
  assert.equal(close.status, 200, JSON.stringify(close.body));
  assert.equal(teable.find(T.roles, (f) => f.fldJpB3GAcNfJxA2KIK === 'E2E_OP_0001')[0] && fields(T.roles, teable.find(T.roles, (f) => f.fldJpB3GAcNfJxA2KIK === 'E2E_OP_0001')[0].id).fldXhx1a5kyySX0vPwF, 'Closed');
  assert.equal((await api(ADMIN, 'DELETE', '/admin/jobs/' + wixId)).status, 204);
  assert.ok(!wix.items.has(wixId)); assert.ok((await db.collection('wixJobDeletions').get()).size >= 1, 'deleted listing backed up');
  const dupId = await api(ADMIN, 'POST', '/admin/jobs', { jobId: 'E2E_DA_0001', jobTitle: 'Dup', domain: 'D', location: 'X', jobType: 'Y', summary: 's', sections: [] });
  assert.equal(dupId.status, 409, 'a Job ID already on Wix cannot be reused');

  // Applications, role mappings.
  const apps = await api(ADMIN, 'GET', '/admin/applications');
  assert.equal(apps.status, 200, JSON.stringify(apps.body));
  const freshApp = apps.body.items.find((a) => a.candidateEmail === 'fresh.student@example.com');
  assert.equal(freshApp.linked, true);
  assert.equal((await api(ADMIN, 'PATCH', '/admin/applications/' + freshApp.applicationId + '/stage', { stage: 'Round 1' })).status, 200);
  const maps = await api(ADMIN, 'GET', '/admin/role-mappings');
  assert.equal(maps.status, 200);
  assert.ok(maps.body.wix.some((w) => w.jobId === 'E2E_MR_0003' && w.status !== 'matched'));
  assert.ok(maps.body.roles.some((r) => r.id === roleUnmapped && r.jobId === ''));

  // Identity reviews show the pending name correction from the website candidate.
  const reviews = await api(ADMIN, 'GET', '/admin/identity-reviews');
  assert.ok(reviews.body.items.some((r) => r.reason === 'PROFILE_CORRECTION' && /fullName/.test(r.details)));

  // VCI: the queued first assessment opens the exact Teable fields and releases a report.
  const queue = await api(ADMIN, 'GET', '/admin/reviews');
  assert.deepEqual(queue.body.scoreFields, ['Professionalism', 'Communication', 'Reasoning', 'Aptitude', 'Leadership', 'Skills', 'Academic', 'Projects', 'Experience', 'Role Fit']);
  const item = queue.body.items.find((r) => r.uid === newCandidateUid);
  assert.equal(item.type, 'Initial'); assert.equal(item.candidateId, newCandidateId);
  const scores = { Professionalism: 8, Communication: 7.5, Reasoning: 6.25, Aptitude: 7, Leadership: 6, Skills: 8.5, Academic: 7, Projects: 6.5, Experience: 5, 'Role Fit': 7.75 };
  const done = await api(ADMIN, 'POST', '/admin/reviews/' + newCandidateUid + '/complete', { scores, assessment: 32, warnings: '',
    feedback: { remarks: 'Good', strengths: 'Analysis', improvements: 'Leadership' }, requestedAt: item.requestedAt });
  assert.equal(done.status, 200, JSON.stringify(done.body));
  const vciRows = teable.find(T.vci, (f) => f.fldUhMjn5z6Qv7M1sLW === newCandidateId);
  assert.equal(vciRows.length, 1);
  const v = teable.view(T.vci, teable.raw(T.vci, vciRows[0].id), 'name').fields;
  assert.equal(v['Report Status'], 'Generated'); assert.equal(v['Overall Score'], 69.5); assert.equal(v['Final Score'], 73.7);
  assert.equal(v['Interview Total'], undefined); assert.equal(v['Screening Total'], undefined);
  const retry = await api(ADMIN, 'POST', '/admin/reviews/' + newCandidateUid + '/complete', { scores, assessment: 32, warnings: '',
    feedback: { remarks: 'Good', strengths: 'Analysis', improvements: 'Leadership' }, requestedAt: item.requestedAt });
  assert.equal(retry.status, 409, 'completed request cannot publish twice');
  assert.equal(teable.find(T.vci, (f) => f.fldUhMjn5z6Qv7M1sLW === newCandidateId).length, 1);
});

test('candidate: released VCI report, feedback, reassessment lock and notifications', async () => {
  const email = 'fresh.student@example.com';
  const vci = await api(email, 'GET', '/vci');
  assert.equal(vci.body.status, 'available', JSON.stringify(vci.body));
  assert.equal(vci.body.candidateId, newCandidateId);
  assert.equal(vci.body.report.final, 73.7); assert.equal(vci.body.report.matrix, 69.5);
  assert.equal(vci.body.feedback.strengths, 'Analysis');
  assert.ok(vci.body.reviewAfter > new Date().toISOString(), 'three-month reassessment window');
  assert.equal((await api(email, 'POST', '/vci/review')).status, 409, 'no reassessment before three months');
  const inbox = await api(email, 'GET', '/notifications');
  assert.equal(inbox.status, 200);
  assert.ok(JSON.stringify(inbox.body).includes('VCI_AVAILABLE'));
});

test('admin: releasing an existing website report answers a first-assessment request', async () => {
  const email = 'web.candidate@example.com';
  const uid = (await admin.auth().getUserByEmail(email)).uid;
  assert.equal((await api(email, 'POST', '/vci/review')).status, 200);
  const item = (await api(ADMIN, 'GET', '/admin/reviews')).body.items.find((r) => r.uid === uid);
  const info = await api(ADMIN, 'GET', '/admin/candidates/' + uid + '/vci');
  assert.equal(info.body.report?.['Unique ID'], '2026-SIST-B1-B.Tech-NA-1234', JSON.stringify(info.body));
  const rel = await api(ADMIN, 'PATCH', '/admin/candidates/' + uid + '/vci', { released: true, requestedAt: item.requestedAt });
  assert.equal(rel.status, 200, JSON.stringify(rel.body));
  assert.equal((await db.collection('vciRequests').doc(uid).get()).data().status, 'Completed');
  assert.ok(!(await api(ADMIN, 'GET', '/admin/reviews')).body.items.some((r) => r.uid === uid));
  const vci = await api(email, 'GET', '/vci');
  assert.equal(vci.body.status, 'available'); assert.equal(vci.body.report.matrix, 65.75);
});

// ---------- College ----------
test('college: registration, approval, roster membership, officers, jobs and aggregate-only analytics', async () => {
  const officer = 'placement@college-e2e.ac.in';
  const officerUid = await emulatorUser(officer);
  const boot = await api(officer, 'POST', '/profile/bootstrap', { accountType: 'college', fullName: 'Officer', institutionName: 'E2E College', collegeName: 'E2E College' });
  assert.equal(boot.status, 200, JSON.stringify(boot.body));
  assert.equal((await api(officer, 'GET', '/college/dashboard')).status, 403, 'pending college sees no data');
  assert.equal((await api(officer, 'POST', '/college/roster', { emails: ['fresh.student@example.com'] })).status, 403);
  const approve = await api(ADMIN, 'PATCH', '/admin/colleges/' + officerUid + '/approval', { status: 'approved' });
  assert.equal(approve.status, 200, JSON.stringify(approve.body));
  await refreshToken(officerUid, officer);
  const empty = await api(officer, 'GET', '/college/dashboard');
  assert.equal(empty.status, 200, JSON.stringify(empty.body)); assert.equal(empty.body.students.length, 0);

  const sub = await api(officer, 'POST', '/college/roster', { emails: ['Fresh.Student@example.com', 'not.registered@example.com'] });
  assert.equal(sub.body.received, 2);
  const pending = await api(ADMIN, 'GET', '/admin/roster');
  const rows = pending.body.items.filter((r) => r.institutionId);
  const freshRow = rows.find((r) => r.email === 'fresh.student@example.com');
  const ghostRow = rows.find((r) => r.email === 'not.registered@example.com');
  assert.equal((await api(ADMIN, 'PUT', '/admin/roster/' + freshRow.id, { approve: true })).body.status, 'Approved');
  assert.equal((await api(ADMIN, 'PUT', '/admin/roster/' + ghostRow.id, { approve: true })).body.status, 'Invited');

  const dash = await api(officer, 'GET', '/college/dashboard');
  assert.equal(dash.status, 200, JSON.stringify(dash.body));
  assert.equal(dash.body.students.length, 1);
  const student = dash.body.students[0];
  assert.equal(student.id, newCandidateId); assert.equal(student.applications, 1); assert.ok(student.statuses.includes('Shortlisted'));
  assert.ok(!('scores' in student) && !('report' in student) && !('email' in student), 'no individual scores or contact data');
  const agg = Object.fromEntries(dash.body.averages.map((a) => [a.skill, a]));
  assert.equal(agg.Professionalism.count, 1); assert.equal(agg.Professionalism.mean, 8);
  assert.deepEqual(dash.body.invites, [{ email: 'not.registered@example.com', status: 'Invited' }]);

  // A second officer from the same college is approved onto the same institution.
  const second = 'tpo2@college-e2e.ac.in';
  const secondUid = await emulatorUser(second);
  await api(second, 'POST', '/profile/bootstrap', { accountType: 'college', fullName: 'Officer Two', institutionName: 'E2E College' });
  assert.equal((await api(ADMIN, 'PUT', '/admin/colleges/' + officerUid + '/officers', { officer: secondUid })).status, 200);
  await refreshToken(secondUid, second);
  assert.equal((await api(second, 'GET', '/college/dashboard')).body.students.length, 1);
  // Another college cannot see the student.
  const other = 'tpo@other-e2e.ac.in'; const otherUid = await emulatorUser(other);
  await api(other, 'POST', '/profile/bootstrap', { accountType: 'college', fullName: 'Other', institutionName: 'Other College' });
  await api(ADMIN, 'PATCH', '/admin/colleges/' + otherUid + '/approval', { status: 'approved' });
  await refreshToken(otherUid, other);
  assert.equal((await api(other, 'GET', '/college/dashboard')).body.students.length, 0);
  const jobs = await api(officer, 'GET', '/jobs');
  assert.equal(jobs.status, 200);
});

test('security: no request left the machine and no forbidden Teable writes happened', () => {
  assert.deepEqual(guard.external, []);
  const vciWrites = teable.writes.filter((w) => w.table === 'VCI_Report');
  assert.ok(vciWrites.every((w) => w.op === 'create'), 'existing VCI rows are never modified');
  const masterUpdates = teable.writes.filter((w) => w.table === 'Master Candidate Table' && w.op === 'update');
  for (const w of masterUpdates) {
    for (const k of w.keys) assert.ok(![C.roll, C.degree, C.email, C.year, C.type, C.cycle, C.spec].includes(k), 'identity field written: ' + k);
  }
});
