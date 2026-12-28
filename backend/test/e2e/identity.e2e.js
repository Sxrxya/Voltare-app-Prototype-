// Candidate sign-up, the candidate ID and VCI, through the real Express app.
// It has its own demo project, so it runs next to journeys.e2e.js.
const test = require('node:test');
const assert = require('node:assert/strict');
const { FakeTeable, FakeWix, install, TEABLE } = require('./fakeServices');

const ORIGIN = 'https://voltare-app.web.app';
const PROJECT = 'demo-voltare-identity';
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
const guard = install({ teable, wix, feed: () => new Response('', { status: 503 }) });
const T = { acc: 'tbljkkKvmd3BdKTuXA0', cand: 'tblbUWLPd10UbY025q0', roles: 'tblbZoYPRJX9a974Ksn', vci: 'tblLTbFYqs8BVfQNwtJ' };
const C = { name: 'fld4fN9oqdDwI0zkRl1', email: 'fldYJcE9XsUcYV5nyJQ', roll: 'fldh0jMSwso4mdpimm8', degree: 'fldRvutafUEBAaPEzaP',
  uid: 'fldw9AAsR5vj14fJJDq', year: 'fldyIOYprlPWL0vcYJV', type: 'fldH3OH8JVWagOFTK8y', cycle: 'fld1Zd9Vh3iLX0r4HRM', dept: 'fldlonW3XmI88nxZJlK' };
const ADMIN = 'admin@voltare-e2e.test';
let base, server, admin, db, role;
const tokens = {};
const uids = {};

function signIn(email, verified = true) {
  const now = Math.floor(Date.now() / 1000);
  const enc = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  tokens[email] = enc({ alg: 'none', typ: 'JWT' }) + '.' + enc({ iss: 'https://securetoken.google.com/' + PROJECT, aud: PROJECT,
    auth_time: now, iat: now, exp: now + 3600, sub: uids[email], user_id: uids[email], email, email_verified: verified,
    firebase: { sign_in_provider: 'google.com', sign_in_second_factor: 'totp', identities: { email: [email] } } }) + '.';
}
async function person(email, { verified = true } = {}) {
  uids[email] = (await admin.auth().createUser({ email, emailVerified: verified })).uid;
  signIn(email, verified);
  return uids[email];
}
async function api(email, method, path, body) {
  const r = await fetch(base + '/api' + path, { method, headers: { authorization: 'Bearer ' + tokens[email], origin: ORIGIN,
    'x-forwarded-for': '10.1.0.' + (Object.keys(tokens).indexOf(email) + 1), ...(body ? { 'content-type': 'application/json' } : {}) }, body: body && JSON.stringify(body) });
  const text = await r.text();
  let json; try { json = JSON.parse(text); } catch { json = text; }
  return { status: r.status, body: json };
}
const profile = async (email) => (await db.collection('userProfiles').doc(uids[email]).get()).data();
const rowsOf = (email) => teable.find(T.cand, (f) => f[C.email] === email).map((r) => teable.view(T.cand, r, 'id'));
const boot = (email, extra = {}) => api(email, 'POST', '/profile/bootstrap', { accountType: 'candidate', ...extra });
const answers = (over = {}) => ({ fullName: 'Asha R', phone: '9876543210', collegeName: 'KL University', degree: 'B.Tech', department: 'CSE',
  graduationYear: 2027, registrationNumber: '2100030042', ...over });
const seedReport = (id, final) => teable.seed(T.vci, { fldUhMjn5z6Qv7M1sLW: id, fldYyXKBZpSMCccD29i: 30, flduxwliRpGPKcKF6qX: final, fldmwvfmVngTuxucnz8: 'Generated' });
const logs = async (action) => (await api(ADMIN, 'GET', '/admin/activity?limit=200')).body.items.filter((x) => x.action === action);

test.before(async () => {
  admin = require('firebase-admin');
  const { createApp } = require('../../src/server');
  server = createApp().listen(0); await new Promise((r) => server.once('listening', r));
  base = 'http://127.0.0.1:' + server.address().port;
  db = require('../../src/middleware/auth').getFirebaseAdmin().firestore();
  await person(ADMIN);
  role = teable.seed(T.roles, { fldnhByP5CIsVJ1Vfoj: 'QA Engineer', fldqNjVnafDdl7xcPUp: 'Acme', fldJpB3GAcNfJxA2KIK: 'ID_QA_1', fldXhx1a5kyySX0vPwF: 'Open' });
});
test.after(async () => { server?.close(); guard.restore(); await Promise.all(admin?.apps.map((a) => a.delete()) || []); });

test('Google sign-in: the answers are required, checked, and give the ID at once', async () => {
  const email = 'google@example.com'; await person(email);
  const first = await boot(email);
  assert.equal(first.body.user.detailsRequired, true); assert.equal(rowsOf(email).length, 0, 'no made-up ID');
  assert.equal((await api(email, 'GET', '/profile')).body.user.detailsRequired, true, 'asked again after a restart');
  assert.equal((await api(email, 'GET', '/vci')).body.status, 'details_required');
  assert.deepEqual((await api(email, 'GET', '/candidate-id')).body, { id: null, review: false, state: 'details_required' });
  assert.equal((await profile(email)).identityReview, undefined, 'recruitment is not bothered with it');
  for (const key of Object.keys(answers())) {
    const bad = await api(email, 'PUT', '/candidate/details', { ...answers(), [key]: undefined });
    assert.equal(bad.status, 400, key); assert.ok(bad.body.message, key);
  }
  assert.equal((await api(email, 'PUT', '/candidate/details', { ...answers(), role: 'super_admin' })).status, 400);

  const saved = await api(email, 'PUT', '/candidate/details', answers());
  assert.equal(saved.status, 200, JSON.stringify(saved.body)); assert.equal(saved.body.user.detailsRequired, false);
  assert.equal(saved.body.user.collegeName, 'KL University');
  const [row] = rowsOf(email);
  assert.match(row.fields[C.uid], /^\d{4}-IND-B[12]-B\.Tech-CSE-0042$/); assert.equal(row.fields[C.roll], '2100030042');
  assert.deepEqual((await api(email, 'GET', '/candidate-id')).body, { id: row.fields[C.uid], review: false, state: 'ready' });
  assert.equal((await api(email, 'GET', '/vci')).body.status, 'pending');
  assert.equal((await api(email, 'POST', '/vci/review')).body.requested, true);
  assert.equal((await boot(email)).body.user.detailsRequired, false);
  assert.equal((await api(email, 'PUT', '/candidate/details', answers({ registrationNumber: '9999' }))).body.error, 'DETAILS_SAVED', 'the ID cannot be changed by its owner');
});

test('email sign-up: the ID waits for the email check and then appears by itself', async () => {
  const email = 'unverified@example.com'; await person(email, { verified: false });
  assert.equal((await boot(email, answers({ registrationNumber: '21CS1111' }))).body.user.detailsRequired, false);
  assert.equal((await api(email, 'GET', '/vci')).body.status, 'verify_email', 'explained instead of an error');
  assert.equal((await api(email, 'GET', '/candidate-id')).body.state, 'verify_email'); assert.equal(rowsOf(email).length, 0);
  await admin.auth().updateUser(uids[email], { emailVerified: true }); signIn(email);
  assert.match((await api(email, 'GET', '/candidate-id')).body.id, /-B\.Tech-CSE-1111$/);
});

test('two people whose answers give the same ID both get their own', async () => {
  const [a, b] = ['same.one@example.com', 'same.two@example.com'];
  for (const [email, roll] of [[a, '19AA7070'], [b, '20BB7070']]) { await person(email); await boot(email, answers({ registrationNumber: roll })); }
  const ids = [a, b].map((email) => rowsOf(email)[0].fields[C.uid]);
  assert.match(ids[0], /-7070$/); assert.notEqual(ids[0], ids[1]); assert.match(ids[1], /-\d{4}$/);
  assert.equal((await api(b, 'GET', '/vci')).body.status, 'pending');
  assert.equal((await profile(b)).registrationNumber, '20BB7070', 'the real number is kept');
});

test('VCI survives an ID change in Teable, and nobody else can read it', async () => {
  const email = 'released@example.com';
  const id = teable.seed(T.cand, { [C.name]: 'Site Person', [C.email]: email, [C.year]: '2026', [C.type]: 'SIST', [C.cycle]: 'B1', [C.degree]: 'B.E', [C.roll]: '21CS6060' });
  const before = '2026-SIST-B1-B.E-NA-6060';
  const report = seedReport(before, 71);
  const uid = await person(email); await boot(email, answers({ registrationNumber: '21CS6060' }));
  assert.equal((await api(email, 'POST', '/vci/review')).status, 200);
  // Recruitment fills in the department while the request is open.
  teable.raw(T.cand, id).fields[C.dept] = 'CSE';
  const after = '2026-SIST-B1-B.E-CSE-6060';
  assert.equal((await api(email, 'GET', '/vci')).body.candidateId, after, 'not locked out');
  const [item] = (await api(ADMIN, 'GET', '/admin/reviews')).body.items.filter((x) => x.uid === uid);
  assert.equal(item.candidateId, after, 'the open request follows');
  const rel = await api(ADMIN, 'PATCH', '/admin/candidates/' + uid + '/vci', { released: true, requestedAt: item.requestedAt });
  assert.equal(rel.status, 200, JSON.stringify(rel.body));
  const vci = (await api(email, 'GET', '/vci')).body;
  assert.equal(vci.status, 'available'); assert.equal(vci.reportId, report); assert.equal(vci.report.final, 71);
  const [entry] = await logs('vci_released');
  assert.equal(entry.targetName, 'Site Person'); assert.ok(entry.facts.some((f) => f.label === 'Candidate ID' && f.value === after));

  // Someone else is given the earlier ID: from then on it proves nothing.
  const thief = 'earlier.id@example.com';
  teable.seed(T.cand, { [C.name]: 'Other', [C.email]: thief, [C.year]: '2026', [C.type]: 'SIST', [C.cycle]: 'B1', [C.degree]: 'B.E', [C.roll]: '22CS6060' });
  await person(thief); await boot(thief, answers({ registrationNumber: '22CS6060' }));
  assert.equal((await api(thief, 'GET', '/vci')).body.report, undefined);
  assert.equal((await api(email, 'GET', '/vci')).body.report, undefined);
});

test('an account from before the new sign-up swaps its made-up number for the real one', async () => {
  const email = 'older@example.com'; const uid = await person(email);
  const id = teable.seed(T.cand, { [C.name]: 'Older', [C.email]: email, [C.year]: '2026', [C.type]: 'IND', [C.cycle]: 'B1', [C.roll]: '9990' });
  const old = '2026-IND-B1-NA-NA-9990';
  await db.collection('userProfiles').doc(uid).set({ role: 'candidate', status: 'active', email, fullName: 'Older', candidateUniqueId: old, candidateRecord: id });
  await db.collection('candidateIdAssignments').doc(uid).set({ uid, inputs: { year: '2026', type: 'IND', cycle: 'B1', degree: '', specialization: '', roll: '9990' }, id: old });
  await db.collection('vciRequests').doc(uid).set({ candidateId: old, requestedAt: new Date().toISOString(), status: 'Pending', type: 'Initial', email });
  assert.equal((await boot(email)).body.user.detailsRequired, true);
  assert.equal((await api(email, 'GET', '/vci')).body.requested, true, 'keeps working meanwhile');
  assert.equal((await api(email, 'PUT', '/candidate/details', answers({ registrationNumber: '21EC3131', department: 'ECE' }))).status, 200);
  const next = '2026-IND-B1-B.Tech-ECE-3131';
  assert.equal(rowsOf(email).length, 1); assert.equal(rowsOf(email)[0].fields[C.uid], next);
  assert.deepEqual((await profile(email)).candidateIdHistory, [old]);
  assert.equal((await db.collection('vciRequests').doc(uid).get()).data().candidateId, next);
});

test('a record that recruitment deleted does not lock its owner out; a changed email still does', async () => {
  const email = 'cleaned@example.com'; await person(email); await boot(email, answers({ registrationNumber: '21ME8181' }));
  const [row] = rowsOf(email); teable.table(T.cand).rows.delete(row.id);
  assert.equal((await api(email, 'GET', '/vci')).body.status, 'pending');
  const [fresh] = rowsOf(email); assert.notEqual(fresh.id, row.id); assert.equal((await profile(email)).candidateRecord, fresh.id);
  teable.raw(T.cand, fresh.id).fields[C.email] = 'someone.else@example.com';
  assert.equal((await api(email, 'GET', '/vci')).body.status, 'id_review');
});

test('admin: approving an ID completes an unfinished record, and refuses one that is taken', async () => {
  const email = 'unfinished@example.com';
  const id = teable.seed(T.cand, { [C.name]: 'No Type', [C.email]: email, [C.year]: '2026', [C.degree]: 'B.E', [C.roll]: '21IT5151' });
  const uid = await person(email); await boot(email, answers({ registrationNumber: '21IT5151' }));
  const waiting = (await api(email, 'GET', '/vci')).body;
  assert.equal(waiting.status, 'id_review'); assert.equal(waiting.reason, 'ID_INCOMPLETE');
  const path = '/admin/identity/' + uid; const parts = { year: '2026', type: 'IND', cycle: 'B1', degree: 'B.Tech', department: 'CSE' };
  assert.equal((await api(ADMIN, 'PUT', path, { ...parts, roll: '2100030042' })).status, 409, 'belongs to the Google person');
  const done = await api(ADMIN, 'PUT', path, { ...parts, department: 'IT', roll: '21IT5151' });
  assert.equal(done.body.candidateId, '2026-IND-B1-B.Tech-IT-5151', JSON.stringify(done.body));
  assert.equal(rowsOf(email)[0].id, id); assert.equal((await api(email, 'GET', '/vci')).body.status, 'pending');
  const [entry] = await logs('candidate_id_verified');
  assert.deepEqual(entry.changes, [{ label: 'Candidate ID', from: '', to: '2026-IND-B1-B.Tech-IT-5151' }]);
  assert.equal((await api(email, 'PUT', path, { ...parts, roll: '21IT5151' })).status, 403);
});

test('admin: the activity log says which job, what changed, and what it means', async () => {
  assert.equal((await api(ADMIN, 'PATCH', '/admin/roles/' + role + '/status', { status: 'Closed' })).status, 200);
  const [closed] = await logs('role_closed');
  const fact = (entry, label) => entry.facts.find((f) => f.label === label)?.value;
  assert.equal(closed.targetName, 'QA Engineer'); assert.equal(fact(closed, 'Job ID'), 'ID_QA_1'); assert.equal(fact(closed, 'Company'), 'Acme');
  assert.deepEqual([closed.previousStatus, closed.newStatus], ['Open', 'Closed']); assert.match(fact(closed, 'Effect'), /no longer apply/);
  assert.equal(closed.actorEmail, ADMIN);
  await api(ADMIN, 'PATCH', '/admin/roles/' + role + '/status', { status: 'Open' });

  const listing = wix.seed({ job_id: 'ID_QA_1', job_title: 'QA Engineer', location: 'Chennai', domain: 'Tech', job_type: 'Full-time', full_jd_display: '<p>Test</p>' });
  assert.equal((await api(ADMIN, 'PATCH', '/admin/jobs/' + listing, { location: 'Hyderabad' })).status, 200);
  const [updated] = await logs('job_updated');
  assert.deepEqual(updated.changes, [{ label: 'Location', from: 'Chennai', to: 'Hyderabad' }]); assert.equal(updated.targetName, 'QA Engineer');
  assert.equal((await api(ADMIN, 'PATCH', '/admin/jobs/' + listing, { isOpen: false })).status, 200);
  const [stopped] = await logs('job_closed');
  assert.deepEqual([stopped.previousStatus, stopped.newStatus], ['Open', 'Closed']);
  assert.equal((await api(ADMIN, 'DELETE', '/admin/jobs/' + listing)).status, 204);
  assert.equal((await logs('job_deleted')).length, 1);
});

test('nothing left the machine', () => assert.deepEqual(guard.external, []));
