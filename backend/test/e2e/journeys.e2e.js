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
const substack = { down: false };
const guard = install({ teable, wix, feed: () => (substack.down ? new Response('', { status: 503 }) : new Response(
  '<rss><channel><item><title>Interview tips</title><link>https://voltare.substack.com/p/interview-tips</link><description>By: Asha</description>' +
  '<pubDate>Sat, 31 Oct 2026 03:30:57 GMT</pubDate><enclosure url="https://substackcdn.com/i.png" type="image/png"/></item></channel></rss>')) });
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
// Each person has their own address, so the per-IP rate limit stays realistic.
const clientIp = (email, turn = 0) => '10.0.' + turn + '.' + (Object.keys(tokens).indexOf(email) + 1);
const requests = {};
async function api(email, method, path, body) {
  // The server allows 120 requests a minute per address; the suite is one long
  // minute, so each account moves to a new address before reaching that.
  const count = requests[email] = (requests[email] || 0) + 1;
  const r = await fetch(base + '/api' + path, { method, headers: { authorization: 'Bearer ' + tokens[email], origin: ORIGIN, 'x-forwarded-for': clientIp(email, Math.floor(count / 100)),
    ...(body !== undefined ? { 'content-type': 'application/json' } : {}) }, body: body === undefined ? undefined : JSON.stringify(body) });
  assert.notEqual(r.status, 429, 'rate limited: ' + method + ' ' + path);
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
  assert.deepEqual(id.body, { id: '2026-SIST-B1-B.Tech-NA-1234', review: false, state: 'ready' }, 'mixed-case master email must resolve to the existing ID');
  assert.equal(teable.find(T.cand, (f) => String(f[C.email]).toLowerCase() === email).length, 1, 'no duplicate master row');

  const patch = await api(email, 'PATCH', '/profile', { collegeName: 'Sathyabama Institute', department: 'CSE', phone: '+91 90000 00002', fullName: 'Web Candidate Renamed' });
  assert.equal(patch.status, 200, JSON.stringify(patch.body));
  assert.equal(patch.body.masterSync, 'review');
  const m = fields(T.cand, webCandidate);
  assert.equal(m[C.college], 'Sathyabama Institute'); assert.equal(m[C.dept], undefined, 'department is part of the ID, so it goes to review'); assert.equal(m[C.phone], 9000000002);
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

const ANSWERS = { phone: '+91 90000 00004', collegeName: 'Anna University', degree: 'B.Tech', department: 'ECE', graduationYear: 2027, registrationNumber: 'REG-0042' };
let newCandidateUid, newCandidateId;
test('candidate: new signup gets one IND identity, applies once, requests and receives a VCI', async () => {
  const email = 'fresh.student@example.com';
  newCandidateUid = await emulatorUser(email);
  const boot = await api(email, 'POST', '/profile/bootstrap', { accountType: 'candidate', fullName: 'Fresh Student', ...ANSWERS });
  assert.equal(boot.status, 200, JSON.stringify(boot.body));
  newCandidateId = (await api(email, 'GET', '/candidate-id')).body.id;
  assert.match(newCandidateId, /^\d{4}-IND-B[12]-B\.Tech-ECE-0042$/, 'the ID comes from the sign-up answers');
  assert.equal(boot.body.user.detailsRequired, false);
  const rows = teable.find(T.cand, (f) => f[C.email] === email);
  assert.equal(rows.length, 1);
  const row = fields(T.cand, rows[0].id);
  assert.equal(row[C.degree], 'B.Tech', 'degree stored as typed'); assert.equal(row[C.spec], undefined, 'specialization left blank');
  assert.equal(row[C.roll], 'REG-0042'); assert.equal(row[C.dept], 'ECE'); assert.equal(row[C.college], 'Anna University'); assert.equal(row[C.phone], 9000000004);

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

// ---------- Website candidates with real-world record shapes ----------
async function websiteCandidate(email, master, account = {}) {
  const id = teable.seed(T.cand, { [C.name]: 'Site Person', [C.email]: email, ...master });
  const uid = await emulatorUser(email);
  const boot = await api(email, 'POST', '/profile/bootstrap', { accountType: 'candidate', fullName: 'Site Person', ...account });
  assert.equal(boot.status, 200, JSON.stringify(boot.body));
  return { id, uid };
}
const appsOf = (candidateId) => teable.find(T.apps, (f) => f.fldl9TO1q70bMSV2o8k?.id === candidateId);
async function failOnce(match, { applied }) { // Teable commits (or not) but the response is lost.
  const real = teable.handle; let hits = 0;
  teable.handle = async function (method, url, body) {
    if (!hits && match(method, url, body)) { hits++; if (applied) await real.call(this, method, url, body); throw Object.assign(new Error('lost'), { httpStatus: 500 }); }
    return real.call(this, method, url, body);
  };
  return () => { teable.handle = real; assert.equal(hits, 1, 'fault was exercised'); };
}
let roleB, roleC;

test('application: a website candidate with an incomplete Unique ID applies to three roles with the resume on file', async () => {
  roleB = teable.seed(T.roles, { fldnhByP5CIsVJ1Vfoj: 'QA Engineer', fldqNjVnafDdl7xcPUp: 'Beta', fldJpB3GAcNfJxA2KIK: 'E2E_QA_0001', fldXhx1a5kyySX0vPwF: 'Open' });
  roleC = teable.seed(T.roles, { fldnhByP5CIsVJ1Vfoj: 'BI Analyst', fldqNjVnafDdl7xcPUp: 'Gamma', fldJpB3GAcNfJxA2KIK: 'E2E_BI_0001', fldXhx1a5kyySX0vPwF: 'Open' });
  const email = 'noyear@example.com';
  // Recruitment year is missing and Excel mangled the roll number, as on live rows.
  const resume = [{ id: 'attSITE', name: 'site.pdf', token: 'attSITE', mimetype: 'application/pdf', size: 10 }];
  const { id, uid } = await websiteCandidate(email, { [C.type]: 'SIST', [C.degree]: 'B-TECH', [C.roll]: '7.17622E+11', [C.college]: 'Sathyabama', fld7E5bV6im7nC1Iu8i: resume });
  const form = await api(email, 'GET', '/application-roles?wixRecordId=' + wixOpen);
  assert.equal(form.body.primary.roleId, roleOpen);
  assert.deepEqual(form.body.applicant.resume, { id: 'attSITE', name: 'site.pdf' });
  assert.equal(form.body.applicant.registrationNumber, '', 'a mangled number is not offered for prefill');
  const before = { ...teable.raw(T.cand, id).fields };
  const body = { ...application(wixOpen, roleOpen, '717622104521', 'B.tech'), collegeName: 'Sathyabama', name: 'Site Person',
    roles: { first: roleOpen, second: roleB, third: roleC }, resume: { recordResumeId: 'attSITE' } };
  const sent = await api(email, 'POST', '/applications', body);
  assert.equal(sent.status, 201, JSON.stringify(sent.body));
  assert.deepEqual(sent.body.results.map((r) => [r.rank, r.roleId, r.status]), [[1, roleOpen, 'submitted'], [2, roleB, 'submitted'], [3, roleC, 'submitted']]);
  assert.deepEqual(appsOf(id).map((r) => fields(T.apps, r.id).fldTHGnf7WgoimKznDD.id).sort(), [roleOpen, roleB, roleC].sort());
  const after = teable.raw(T.cand, id).fields;
  for (const key of [C.roll, C.degree, C.year, C.type, C.email, C.name, C.college, 'fld7E5bV6im7nC1Iu8i']) assert.deepEqual(after[key], before[key], key);
  assert.equal(teable.find(T.cand, (f) => f[C.email] === email).length, 1, 'no duplicate candidate');
  assert.equal((await api(email, 'GET', '/applications')).body.applications.length, 3, 'visible at once in My Applications');
  const again = await api(email, 'POST', '/applications', { ...body, submissionId: uuid() });
  assert.deepEqual(again.body.results.map((r) => r.status), ['already_applied', 'already_applied', 'already_applied']);
  assert.equal(appsOf(id).length, 3);
  assert.ok((await db.collection('identityReviews').doc(uid).get()).exists, 'the incomplete ID is still queued for review');
  assert.equal((await api(email, 'GET', '/vci')).body.status, 'id_review');
  const four = await api(email, 'POST', '/applications', { ...body, submissionId: uuid(), roles: { ...body.roles, fourth: roleB } });
  assert.equal(four.status, 400);
});

test('application: a genuine registration conflict is explained, queued and never written', async () => {
  const email = 'conflict@example.com';
  const { id, uid } = await websiteCandidate(email, { [C.year]: '2026', [C.type]: 'SIST', [C.degree]: 'B.E', [C.roll]: '21CS7777' });
  const sent = await api(email, 'POST', '/applications', application(wixOpen, roleOpen, '99XX0000', 'BE'));
  assert.equal(sent.status, 409); assert.equal(sent.body.error, 'CANDIDATE_DETAILS_CONFLICT'); assert.match(sent.body.message, /7777/);
  assert.equal(appsOf(id).length, 0); assert.equal(teable.raw(T.cand, id).fields[C.roll], '21CS7777');
  const review = (await db.collection('identityReviews').doc(uid).get()).data();
  assert.equal(review.reason, 'REGISTRATION_CONFLICT'); assert.equal(review.requested.registrationNumber, '99XX0000');
  const fixed = await api(email, 'POST', '/applications', application(wixOpen, roleOpen, '21cs7777', 'B.E'));
  assert.equal(fixed.status, 201, JSON.stringify(fixed.body));
});

test('application: two people sharing one Unique ID can both apply, but never see a VCI under it', async () => {
  const shared = { [C.year]: '2026', [C.type]: 'HIST', [C.cycle]: 'B1', [C.degree]: 'BE' };
  const one = await websiteCandidate('twin.one@example.com', { ...shared, [C.roll]: '21AA5555' });
  const two = await websiteCandidate('twin.two@example.com', { ...shared, [C.roll]: '21BB5555' });
  teable.seed(T.vci, { fldUhMjn5z6Qv7M1sLW: '2026-HIST-B1-BE-NA-5555', fldYyXKBZpSMCccD29i: 30, fldmwvfmVngTuxucnz8: 'Generated' });
  for (const [email, who, roll] of [['twin.one@example.com', one, '21AA5555'], ['twin.two@example.com', two, '21BB5555']]) {
    const sent = await api(email, 'POST', '/applications', application(wixOpen, roleOpen, roll, 'B.E'));
    assert.equal(sent.status, 201, JSON.stringify(sent.body)); assert.equal(appsOf(who.id).length, 1);
    const vci = await api(email, 'GET', '/vci');
    assert.equal(vci.body.status, 'id_review'); assert.equal(vci.body.report, undefined);
  }
});

test('application: lost responses, partial failures and crashed locks recover without duplicates', async () => {
  const email = 'recover@example.com';
  const { id, uid } = await websiteCandidate(email, { [C.year]: '2026', [C.type]: 'SIST', [C.degree]: 'B.Tech', [C.roll]: '21CS8888' });
  const { documentKey } = require('../../src/services/operationGuard');
  const lock = db.collection('voltareApplicationLocks').doc(documentKey(uid));
  const body = { ...application(wixOpen, roleOpen, '21CS8888', 'B.Tech'), roles: { first: roleOpen, second: roleB } };
  await lock.set({ startedAt: new Date().toISOString() });
  assert.equal((await api(email, 'POST', '/applications', body)).body.error, 'WRITE_IN_PROGRESS');
  await lock.set({ startedAt: new Date(Date.now() - 600000).toISOString() });
  const isCreate = (role) => (method, url, b) => method === 'POST' && url.includes(T.apps) && b.records[0].fields.fldTHGnf7WgoimKznDD.id === role;
  // Role 2 is committed by Teable, but the confirmation never arrives.
  let restore = await failOnce(isCreate(roleB), { applied: true });
  const partial = await api(email, 'POST', '/applications', body); restore();
  assert.deepEqual(partial.body.results.map((r) => r.status), ['submitted', 'retry']);
  const retry = await api(email, 'POST', '/applications', body);
  assert.deepEqual(retry.body.results.map((r) => r.status), ['submitted', 'submitted']); assert.equal(appsOf(id).length, 2);
  // Role 3 never reached Teable: held for the grace period, then created once.
  restore = await failOnce(isCreate(roleC), { applied: false });
  const third = { ...body, submissionId: uuid(), roles: { first: roleOpen, second: roleC } };
  assert.equal((await api(email, 'POST', '/applications', third)).body.results[1].status, 'retry'); restore();
  assert.equal((await api(email, 'POST', '/applications', third)).body.results[1].status, 'pending_review'); assert.equal(appsOf(id).length, 2);
  const old = new Date(Date.now() - 180000).toISOString();
  await db.collection('voltareApplicationSubmissions').doc(documentKey(uid, third.submissionId)).collection('roles').doc(roleC).update({ startedAt: old });
  await db.collection('voltarePendingCreates').doc(documentKey('application', id, roleC, [])).update({ startedAt: old });
  assert.equal((await api(email, 'POST', '/applications', third)).body.results[1].status, 'submitted'); assert.equal(appsOf(id).length, 3);
  assert.equal((await lock.get()).exists, false);
  // A failed resume upload submits nothing and says so; five parallel taps create one row.
  const other = 'parallel@example.com';
  const p = await websiteCandidate(other, { [C.year]: '2026', [C.type]: 'SIST', [C.degree]: 'B.Tech', [C.roll]: '21CS9999' });
  restore = await failOnce((method, url) => method === 'POST' && url.includes('uploadAttachment'), { applied: false });
  const single = application(wixOpen, roleOpen, '21CS9999', 'B.Tech');
  const upload = await api(other, 'POST', '/applications', single); restore();
  assert.equal(upload.status, 502); assert.equal(upload.body.error, 'DETAILS_NOT_SAVED'); assert.equal(appsOf(p.id).length, 0);
  await Promise.all(Array.from({ length: 5 }, () => api(other, 'POST', '/applications', { ...single, submissionId: uuid() })));
  assert.equal(appsOf(p.id).length, 1);
});

test('VCI: request details, draft, status, lost save, release, reassessment and history', async () => {
  const email = 'vci.person@example.com';
  const { uid } = await websiteCandidate(email, { [C.year]: '2026', [C.type]: 'SIST', [C.cycle]: 'B2', [C.degree]: 'B.Tech', [C.roll]: '21CS4444', [C.college]: 'Sathyabama', [C.dept]: 'IT' });
  const uniqueId = '2026-SIST-B2-B.Tech-IT-4444';
  await api(email, 'POST', '/applications', application(wixOpen, roleOpen, '21CS4444', 'B.Tech'));
  await Promise.all([1, 2, 3].map(() => api(email, 'POST', '/vci/review')));
  const queue = async () => (await api(ADMIN, 'GET', '/admin/reviews')).body;
  let item = (await queue()).items.filter((r) => r.uid === uid); assert.equal(item.length, 1, 'parallel requests make one entry'); item = item[0];
  assert.equal(item.name, 'Site Person'); assert.equal(item.email, email); assert.equal(item.candidateId, uniqueId); assert.ok(item.requestedAt);
  const path = '/admin/reviews/' + uid;
  assert.equal((await api(ADMIN, 'PATCH', path, { status: 'Scheduled', requestedAt: item.requestedAt })).status, 200);
  assert.equal((await api(email, 'GET', '/vci')).body.requestStatus, 'Scheduled');
  const partial = { scores: Object.fromEntries(SCORE_NAMES.map((n) => [n, n === 'Skills' ? 8 : null])), assessment: null, warnings: '', feedback: { remarks: 'Draft note', strengths: '', improvements: '' }, requestedAt: item.requestedAt };
  assert.equal((await api(ADMIN, 'PUT', path + '/draft', partial)).status, 200);
  assert.equal((await api(email, 'PUT', path + '/draft', partial)).status, 403, 'candidates cannot write assessments');
  item = (await queue()).items.find((r) => r.uid === uid); assert.equal(item.draft.scores.Skills, 8); assert.equal(item.status, 'Scheduled');
  assert.ok(!JSON.stringify((await api(email, 'GET', '/vci')).body).includes('Draft note'), 'drafts stay internal');
  const scores = { Professionalism: 5.5, Communication: 6.5, Reasoning: 6.67, Aptitude: 6.5, Leadership: 5, Skills: 8.8, Academic: 8.5, Projects: 5.5, Experience: 6, 'Role Fit': 6.2 };
  const full = { scores, assessment: 36.68, warnings: '', feedback: { remarks: 'Clear', strengths: 'SQL', improvements: 'Projects' }, requestedAt: item.requestedAt };
  assert.equal((await api(ADMIN, 'POST', path + '/complete', { ...full, scores: { ...scores, Skills: undefined } })).status, 400);
  // Teable saves the row but its response is lost; the retry adopts that row.
  const restore = await failOnce((method, url) => method === 'POST' && url.includes(T.vci), { applied: true });
  assert.equal((await api(ADMIN, 'POST', path + '/complete', full)).status, 502); restore();
  assert.equal((await api(email, 'GET', '/vci')).body.status, 'pending', 'nothing is visible before release');
  assert.equal((await api(ADMIN, 'POST', path + '/complete', { ...full, assessment: 10 })).status, 409, 'saved scores cannot be swapped');
  assert.equal((await api(ADMIN, 'POST', path + '/complete', full)).status, 200);
  const rows = () => teable.find(T.vci, (f) => f.fldUhMjn5z6Qv7M1sLW === uniqueId); assert.equal(rows().length, 1);
  let vci = (await api(email, 'GET', '/vci')).body;
  assert.equal(vci.status, 'available'); assert.equal(vci.requestStatus, 'Completed'); assert.equal(vci.report.core, 30.17); assert.equal(vci.report.test, 45.85);
  assert.equal(vci.report.aggregate, 76.02); assert.equal(vci.report.composite, 70); assert.equal(vci.reportId, rows()[0].id);
  assert.deepEqual(vci.details, { name: 'Site Person', college: 'Sathyabama', department: 'IT', degree: 'B.Tech', position: 'Data Analyst',
    rounds: { screening: null, round1: null, round2: null, attended: false } });
  assert.equal(fields(T.acc, teable.find(T.acc, (f) => f.fldX7y32q8dr4HPAAfo === uid)[0].id).fldiOU0MSQDmCRdSTNO, true);
  assert.equal((await api(email, 'GET', '/notifications')).body.items.filter((n) => n.type === 'VCI_AVAILABLE').length, 1);
  assert.equal((await queue()).closed.find((r) => r.uid === uid).status, 'Completed');
  assert.equal((await api(email, 'POST', '/vci/review')).body.error, 'VCI_TOO_EARLY');
  // Three months later: reassess, keep the first report as history.
  await db.collection('vciReleases').doc(uid).update({ vciReleasedAt: new Date(Date.now() - 100 * 86400000).toISOString() });
  assert.equal((await api(email, 'POST', '/vci/review')).status, 200);
  item = (await queue()).items.find((r) => r.uid === uid); assert.equal(item.type, 'Reassessment'); assert.equal(item.draft, undefined);
  assert.equal((await api(ADMIN, 'POST', path + '/complete', { ...full, requestedAt: item.requestedAt, assessment: 38, feedback: { remarks: 'Better', strengths: '', improvements: '' } })).status, 200);
  vci = (await api(email, 'GET', '/vci')).body;
  assert.equal(rows().length, 2); assert.equal(vci.report.assessment, 38); assert.equal(vci.feedback.remarks, 'Better');
  assert.equal(vci.history.length, 1); assert.equal(vci.history[0].report.assessment, 36.68); assert.equal(vci.history[0].feedback.remarks, 'Clear');
  assert.equal((await api('conflict@example.com', 'GET', '/vci')).body.report, undefined, 'another candidate sees nothing');
});

test('VCI: a rejected request is shown to the candidate and can be sent again', async () => {
  const email = 'conflict@example.com'; const uid = (await admin.auth().getUserByEmail(email)).uid;
  await api(email, 'POST', '/vci/review');
  const row = (await api(ADMIN, 'GET', '/admin/reviews')).body.items.find((r) => r.uid === uid);
  assert.equal((await api(ADMIN, 'PATCH', '/admin/reviews/' + uid, { status: 'Rejected', requestedAt: row.requestedAt })).status, 200);
  const vci = (await api(email, 'GET', '/vci')).body; assert.equal(vci.requestStatus, 'Rejected'); assert.equal(vci.requested, false);
  assert.equal((await api(email, 'POST', '/vci/review')).body.requested, true);
  assert.equal((await api(email, 'GET', '/vci')).body.requestStatus, 'Pending');
});

test('application: a screening decision made in Teable reaches the candidate on the next check', async () => {
  const email = 'web.candidate@example.com';
  const [row] = teable.find(T.apps, (f) => [f.fldl9TO1q70bMSV2o8k].flat().some((c) => c?.id === webCandidate));
  const raw = teable.raw(T.apps, row.id); const before = { ...raw.fields };
  const DECISION = 'fld6pZElN5DgoTIWAM6';
  const mine = async () => {
    const r = await api(email, 'GET', '/applications'); assert.equal(r.status, 200, JSON.stringify(r.body));
    return r.body.applications.find((a) => a.applicationId === row.id);
  };
  delete raw.fields.fldGyNBNbOqC7ZIts9c; delete raw.fields.fldBj2gdroUrvYLrAza; raw.fields.fldA1oorJmXejYa10gK = 'Screening';
  for (const [decision, status, shown] of [['Selected', 'Shortlisted', 'Selected'], ['BackUp', 'Under Review', 'Under Review'], ['Rejected', 'Rejected', 'Rejected'], [null, 'Under Review', '']]) {
    raw.fields[DECISION] = decision;
    const app = await mine();
    assert.equal(app.applicationStatus, status, String(decision)); assert.equal(app.results.screening, shown); assert.equal(app.decision, shown);
  }
  raw.fields[DECISION] = 'BackUp';
  const admin = (await api(ADMIN, 'GET', '/admin/applications')).body.items.find((a) => a.applicationId === row.id);
  assert.equal(admin.decision, 'BackUp', 'admins see the Teable value');
  assert.ok(!JSON.stringify((await api(email, 'GET', '/vci')).body).includes('BackUp'), 'nor through the VCI report');
  raw.fields = before;
});

test('decisions: each candidate sees only their own, per role, whether set in Teable or by an admin', async () => {
  // Two different people with the same name, applying to the same two roles.
  const people = [];
  const roles = ['One', 'Two'].map((n, i) => teable.seed(T.roles, { fldnhByP5CIsVJ1Vfoj: 'Iso ' + n, fldqNjVnafDdl7xcPUp: 'Acme', fldJpB3GAcNfJxA2KIK: 'E2E_ISO_000' + i, fldXhx1a5kyySX0vPwF: 'Open' }));
  await api(ADMIN, 'GET', '/admin/role-mappings'); // new roles are picked up at once instead of after the cache time
  for (const email of ['same.name.one@example.com', 'same.name.two@example.com']) {
    people.push({ email, ...(await websiteCandidate(email, { [C.name]: 'Same Name', [C.roll]: 'SN' + people.length, [C.degree]: 'B.Tech', [C.year]: '2026' })) });
  }
  for (const p of people) p.apps = roles.map((role) => teable.seed(T.apps, { fldl9TO1q70bMSV2o8k: [p.id], fldTHGnf7WgoimKznDD: [role], fldA1oorJmXejYa10gK: 'Screening' }));
  const [a, b] = people;
  const seen = async (p) => {
    const r = await api(p.email, 'GET', '/applications'); assert.equal(r.status, 200, JSON.stringify(r.body));
    assert.deepEqual(r.body.applications.map((x) => x.applicationId).sort(), [...p.apps].sort(), 'exactly their own rows');
    return Object.fromEntries(p.apps.map((id) => { const x = r.body.applications.find((y) => y.applicationId === id); return [x.jobTitleSnapshot, x.applicationStatus]; }));
  };
  const waiting = { 'Iso One': 'Under Review', 'Iso Two': 'Under Review' };
  assert.deepEqual([await seen(a), await seen(b)], [waiting, waiting]);

  // Typed straight into Teable: only this person, only this role.
  teable.raw(T.apps, a.apps[0]).fields.fld6pZElN5DgoTIWAM6 = 'Rejected';
  assert.deepEqual([await seen(a), await seen(b)], [{ ...waiting, 'Iso One': 'Rejected' }, waiting]);

  // Set by an admin in the app: the same rule, and only this person is told.
  const set = await api(ADMIN, 'PATCH', '/admin/applications/' + b.apps[1] + '/decision', { round: 'screening', result: 'Selected', previous: '' });
  assert.equal(set.status, 200, JSON.stringify(set.body));
  assert.equal(fields(T.apps, b.apps[1]).fld6pZElN5DgoTIWAM6, 'Selected');
  assert.deepEqual([await seen(a), await seen(b)], [{ ...waiting, 'Iso One': 'Rejected' }, { ...waiting, 'Iso Two': 'Shortlisted' }]);
  const told = async (p) => (await api(p.email, 'GET', '/notifications')).body.items.filter((n) => n.type === 'APPLICATION_DECISION').length;
  assert.deepEqual([await told(a), await told(b)], [0, 1]);

  // Changed again in Teable after the admin's decision: the latest value wins.
  teable.raw(T.apps, b.apps[1]).fields.fld6pZElN5DgoTIWAM6 = 'Rejected';
  assert.equal((await seen(b))['Iso Two'], 'Rejected');

  // Another person's application cannot be opened, not even by its record ID.
  for (const path of ['/applications/' + b.apps[1], '/admin/applications/' + b.apps[1], '/admin/applications?query=Same']) {
    const r = await api(a.email, 'GET', path);
    assert.ok([403, 404].includes(r.status), path + ' ' + r.status);
  }
  for (const id of people.flatMap((p) => p.apps)) teable.table(T.apps).rows.delete(id);
});

test('admin: application details are complete and search finds the right rows', async () => {
  const id = teable.find(T.apps, (f) => [f.fldl9TO1q70bMSV2o8k].flat().some((c) => c?.id === webCandidate))[0].id;
  const raw = teable.raw(T.apps, id); const before = { ...raw.fields };
  const person = teable.raw(T.cand, webCandidate).fields; const resume = person.fld7E5bV6im7nC1Iu8i;
  Object.assign(raw.fields, { fldLGesjWSXcVoAvu2b: 'Strong SQL', fldt1LgflbRcNMb6BWO: 21.5, fld6pZElN5DgoTIWAM6: 'BackUp',
    fldQZWT9T54ue2Sc5o2: { id: 'usr1', title: 'Interviewer One', email: 's1@example.com', avatarUrl: 'https://x/y' }, });
  person.fld7E5bV6im7nC1Iu8i = [{ name: 'cv.pdf', token: 'SECRET_TOKEN', presignedUrl: 'https://teable.fake/SECRET_URL' }];
  const r = await api(ADMIN, 'GET', '/admin/applications/' + id);
  assert.equal(r.status, 200, JSON.stringify(r.body));
  const value = (section, label) => r.body.sections.find((s) => s.title === section)?.fields.find((f) => f.label === label)?.value;
  assert.equal(value('Application', 'Application record ID'), id);
  assert.equal(value('Candidate', 'Candidate record ID'), webCandidate);
  assert.equal(value('Application', 'Role'), 'Data Analyst');
  assert.equal(value('Application', 'Application Remark'), 'Strong SQL');
  assert.equal(value('Screening', 'Screening Decision'), 'BackUp');
  assert.equal(value('Interviews', 'Interviewer 1'), 'Interviewer One');
  assert.equal(value('Interviews', 'Round 1 Result'), '', 'empty results are listed too');
  assert.equal(value('AI screening', 'AI Score'), '21.5');
  assert.equal(value('Application', 'Resume'), 'cv.pdf');
  assert.ok(!/SECRET/.test(JSON.stringify(r.body)), 'no file tokens or links');
  // Columns outside the usual groups are not lost.
  assert.equal(value('Other details', 'Fillout Submission ID'), 'fillout-1');
  raw.fields = before; person.fld7E5bV6im7nC1Iu8i = resume;
  assert.equal((await api(ADMIN, 'GET', '/admin/applications/not-a-record')).status, 400);

  const number = teable.view(T.apps, raw, 'id').fields.fldmK1cj5kNZN0XuzaE;
  const find = async (q) => { const x = await api(ADMIN, 'GET', '/admin/applications?query=' + encodeURIComponent(q)); assert.equal(x.status, 200, q + JSON.stringify(x.body)); return x.body.items; };
  for (const q of ['web.CANDIDATE@', 'web cand', '#' + number, String(number), 'data anal', 'E2E_DA_0001']) {
    assert.ok((await find(q)).some((x) => x.applicationId === id), q);
  }
  assert.ok((await find('web.candidate@example.com')).every((x) => x.candidateEmail.toLowerCase() === 'web.candidate@example.com'));
  assert.deepEqual(await find('no such person'), []);
});

test('college: pending, rejected, resubmitted, approved and withdrawn accounts get the right access', async () => {
  const email = 'review@college-e2e.ac.in'; const uid = await emulatorUser(email);
  // What the app sends when it reopens: the account's saved role must win over "candidate".
  const reopen = async () => (await api(email, 'POST', '/profile/bootstrap', { accountType: 'candidate' })).body.user;
  const profile = async () => (await db.collection('userProfiles').doc(uid).get()).data();
  const blocked = async () => { for (const p of ['/college/dashboard', '/college/students']) assert.equal((await api(email, 'GET', p)).status, 403, p);
    assert.equal((await api(email, 'POST', '/college/roster', { emails: ['x@example.com'] })).status, 403); };
  const decide = (body) => api(ADMIN, 'PATCH', '/admin/colleges/' + uid + '/approval', body);
  const listed = async () => (await api(ADMIN, 'GET', '/admin/colleges')).body.items.find((c) => c.id === uid);

  await api(email, 'POST', '/profile/bootstrap', { accountType: 'college', fullName: 'Coordinator', institutionName: 'Review College' });
  assert.equal((await reopen()).collegeApprovalStatus, 'pending'); await blocked();
  assert.equal((await listed()).collegeApprovalStatus, 'pending'); assert.equal((await listed()).collegeName, 'Review College');
  assert.equal((await api(email, 'PATCH', '/admin/colleges/' + uid + '/approval', { status: 'approved' })).status, 403, 'cannot approve itself');
  const self = await api(email, 'PATCH', '/profile', { collegeApprovalStatus: 'approved' });
  assert.equal(self.status, 403); assert.equal((await profile()).collegeApprovalStatus, 'pending');

  assert.equal((await decide({ status: 'rejected' })).body.error, 'REASON_REQUIRED');
  assert.equal((await decide({ status: 'rejected', reason: 'Name does not match' })).status, 200);
  let user = await reopen();
  assert.equal(user.collegeApprovalStatus, 'rejected'); assert.equal(user.collegeRejectionReason, 'Name does not match'); await blocked();

  const again = await api(email, 'POST', '/profile/college-resubmit', { institutionName: 'Review College of Arts', collegeName: 'Review College of Arts' });
  assert.equal(again.status, 200, JSON.stringify(again.body)); assert.equal(again.body.user.collegeApprovalStatus, 'pending'); await blocked();
  assert.equal((await listed()).collegeApprovalStatus, 'pending'); assert.equal((await listed()).collegeName, 'Review College of Arts');

  assert.equal((await decide({ status: 'approved' })).status, 200);
  const saved = await profile();
  assert.equal(saved.collegeApprovalStatus, 'approved'); assert.ok(saved.institutionId); assert.equal(saved.collegeRejectionReason, '');
  user = await reopen(); // the same sign-in, no new token needed
  assert.equal(user.role, 'college'); assert.equal(user.collegeVerified, true);
  assert.equal((await api(email, 'GET', '/college/dashboard')).status, 200);
  assert.equal((await api(email, 'POST', '/profile/college-resubmit', {})).status, 409, 'an approved college has nothing to resubmit');

  assert.equal((await decide({ status: 'rejected', reason: 'Closed' })).status, 200); await blocked();
});

test('admin: the newest application is first, however many older ones exist', async () => {
  const rows = teable.table(T.apps).rows; const seeded = [];
  const add = () => { seeded.push(teable.seed(T.apps, { fldl9TO1q70bMSV2o8k: [webCandidate], fldTHGnf7WgoimKznDD: [roleOpen], fldA1oorJmXejYa10gK: 'Screening' })); return seeded.at(-1); };
  for (let i = 0; i < 30; i++) add();
  const newest = add();
  const first = (await api(ADMIN, 'GET', '/admin/applications')).body;
  assert.equal(first.items.length, 25);
  assert.equal(first.items[0].applicationId, newest); assert.equal(first.items[0].linked, true);
  const all = [...first.items];
  for (let offset = first.nextOffset; offset !== null;) {
    const page = (await api(ADMIN, 'GET', '/admin/applications?offset=' + offset)).body;
    all.push(...page.items); offset = page.nextOffset;
  }
  assert.equal(new Set(all.map((a) => a.applicationId)).size, rows.size, 'paging reaches every application once');
  const numbers = all.map((a) => a.applicationNumber);
  assert.deepEqual(numbers, [...numbers].sort((a, b) => b - a));
  for (const id of seeded) rows.delete(id);
});

test('status flow: candidate applies, admin decides, Teable stores it and the candidate sees it', async () => {
  const email = 'web.candidate@example.com';
  const roles = [1, 2, 3, 4].map((n) => teable.seed(T.roles, { fldnhByP5CIsVJ1Vfoj: 'Flow ' + n, fldqNjVnafDdl7xcPUp: 'Acme', fldJpB3GAcNfJxA2KIK: 'E2E_FL_000' + n, fldXhx1a5kyySX0vPwF: 'Open' }));
  const wixId = 'wix-flow-1';
  wix.items.set(wixId, { ...wix.items.get(wixOpen), _id: wixId, id: wixId, job_id: 'E2E_FL_0001', job_title: 'Flow 1' });
  const history = JSON.stringify([...teable.table(T.apps).rows.values()]);
  const resume = (await api(email, 'GET', '/application-roles?wixRecordId=' + wixId)).body.applicant;
  const body = (extra = {}) => ({ submissionId: uuid(), wixRecordId: wixId, name: resume.name, registrationNumber: resume.registrationNumber, phone: resume.phone,
    collegeName: resume.collegeName, degree: resume.degree, roles: { first: roles[0], second: roles[1], third: roles[2] }, disclaimerAccepted: true,
    resume: { fileName: 'cv.pdf', contentBase64: PDF }, ...extra });

  // Candidate -> Teable: one row per role, at most three, never a duplicate.
  assert.equal((await api(email, 'POST', '/applications', body({ roles: { first: roles[0], second: roles[1], third: roles[2], fourth: roles[3] } }))).status, 400);
  const sent = await api(email, 'POST', '/applications', body());
  assert.equal(sent.status, 201, JSON.stringify(sent.body));
  const ids = sent.body.results.map((r) => r.application.applicationId);
  assert.equal(new Set(ids).size, 3);
  ids.forEach((id, i) => {
    const f = fields(T.apps, id);
    assert.equal([f.fldTHGnf7WgoimKznDD].flat()[0].id, roles[i]); assert.equal([f.fldl9TO1q70bMSV2o8k].flat()[0].id, webCandidate);
    assert.equal(f.fldA1oorJmXejYa10gK, 'Screening');
  });
  const again = await api(email, 'POST', '/applications', body());
  assert.ok(again.body.results.every((r) => r.status === 'already_applied'), JSON.stringify(again.body));
  assert.equal(teable.find(T.apps, (f) => roles.includes([f.fldTHGnf7WgoimKznDD].flat()[0]?.id)).length, 3);

  // Teable -> admin.
  const id = ids[0], other = JSON.stringify(ids.slice(1).map((x) => teable.raw(T.apps, x)));
  const onAdmin = async () => (await api(ADMIN, 'GET', '/admin/applications')).body.items.find((a) => a.applicationId === id);
  const onCandidate = async () => (await api(email, 'GET', '/applications')).body.applications.find((a) => a.applicationId === id);
  assert.equal((await onAdmin()).applicationStatus, 'Under Review');

  // Admin -> Teable -> candidate, for each kind of change.
  const notices = async () => (await api(email, 'GET', '/notifications')).body.items.filter((n) => n.type === 'APPLICATION_DECISION');
  assert.equal((await notices()).length, 0);
  const writesBefore = teable.writes.length;
  const decide = (round, result, previous) => api(ADMIN, 'PATCH', '/admin/applications/' + id + '/decision', { round, result, previous });
  const steps = [
    [() => decide('screening', 'BackUp', ''), 'fld6pZElN5DgoTIWAM6', 'BackUp', 'Under Review'],
    [() => decide('screening', 'Selected', 'BackUp'), 'fld6pZElN5DgoTIWAM6', 'Selected', 'Shortlisted'],
    [() => api(ADMIN, 'PATCH', '/admin/applications/' + id + '/stage', { stage: 'Round 1' }), 'fldA1oorJmXejYa10gK', 'Round 1', 'Shortlisted'],
    [() => decide('round1', 'Rejected', ''), 'fldGyNBNbOqC7ZIts9c', 'Rejected', 'Rejected'],
    [() => decide('round1', null, 'Rejected'), 'fldGyNBNbOqC7ZIts9c', undefined, 'Shortlisted'],
    [() => decide('round1', 'Selected', ''), 'fldGyNBNbOqC7ZIts9c', 'Selected', 'Shortlisted'],
    [() => decide('round2', 'Selected', ''), 'fldBj2gdroUrvYLrAza', 'Selected', 'Selected'],
  ];
  for (const [act, field, stored, status] of steps) {
    const label = field + ' ' + stored;
    const done = await act(); assert.equal(done.status, 200, label + JSON.stringify(done.body));
    assert.equal(fields(T.apps, id)[field], stored, label);
    assert.equal((await onAdmin()).applicationStatus, status, label);
    assert.equal((await onCandidate()).applicationStatus, status, label);
  }
  assert.deepEqual((await onCandidate()).results, { screening: 'Selected', round1: 'Selected', round2: 'Selected' }, 'earlier rounds stay');

  // One notice per decision set (5), none for clearing it, and never the result itself.
  const told = await notices();
  assert.equal(told.length, 5);
  assert.equal(told[0].body, 'There is a new Round 2 result for your Flow 1 application. Open My Applications to see it.');
  assert.ok(told.every((n) => n.relatedRoute === '/candidate/applications'), 'tapping one opens My Applications');
  assert.ok(told.every((n) => !n.read && !/BackUp|Selected|Rejected/.test(n.title + n.body)));

  // Refused: unknown options, a stale screen, a candidate, and undoing a confirmed placement.
  const count = teable.writes.length;
  assert.equal((await decide('round1', 'BackUp', 'Selected')).status, 400);
  assert.equal((await decide('name', 'Selected', '')).status, 400);
  assert.equal((await decide('screening', 'Rejected', 'BackUp')).body.error, 'DECISION_CHANGED');
  assert.equal((await api(email, 'PATCH', '/admin/applications/' + id + '/decision', { round: 'screening', result: 'Rejected', previous: 'Selected' })).status, 403);
  assert.equal((await api(ADMIN, 'PUT', '/admin/placements/' + id, { confirmed: true })).status, 200);
  assert.equal((await decide('round2', 'Rejected', 'Selected')).body.error, 'PLACEMENT_CONFIRMED');
  assert.equal((await decide('screening', 'Selected', 'Selected')).body.changed, false);
  assert.equal(teable.writes.length, count, 'refused and repeated decisions write nothing');
  assert.equal((await notices()).length, 5, 'refused and repeated decisions notify nobody');
  await api(ADMIN, 'PUT', '/admin/placements/' + id, { confirmed: false });

  // Only this row's status columns changed; other rows and older applications are intact.
  const allowed = ['fldA1oorJmXejYa10gK', 'fld6pZElN5DgoTIWAM6', 'fldGyNBNbOqC7ZIts9c', 'fldBj2gdroUrvYLrAza'];
  for (const w of teable.writes.slice(writesBefore)) {
    assert.equal(w.id, id); assert.equal(w.keys.length, 1); assert.ok(allowed.includes(w.keys[0]), w.keys[0]);
  }
  assert.equal(JSON.stringify(ids.slice(1).map((x) => teable.raw(T.apps, x))), other);
  assert.equal(JSON.stringify([...teable.table(T.apps).rows.values()].filter((r) => !ids.includes(r.id))), history);
});

test('recruiter: sees only assigned applications and moves their stage', async () => {
  const [mine, other, plain] = ['Asha.R@voltare-e2e.test', 'asha.r@voltare-e2e.test.other', 'ben@voltare-e2e.test'];
  teable.people = [{ id: 'usrOther', email: other, name: 'Other' }, { id: 'usrAsha', email: mine, name: 'Asha' }];
  const person = (p) => ({ id: p.id, email: p.email, title: p.name });
  const recruiter = mine.toLowerCase();
  const uid = await emulatorUser(recruiter, { mfa: true }); await admin.auth().setCustomUserClaims(uid, { role: 'recruiter' });
  const withRole = async (email, id, mfa) => { // Same unsigned emulator token as the admin, with the recruiter claim.
    await refreshToken(id, email, { mfa: true });
    const [h, p] = tokens[email].split('.'); const c = JSON.parse(Buffer.from(p, 'base64url'));
    c.role = 'recruiter'; if (!mfa) delete c.firebase.sign_in_second_factor;
    tokens[email] = h + '.' + Buffer.from(JSON.stringify(c)).toString('base64url') + '.';
  };
  await withRole(recruiter, uid, true);
  const seed = (extra) => teable.seed(T.apps, { fldl9TO1q70bMSV2o8k: [webCandidate], fldTHGnf7WgoimKznDD: [roleOpen], ...extra });
  const [asha, someone] = [teable.people[1], teable.people[0]].map(person);
  const theirs = seed({ fldQZWT9T54ue2Sc5o2: someone, fldA1oorJmXejYa10gK: 'Screening' });
  const unassigned = seed({});
  const first = seed({ fldQZWT9T54ue2Sc5o2: asha }); // never given a stage, like most live rows
  const second = seed({ fldMz1eu7F0UKRy7zxD: asha, fldA1oorJmXejYa10gK: 'Screening', fld6pZElN5DgoTIWAM6: 'Selected' });
  const seeded = [theirs, unassigned, first, second];

  const list = await api(recruiter, 'GET', '/recruiter/applications');
  assert.equal(list.status, 200, JSON.stringify(list.body));
  assert.deepEqual(list.body.items.map((a) => a.applicationId), [second, first], 'assigned only, newest first');
  assert.deepEqual(list.body.stages, ['Screening', 'Round 1', 'Round 2']);
  assert.equal(list.body.items[1].stage, '');

  const move = (id, stage, previous, who = recruiter) => api(who, 'PATCH', '/recruiter/applications/' + id + '/stage', { stage, previous });
  const before = teable.writes.length;
  assert.equal((await move(theirs, 'Round 1', 'Screening')).body.error, 'NOT_ASSIGNED');
  assert.equal((await move(unassigned, 'Round 1', '')).body.error, 'NOT_ASSIGNED');
  assert.equal((await move(second, 'Round 2', 'Round 1')).body.error, 'STAGE_CHANGED');
  assert.equal((await move(second, 'Interview Scheduled', 'Screening')).status, 400);
  assert.equal((await move(second, 'Round 1', 'Screening', 'web.candidate@example.com')).status, 403);
  assert.equal((await api('web.candidate@example.com', 'GET', '/recruiter/applications')).status, 403);
  assert.equal((await api(recruiter, 'GET', '/admin/applications')).status, 403, 'the full list stays with admins');
  assert.equal((await api(recruiter, 'PATCH', '/admin/applications/' + second + '/decision', { round: 'screening', result: 'Rejected', previous: 'Selected' })).status, 403);
  assert.equal(teable.writes.length, before);

  const moved = await move(second, 'Round 1', 'Screening');
  assert.equal(moved.status, 200, JSON.stringify(moved.body));
  assert.equal((await move(first, 'Screening', '')).status, 200);
  assert.deepEqual(teable.writes.slice(before).map((w) => [w.id, w.keys]), [[second, ['fldA1oorJmXejYa10gK']], [first, ['fldA1oorJmXejYa10gK']]]);
  assert.equal(fields(T.apps, second).fldA1oorJmXejYa10gK, 'Round 1');
  const seen = (await api('web.candidate@example.com', 'GET', '/applications')).body.applications.find((a) => a.applicationId === second);
  assert.equal(seen.stage, 'Round 1'); assert.equal(seen.applicationStatus, 'Shortlisted');

  await withRole(recruiter, uid, false);
  assert.equal((await api(recruiter, 'GET', '/recruiter/applications')).body.error, 'MFA_REQUIRED');
  const benId = await emulatorUser(plain, { mfa: true }); await withRole(plain, benId, true);
  assert.deepEqual((await api(plain, 'GET', '/recruiter/applications')).body.items, [], 'not a Teable collaborator');
  for (const id of seeded) teable.table(T.apps).rows.delete(id);
});

// ---------- Release work: registration, corrections, admin queue, deletion ----------
async function verifyEmail(uid, email) { await admin.auth().updateUser(uid, { emailVerified: true }); await refreshToken(uid, email); }
const queue = async () => (await api(ADMIN, 'GET', '/admin/action-queue')).body.groups;
const profileOf = async (uid) => (await db.collection('userProfiles').doc(uid).get()).data();
const logged = async (action) => (await api(ADMIN, 'GET', '/admin/activity?limit=200')).body.items.filter((x) => x.action === action);

test('college: a personal address is saved at signup, verified, reviewed and never approved by itself', async () => {
  const email = 'placement.cell@gmail.com'; const uid = await emulatorUser(email, { verified: false });
  const details = { accountType: 'college', fullName: 'Asha Rao', institutionName: 'Hill College', collegeName: 'Hill College', phone: '+91 900' };
  const signup = await api(email, 'POST', '/profile/bootstrap', details);
  assert.equal(signup.status, 200, JSON.stringify(signup.body));
  assert.equal(signup.body.user.collegeApprovalStatus, 'awaiting_email_verification');
  assert.equal(signup.body.user.role, 'college'); assert.equal(signup.body.user.collegeVerified, false);
  assert.ok((await queue()).awaitingEmail.items.some((x) => x.id === uid));
  const early = await api(ADMIN, 'PATCH', '/admin/colleges/' + uid + '/approval', { status: 'approved' });
  assert.equal(early.status, 409); assert.equal(early.body.error, 'EMAIL_NOT_VERIFIED');
  assert.equal((await api(email, 'GET', '/college/dashboard')).body.error, 'EMAIL_UNVERIFIED');

  await verifyEmail(uid, email);
  const opened = await api(email, 'GET', '/profile');
  assert.equal(opened.body.user.collegeApprovalStatus, 'pending', 'the request moves to review by itself');
  assert.equal((await profileOf(uid)).collegeApprovalStatus, 'pending', 'and the move is saved');
  assert.equal((await api(email, 'GET', '/college/dashboard')).body.error, 'COLLEGE_APPROVAL_PENDING');
  assert.equal((await api(email, 'PATCH', '/profile', { phone: '1' })).status, 403, 'nothing is editable before approval');
  const waiting = (await queue()).colleges.items.find((x) => x.id === uid);
  assert.equal(waiting.title, 'Hill College');
  const row = (await api(ADMIN, 'GET', '/admin/colleges')).body.items.find((x) => x.id === uid);
  assert.equal(row.emailType, 'personal'); assert.equal(row.emailVerified, true);

  const decide = (body) => api(ADMIN, 'PATCH', '/admin/colleges/' + uid + '/approval', body);
  assert.equal((await decide({ status: 'needs_info' })).body.error, 'REASON_REQUIRED');
  assert.equal((await decide({ status: 'needs_info', reason: 'Send your AICTE code' })).status, 200);
  let user = (await api(email, 'GET', '/profile')).body.user;
  assert.equal(user.collegeApprovalStatus, 'needs_info'); assert.equal(user.collegeStatusReason, 'Send your AICTE code');
  assert.equal((await api(email, 'GET', '/college/dashboard')).body.error, 'COLLEGE_INFO_REQUIRED');
  assert.equal((await api(email, 'POST', '/profile/college-resubmit', { institutionAddress: '1 Hill Road' })).body.user.collegeApprovalStatus, 'pending');
  assert.equal((await decide({ status: 'approved' })).status, 200);

  user = (await api(email, 'PATCH', '/profile', { phone: '+91 901', city: 'Ooty' })).body.user;
  assert.equal(user.phone, '+91 901'); assert.equal(user.city, 'Ooty');
  assert.equal((await api(email, 'PATCH', '/profile', { institutionName: 'Another College' })).body.error, 'COLLEGE_FIELD_LOCKED');
  assert.equal((await api(email, 'PATCH', '/profile', { institutionId: 'x' })).status, 400);

  assert.equal((await decide({ status: 'suspended', reason: 'Under investigation' })).status, 200);
  user = (await api(email, 'POST', '/profile/bootstrap', { accountType: 'candidate' })).body.user; // what the app sends on reopening
  assert.equal(user.collegeApprovalStatus, 'suspended'); assert.equal(user.collegeStatusReason, 'Under investigation');
  for (const [method, path] of [['GET', '/college/dashboard'], ['GET', '/jobs'], ['GET', '/notifications'], ['PATCH', '/profile'], ['POST', '/college/roster']]) {
    assert.equal((await api(email, method, path, method === 'GET' ? undefined : {})).status, 403, path);
  }
  assert.equal((await decide({ status: 'approved' })).status, 200);
  assert.equal((await api(email, 'GET', '/college/dashboard')).status, 200);
  const inbox = (await api(email, 'GET', '/notifications')).body.items;
  assert.deepEqual([...new Set(inbox.map((n) => n.type))].sort(), ['COLLEGE_APPROVED', 'COLLEGE_INFO_REQUESTED', 'COLLEGE_SUSPENDED']);
  assert.ok(inbox.every((n) => n.relatedRoute === '/college' && !/AICTE|investigation/.test(n.body)));
  for (const action of ['college_registration', 'college_email_verified', 'college_resubmitted', 'college_profile_updated', 'college_suspended']) {
    const entry = (await logged(action)).find((x) => x.targetRecordId === uid);
    assert.equal(entry?.targetName, 'Hill College', action);
  }
  assert.equal((await logged('college_registration')).filter((x) => x.targetRecordId === uid).length, 1, 'reopening is not a new registration');
});

test('college: a second officer is approved with notice, and is listed with the college', async () => {
  const [first, second] = ['head@hill-e2e.org', 'deputy@hill-e2e.org'];
  const uids = [];
  for (const [email, name] of [[first, 'Head'], [second, 'Deputy']]) {
    uids.push(await emulatorUser(email));
    await api(email, 'POST', '/profile/bootstrap', { accountType: 'college', fullName: name, institutionName: 'Valley College' });
  }
  await api(ADMIN, 'PATCH', '/admin/colleges/' + uids[0] + '/approval', { status: 'approved' });
  assert.equal((await api(ADMIN, 'PUT', '/admin/colleges/' + uids[0] + '/officers', { officer: uids[1] })).status, 200);
  const officers = (await api(ADMIN, 'GET', '/admin/colleges/' + uids[0] + '/officers')).body.items;
  assert.deepEqual(officers.map((x) => [x.fullName, x.status, x.primary]).sort(), [['Deputy', 'approved', false], ['Head', 'approved', true]]);
  assert.equal((await api(second, 'GET', '/notifications')).body.items[0].type, 'COLLEGE_APPROVED');
  assert.equal((await logged('college_officer_approved'))[0].targetName, 'Deputy');
  assert.equal((await api(first, 'GET', '/admin/colleges/' + uids[0] + '/officers')).status, 403);
});

test('correction: a college registered as a candidate is moved to review with everything kept, and can be moved back', async () => {
  const email = 'wrong.tab@college-e2e.org'; const uid = await emulatorUser(email);
  await api(email, 'POST', '/profile/bootstrap', { accountType: 'candidate', fullName: 'Ravi K', ...ANSWERS, collegeName: 'My Own College', registrationNumber: 'RK0077' });
  // Pretend another college tracks this "student".
  await db.collection('userProfiles').doc(uid).update({ institutionId: 'tracked-by-another' });
  const before = await profileOf(uid);
  assert.ok(before.candidateRecord);
  // Signing in through the College tab must not silently change anything.
  assert.equal((await api(email, 'POST', '/profile/bootstrap', { accountType: 'college', institutionName: 'Lake College' })).body.user.role, 'candidate');
  assert.equal((await api(email, 'POST', '/account/type-request', { institutionName: 'Lake College' })).status, 200);
  assert.equal((await queue()).accountTypes.items.find((x) => x.id === uid).title, 'Lake College');

  const path = '/admin/users/' + uid + '/account-type';
  assert.equal((await api(email, 'POST', path, { to: 'college', reason: 'me please' })).status, 403, 'nobody corrects their own account');
  const preview = (await api(ADMIN, 'GET', path + '?to=college')).body;
  assert.equal(preview.from, 'candidate'); assert.equal(preview.applications, 0); assert.equal(preview.needsPassword, false);
  // With an application on record the administrator has to confirm.
  const app = teable.seed(T.apps, { fldl9TO1q70bMSV2o8k: [before.candidateRecord], fldTHGnf7WgoimKznDD: [roleOpen] });
  const body = { to: 'college', reason: 'Used the candidate tab', institutionName: 'Lake College' };
  assert.equal((await api(ADMIN, 'POST', path, body)).body.error, 'CONFIRM_APPLICATIONS');
  const moved = await api(ADMIN, 'POST', path, { ...body, confirmApplications: true });
  assert.equal(moved.status, 200, JSON.stringify(moved.body)); assert.equal(moved.body.collegeApprovalStatus, 'pending', 'never approved here');
  let after = await profileOf(uid);
  assert.equal(after.role, 'college'); assert.equal(after.institutionName, 'Lake College');
  for (const key of ['candidateRecord', 'candidateUniqueId', 'degree', 'fullName']) assert.equal(after[key], before[key], key);
  assert.notEqual(after.institutionId, 'tracked-by-another', 'cannot reach the other college\'s students');
  assert.ok(teable.raw(T.apps, app), 'the application is untouched');
  assert.equal((await api(email, 'GET', '/college/dashboard')).status, 403);
  assert.equal((await api(email, 'GET', '/profile')).body.user.collegeApprovalStatus, 'pending');
  assert.ok(!(await queue()).accountTypes.items.some((x) => x.id === uid));

  await api(ADMIN, 'PATCH', '/admin/colleges/' + uid + '/approval', { status: 'approved' });
  const back = { to: 'candidate', reason: 'It was a student after all', confirmApplications: true };
  assert.equal((await api(ADMIN, 'POST', path, back)).body.error, 'COLLEGE_APPROVED');
  await api(ADMIN, 'PATCH', '/admin/colleges/' + uid + '/approval', { status: 'rejected', reason: 'Not a college' });
  assert.equal((await api(ADMIN, 'POST', path, back)).status, 200);
  after = await profileOf(uid);
  assert.equal(after.role, 'candidate'); assert.equal(after.institutionId, 'tracked-by-another'); assert.equal(after.collegeName, 'My Own College');
  assert.equal(after.roleHistory.length, 2);
  assert.equal((await api(email, 'GET', '/applications')).body.applications.length, 1);
  assert.equal((await logged('account_type_corrected')).length, 2);
  const adminUid = (await admin.auth().getUserByEmail(ADMIN)).uid;
  assert.equal((await api(ADMIN, 'GET', '/admin/users/' + adminUid + '/account-type?to=candidate')).status, 403);
});

test('admin: people are found by college, exported safely, and the log names them', async () => {
  const found = (await api(ADMIN, 'GET', '/admin/users?role=candidate&query=my own college')).body.items;
  assert.deepEqual(found.map((u) => u.email), ['wrong.tab@college-e2e.org']);
  assert.equal((await api('wrong.tab@college-e2e.org', 'GET', '/admin/users/export')).status, 403);
  const csv = (await api(ADMIN, 'GET', '/admin/users/export?role=college')).body;
  assert.match(csv, /^\uFEFF?Name,Email,Role/); assert.match(csv, /Asha Rao,placement\.cell@gmail\.com,college/);
  assert.ok(!csv.includes('wrong.tab@'), 'the filter applies');
  const [entry] = await logged('accounts_exported');
  assert.match(entry.targetName, /college accounts?$/); assert.ok(entry.actorName);
  for (const x of (await api(ADMIN, 'GET', '/admin/activity?limit=200')).body.items) assert.ok(x.actorName, x.action);
  const nobody = ['/admin/action-queue', '/admin/activity', '/admin/colleges'];
  for (const p of nobody) assert.equal((await api('placement.cell@gmail.com', 'GET', p)).status, 403, p);
});

test('candidate: role names never carry the client, and repeated titles use the Job ID', async () => {
  const email = 'roles@example.com'; await websiteCandidate(email, { [C.year]: '2026', [C.type]: 'SIST', [C.cycle]: 'B1', [C.degree]: 'B.Tech', [C.roll]: '21CS7001' });
  const twin = teable.seed(T.roles, { fldnhByP5CIsVJ1Vfoj: 'Data Analyst', fldqNjVnafDdl7xcPUp: 'Hidden Client', fldJpB3GAcNfJxA2KIK: 'E2E_DA_0099', fldXhx1a5kyySX0vPwF: 'Open' });
  await require('../../src/services/cache').invalidate('roles');
  const { roles } = (await api(email, 'GET', '/application-roles?wixRecordId=' + wixOpen)).body;
  assert.ok(roles.length > 1); assert.ok(roles.every((r) => r.company === ''));
  assert.ok(!/Acme|Beta|Hidden Client/.test(JSON.stringify(roles)));
  assert.equal(roles.find((r) => r.id === twin).label, 'Data Analyst (Job ID E2E_DA_0099)');
  assert.equal(roles.find((r) => r.id === roleOpen).label, 'Data Analyst (Job ID E2E_DA_0001)');
  const sent = await api(email, 'POST', '/applications', application(wixOpen, roleOpen, '21CS7001', 'B.Tech'));
  assert.equal(sent.body.results[0].status, 'submitted', JSON.stringify(sent.body));
  const id = sent.body.results[0].application.applicationId;
  assert.deepEqual(teable.view(T.apps, teable.raw(T.apps, id), 'id').fields.fldTHGnf7WgoimKznDD.id, roleOpen, 'linked to the chosen role');
  assert.ok(!/Acme/.test(JSON.stringify([sent.body, (await api(email, 'GET', '/applications')).body])));
  teable.table(T.roles).rows.delete(twin); await require('../../src/services/cache').invalidate('roles');
});

test('career reads: Substack posts arrive with picture, date and link', async () => {
  const { body } = await api('roles@example.com', 'GET', '/blogs?refresh=true');
  const post = body.items.find((x) => x.url?.endsWith('/interview-tips'));
  assert.equal(post.title, 'Interview tips'); assert.equal(post.publishedAt, '2026-10-31T03:30:57.000Z');
  assert.equal(post.coverUrl, 'https://substackcdn.com/i.png'); assert.equal(post.author, 'Asha');
  assert.equal(body.substack.available, true);
});

test('deletion: the account always goes, and recruitment records follow the person\'s choice', async () => {
  const { config } = require('../../src/config/env');
  const email = 'roles@example.com'; const { uid } = await admin.auth().getUserByEmail(email);
  const { candidateRecord } = await profileOf(uid);
  // Both switches are off by default: nothing is deleted or retained before management approves it.
  assert.equal(config.accountDeletionEnabled, false); assert.equal(config.retentionApproved, false);
  assert.deepEqual((await api(email, 'GET', '/account/deletion')).body, { enabled: false, retention: null });
  const refused = await api(email, 'POST', '/account/deletion', { confirm: 'DELETE' });
  assert.equal(refused.status, 403); assert.equal(refused.body.error, 'ACCOUNT_DELETION_DISABLED');
  assert.ok(await profileOf(uid)); assert.ok(await admin.auth().getUser(uid));

  config.accountDeletionEnabled = true;
  assert.deepEqual((await api(email, 'GET', '/account/deletion')).body, { enabled: true, retention: null }, 'no unapproved retention is offered');
  config.retentionApproved = true;
  const offer = (await api(email, 'GET', '/account/deletion')).body.retention;
  assert.deepEqual(offer, { months: 12, preselected: true, policyVersion: 'draft' });
  assert.equal((await api(email, 'POST', '/account/deletion', {})).body.error, 'CONFIRMATION_REQUIRED');
  const old = { uid, email, role: 'candidate', authTime: Math.floor(Date.now() / 1000) - 3600 };
  await assert.rejects(require('../../src/services/accountDeletion').deleteAccount(old), { publicCode: 'REAUTH_REQUIRED' });
  const stale = await api(email, 'POST', '/account/deletion', { confirm: 'DELETE', retention: { retain: true, months: 24, policyVersion: 'draft' } });
  assert.equal(stale.body.error, 'RETENTION_TERMS_CHANGED'); assert.ok(await admin.auth().getUser(uid), 'nothing happened yet');

  // 1. With consent: the account goes, the records stay for twelve months.
  await db.collection('adminActivityLogs').add({ action: 'vci_released', targetRecordId: uid, targetName: 'Role Person', adminUserId: 'x', createdAt: new Date() });
  const done = await api(email, 'POST', '/account/deletion', { confirm: 'DELETE', retention: { retain: true, months: 12, policyVersion: 'draft' } });
  assert.equal(done.status, 200, JSON.stringify(done.body)); assert.equal(done.body.retention, 'granted'); assert.equal(done.body.erasurePending, false);
  const days = (Date.parse(done.body.keptUntil) - Date.now()) / 86400000; assert.ok(days > 364 && days < 367, String(days));
  await assert.rejects(admin.auth().getUser(uid));
  for (const c of ['userProfiles', 'userSessions', 'candidateIdAssignments', 'identityReviews', 'candidateRegistrations', 'vciRequests']) {
    assert.equal((await db.collection(c).doc(uid).get()).exists, false, c);
  }
  for (const c of ['deviceTokens', 'voltareCandidateOwners', 'candidateIdReservations']) assert.ok((await db.collection(c).where('uid', '==', uid).get()).empty, c);
  assert.ok(!(await db.collection('voltareApplicationSubmissions').get()).docs.some((d) => JSON.stringify(d.data()).includes(uid)));
  assert.equal(teable.find(T.acc, (f) => Object.values(f).includes(uid)).length, 0, 'App Accounts row removed');
  assert.ok(teable.raw(T.cand, candidateRecord), 'kept with consent');
  assert.ok(!(await db.collection('adminActivityLogs').get()).docs.some((d) => d.data().targetName === 'Role Person'), 'names leave the log');
  const stored = (await db.collection('accountDeletions').doc(uid).get()).data();
  assert.equal(stored.retention.preselected, true); assert.equal(stored.retention.policyVersion, 'draft'); assert.ok(!JSON.stringify(stored).includes(email));

  const path = '/admin/account-deletions/' + uid;
  const waiting = async () => (await queue()).deletions.items.find((x) => x.id === uid);
  assert.match((await waiting()).subtitle, /Teable trash/, 'the deleted app row still sits in the trash');
  assert.equal((await api(ADMIN, 'POST', path + '/erase', { confirm: 'ERASE' })).body.error, 'NOT_DUE', 'consent protects the records');
  assert.equal((await api(ADMIN, 'POST', path + '/hold', { reason: 'Not needed' })).status, 409);
  assert.equal((await api(ADMIN, 'POST', path + '/complete', { trashCleared: true })).status, 400);
  assert.equal((await api(ADMIN, 'POST', path + '/complete', { trashCleared: true, otherRecordsChecked: true })).body.status, 'retained');
  assert.equal(await waiting(), undefined);
  for (const [method, p] of [['GET', ''], ['POST', '/erase'], ['POST', '/withdraw']]) {
    assert.equal((await api('web.candidate@example.com', method, path + p, method === 'GET' ? undefined : { confirm: 'ERASE' })).status, 403, 'only the Super Admin');
  }

  // 2. Expiry brings the records back for a decision.
  const ref = db.collection('accountDeletions').doc(uid); const past = '2026-01-01T00:00:00.000Z';
  await ref.update({ eraseAt: past, dueAt: past });
  assert.match((await waiting()).subtitle, /retention period has ended/);
  await ref.update({ eraseAt: stored.retention.expiresAt, dueAt: stored.retention.expiresAt });

  // 3. Withdrawal, found by the person's email address, makes them due at once.
  const register = (await api(ADMIN, 'GET', '/admin/account-deletions?email=' + encodeURIComponent(email))).body;
  assert.deepEqual(register.items.map((x) => [x.id, x.decision, x.status]), [[uid, 'granted', 'retained']]);
  assert.equal(register.settings.months, 12);
  assert.equal((await api(ADMIN, 'POST', path + '/withdraw')).status, 200);
  assert.equal((await api(ADMIN, 'POST', path + '/withdraw')).status, 409);
  assert.match((await waiting()).subtitle, /Consent was withdrawn/);
  // A legal reason postpones it, visibly and not for ever.
  assert.equal((await api(ADMIN, 'POST', path + '/hold', { reason: '' })).status, 400);
  assert.equal((await api(ADMIN, 'POST', path + '/hold', { reason: 'Open legal claim' })).status, 200);
  assert.equal((await ref.get()).data().status, 'on_hold'); assert.equal(await waiting(), undefined);
  await ref.update({ eraseAt: past, dueAt: past });

  // 4. The administrator sees what will go, and erases it.
  const f = fields(T.cand, candidateRecord); const uniqueId = f[C.uid]; const apps = f.fldqfXp36f90lZjpj3y.map((x) => x.id); assert.ok(apps.length);
  assert.ok(!uniqueId.includes('--') && !uniqueId.endsWith('-'), uniqueId);
  const extra = { vci: teable.seed(T.vci, { fldUhMjn5z6Qv7M1sLW: uniqueId }), test: teable.seed('tblFDlZVwq3TMGQexU8', { fldzmw7XTuzfbsvSYik: uniqueId }),
    interview: teable.seed('tblLC31YFuMcP3QkbD9', { fldvtiNZsJ4tqDhTSof: uniqueId }), screen: teable.seed('tblVg0qMVui3w8g0Tx7', { fldKowuR97oPlHsjmGN: candidateRecord }) };
  const other = teable.seed('tblFDlZVwq3TMGQexU8', { fldzmw7XTuzfbsvSYik: uniqueId.slice(0, -1) + (uniqueId.endsWith('0') ? '1' : '0') });
  const signed = teable.seed('tbllmGhBCTk0ZJPoKT8', { fldpdL9vOlonl6SNPMa: 'Roles@Example.com' });
  await db.collection('confirmedPlacements').doc(apps[0]).set({ candidate: candidateRecord });
  const before = { cand: teable.table(T.cand).rows.size, apps: teable.table(T.apps).rows.size };
  const detail = (await api(ADMIN, 'GET', path)).body;
  assert.equal(detail.person.email, email); assert.equal(detail.records.Applications, apps.length); assert.equal(detail.records.VCI_Report, 1);
  assert.deepEqual(detail.review, [{ table: 'ROE Inbox', id: signed }]);
  teable.denyDelete = true;
  assert.equal((await api(ADMIN, 'POST', path + '/erase', { confirm: 'ERASE' })).body.error, 'TEABLE_DELETE_DENIED');
  assert.ok(teable.raw(T.cand, candidateRecord)); assert.equal((await waiting()).id, uid, 'a refused deletion stays open');
  teable.denyDelete = false;
  assert.equal((await api(ADMIN, 'POST', path + '/erase', {})).status, 400);
  const erased = await api(ADMIN, 'POST', path + '/erase', { confirm: 'ERASE' });
  assert.equal(erased.status, 200, JSON.stringify(erased.body)); assert.equal(erased.body.outcome, 'erased');
  assert.equal(teable.raw(T.cand, candidateRecord), undefined);
  for (const [t, id] of [[T.vci, extra.vci], ['tblFDlZVwq3TMGQexU8', extra.test], ['tblLC31YFuMcP3QkbD9', extra.interview], ['tblVg0qMVui3w8g0Tx7', extra.screen]]) assert.equal(teable.raw(t, id), undefined, t);
  assert.ok(teable.raw('tblFDlZVwq3TMGQexU8', other), 'nobody else is touched'); assert.ok(teable.raw('tbllmGhBCTk0ZJPoKT8', signed), 'signed documents wait for a person');
  assert.equal(teable.table(T.cand).rows.size, before.cand - 1); assert.equal(teable.table(T.apps).rows.size, before.apps - apps.length);
  assert.equal((await db.collection('confirmedPlacements').doc(apps[0]).get()).exists, false);
  assert.ok(erased.body.trash.some((x) => x.id === candidateRecord)); assert.deepEqual(erased.body.manual, [{ table: 'ROE Inbox', id: signed }]);
  assert.equal((await api(ADMIN, 'POST', path + '/complete', { trashCleared: true, otherRecordsChecked: true })).body.status, 'done');
  const proof = (await ref.get()).data();
  assert.deepEqual([proof.candidateId, proof.candidateRecords, proof.trash, proof.manual], ['', [], [], []]); assert.ok(proof.retention.withdrawnAt && proof.erasedAt);
  const actions = (await db.collection('adminActivityLogs').where('targetRecordId', '==', uid).get()).docs.map((d) => d.data().action);
  for (const a of ['account_deleted', 'retention_consent_withdrawn', 'erasure_postponed', 'recruitment_erasure_incomplete', 'recruitment_records_erased', 'erasure_confirmed_complete']) assert.ok(actions.includes(a), a);
  const events = (await db.collection('securityAuditLogs').where('targetResourceId', '==', uid).get()).docs.map((d) => d.data().eventType);
  assert.ok(events.includes('erasure_authorized'));
});

test('deletion: scores of an unfinished or shared candidate ID are left for a person', async () => {
  const { findRecords } = require('../../src/services/recruitmentErasure');
  const person = { [C.name]: 'Twin', [C.email]: 'twin@example.com', [C.degree]: 'B.Tech', [C.year]: '2026', [C.type]: 'SIST', [C.cycle]: 'B1' };
  const unfinished = teable.seed(T.cand, person);
  const none = await findRecords(db, [unfinished]);
  assert.deepEqual(none.rows.map((x) => x.id), [unfinished]);
  assert.deepEqual(none.manual.map((x) => x.table), ['Score tables, candidate ID']);

  const [first] = [teable.seed(T.cand, { ...person, [C.roll]: '21CS7777' }), teable.seed(T.cand, { ...person, [C.name]: 'Other', [C.email]: 'other.twin@example.com', [C.roll]: '21CS7777' })];
  const score = teable.seed(T.vci, { fldUhMjn5z6Qv7M1sLW: fields(T.cand, first)[C.uid] });
  const shared = await findRecords(db, [first]);
  assert.deepEqual(shared.rows.map((x) => x.id), [first]);
  assert.deepEqual(shared.manual.map((x) => [x.table, x.id]), [['VCI_Report', score]]);
});

test('deletion: refusing retention never blocks it, and a person who returns keeps their records', async () => {
  const { config } = require('../../src/config/env');
  const email = 'web.candidate@example.com'; const { uid } = await admin.auth().getUserByEmail(email);
  const { candidateRecord } = await profileOf(uid);
  teable.denyDelete = true; // a token without delete permission must not trap anyone
  const done = await api(email, 'POST', '/account/deletion', { confirm: 'DELETE', retention: { retain: false } });
  assert.equal(done.status, 200, JSON.stringify(done.body));
  assert.deepEqual([done.body.retention, done.body.keptUntil, done.body.erasurePending], ['declined', null, true]);
  await assert.rejects(admin.auth().getUser(uid));
  teable.denyDelete = false;
  const item = async (id) => (await queue()).deletions.items.find((x) => x.id === id);
  assert.match((await item(uid)).subtitle, /Did not agree to retention/);

  // Back before the erasure: the same record is theirs again, so it is not erased.
  const again = await emulatorUser(email);
  await api(email, 'POST', '/profile/bootstrap', { accountType: 'candidate', fullName: 'Web Candidate' });
  assert.equal((await profileOf(again)).candidateRecord, candidateRecord);
  assert.equal((await api(ADMIN, 'GET', '/admin/account-deletions/' + uid)).body.returned, true);
  const kept = await api(ADMIN, 'POST', '/admin/account-deletions/' + uid + '/erase', { confirm: 'ERASE' });
  assert.equal(kept.body.outcome, 'account_returned'); assert.ok(teable.raw(T.cand, candidateRecord));
  assert.equal(teable.find(T.acc, (f) => Object.values(f).includes(uid)).length, 0, 'the old app row is removed on the retry');

  // An app that does not ask has no consent.
  const silent = await api(email, 'POST', '/account/deletion', { confirm: 'DELETE' });
  assert.equal(silent.body.retention, 'declined'); assert.match((await item(again)).subtitle, /must be erased/);

  // A college leaves: its students are released. Administrators are refused.
  const student = await emulatorUser('student.left@example.com');
  await api('student.left@example.com', 'POST', '/profile/bootstrap', { accountType: 'candidate', fullName: 'Student Left' });
  const college = 'placement.cell@gmail.com'; const cid = (await admin.auth().getUserByEmail(college)).uid;
  await db.collection('userProfiles').doc(student).update({ institutionId: (await profileOf(cid)).institutionId });
  assert.equal((await api(college, 'GET', '/account/deletion')).body.retention, null, 'only people with recruitment records are asked');
  assert.equal((await api(college, 'POST', '/account/deletion', { confirm: 'DELETE' })).body.retention, 'not_offered');
  assert.equal((await profileOf(student)).institutionId, null); assert.equal(await profileOf(cid), undefined);
  assert.equal((await api(ADMIN, 'POST', '/account/deletion', { confirm: 'DELETE' })).status, 403);
  config.accountDeletionEnabled = false; config.retentionApproved = false;
});

test('security: no request left the machine and no forbidden Teable writes happened', () => {
  assert.deepEqual(guard.external, []);
  const vciWrites = teable.writes.filter((w) => w.table === 'VCI_Report');
  assert.ok(vciWrites.every((w) => w.op !== 'update'), 'existing VCI rows are never modified');
  const masterUpdates = teable.writes.filter((w) => w.table === 'Master Candidate Table' && w.op === 'update');
  for (const w of masterUpdates) {
    for (const k of w.keys) assert.ok(![C.roll, C.degree, C.email, C.year, C.type, C.cycle, C.spec].includes(k), 'identity field written: ' + k);
  }
});
