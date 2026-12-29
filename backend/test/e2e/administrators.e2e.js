// Administrator accounts, access levels and session recovery, through the real
// Express app and the Auth/Firestore emulators. Its own demo project.
const test = require('node:test');
const assert = require('node:assert/strict');
const { FakeTeable, FakeWix, install, TEABLE } = require('./fakeServices');

const ORIGIN = 'https://voltare-app.web.app';
const PROJECT = 'demo-voltare-admins';
const PRIMARY = 'primary@voltare-e2e.test';
const LEGACY = 'legacy@voltare-e2e.test';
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
  ADMIN_EMAILS: LEGACY, ADMIN_UIDS: '', PRIMARY_ADMIN_EMAIL: PRIMARY, ALLOWED_ORIGINS: ORIGIN,
  REQUIRE_MFA_FOR_PRIVILEGED: 'false', COLLEGE_ALLOWED_DOMAINS: 'ac.in', JOBS_CACHE_TTL_MS: '1',
});
const guard = install({ teable: new FakeTeable(), wix: new FakeWix(), feed: () => new Response('', { status: 503 }) });
const TEMP = 'Temp0rary!Pass';
const OWN = 'MyOwn!Passw0rd9';
let base, server, admin, db;
const uids = {};
const tokens = {};
const sessions = {};
let calls = 0;

/** `ago`: seconds since the person entered their password. */
async function signIn(email, ago = 0) {
  const user = await admin.auth().getUserByEmail(email);
  uids[email] = user.uid;
  const now = Math.floor(Date.now() / 1000);
  const enc = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  tokens[email] = enc({ alg: 'none', typ: 'JWT' }) + '.' + enc({ iss: 'https://securetoken.google.com/' + PROJECT, aud: PROJECT,
    auth_time: now - ago, iat: now, exp: now + 3600, sub: user.uid, user_id: user.uid, email, email_verified: user.emailVerified,
    firebase: { sign_in_provider: 'password', identities: { email: [email] } } }) + '.';
}
async function person(email, { verified = true, profile } = {}) {
  const { uid } = await admin.auth().createUser({ email, password: 'Passw0rd!e2e', emailVerified: verified });
  if (profile) await db.collection('userProfiles').doc(uid).set({ email, status: 'active', accountStatus: 'active', fullName: email.split('@')[0], ...profile });
  await signIn(email);
  return uid;
}
async function api(email, method, path, body, { origin = ORIGIN } = {}) {
  calls += 1;
  const r = await fetch(base + '/api' + path, { method, headers: { authorization: 'Bearer ' + tokens[email], ...(origin ? { origin } : {}),
    'x-forwarded-for': '10.2.' + Math.floor(calls / 90) + '.1', ...(sessions[email] ? { 'x-voltare-session-id': sessions[email] } : {}),
    ...(body ? { 'content-type': 'application/json' } : {}) }, body: body && JSON.stringify(body) });
  const text = await r.text();
  let json; try { json = JSON.parse(text); } catch { json = text; }
  return { status: r.status, body: json, error: json?.error };
}
const profile = async (email) => (await db.collection('userProfiles').doc(uids[email]).get()).data();
const log = async (action) => (await db.collection('adminActivityLogs').where('action', '==', action).get()).docs.map((d) => d.data());
const details = (email, over = {}) => ({ accessType: 'admin', fullName: 'Asha Rao', designation: 'HR Lead', email, temporaryPassword: TEMP,
  employeeId: 'VLT-' + email.split('@')[0], ...over });
// The Auth emulator keeps the password readable; production keeps only a hash.
const passwordWorks = async (email, password) => (await admin.auth().getUser(uids[email])).passwordHash.endsWith('password=' + password);
const nextSecond = () => new Promise((resolve) => setTimeout(resolve, 1100)); // sign-in times are whole seconds
/** Creates an administrator and takes them through both first steps. */
async function administrator(email, over) {
  const made = await api(PRIMARY, 'POST', '/admin/administrators', details(email, over));
  assert.equal(made.status, 201, JSON.stringify(made.body));
  await admin.auth().updateUser(made.body.administrator.id, { emailVerified: true });
  await signIn(email);
  assert.equal((await api(email, 'POST', '/admin/password', { password: OWN })).status, 200);
  await nextSecond(); // tokens from before the change are refused, to the second
  await signIn(email);
  return made.body.administrator.id;
}

test.before(async () => {
  admin = require('firebase-admin');
  const { createApp } = require('../../src/server');
  server = createApp().listen(0); await new Promise((r) => server.once('listening', r));
  base = 'http://127.0.0.1:' + server.address().port;
  db = require('../../src/middleware/auth').getFirebaseAdmin().firestore();
  await person(PRIMARY);
  await person(LEGACY);
  await person('candidate@example.com', { profile: { role: 'candidate' } });
  await person('college@klu.ac.in', { profile: { role: 'college', collegeApprovalStatus: 'approved', institutionId: 'i1', institutionName: 'KLU' } });
  await person('recruiter@example.com', { profile: { role: 'recruiter' } });
});
test.after(async () => { server?.close(); guard.restore(); await Promise.all(admin?.apps.map((a) => a.delete()) || []); });

test('the designated address becomes the primary Super Admin once, by UID', async () => {
  const first = await api(PRIMARY, 'GET', '/admin/session');
  assert.equal(first.status, 200);
  assert.deepEqual([first.body.user.adminAccess.level, first.body.user.adminAccess.primary], ['super_admin', true]);
  assert.equal((await db.doc('adminSettings/primaryAdmin').get()).data().uid, uids[PRIMARY]);
  await api(PRIMARY, 'GET', '/admin/session');
  assert.equal((await log('primary_super_admin_set')).length, 1);
  assert.equal((await log('administrator_signed_in')).length, 1, 'one entry per sign-in');
  assert.equal((await api(LEGACY, 'GET', '/admin/session')).body.user.adminAccess.level, 'super_admin', 'existing administrators keep access');
});

test('an unverified account with the designated address gets nothing', async () => {
  await admin.auth().updateUser(uids[PRIMARY], { email: 'moved@voltare-e2e.test' });
  const impostor = (await admin.auth().createUser({ email: PRIMARY, password: 'Passw0rd!e2e', emailVerified: false })).uid;
  const uid = uids[PRIMARY];
  await signIn(PRIMARY);
  assert.equal((await api(PRIMARY, 'GET', '/admin/session')).status, 403);
  await admin.auth().updateUser(impostor, { emailVerified: true });
  await signIn(PRIMARY);
  assert.equal((await api(PRIMARY, 'GET', '/admin/session')).status, 403, 'the saved UID counts, not the address');
  await admin.auth().deleteUser(impostor);
  await admin.auth().updateUser(uid, { email: PRIMARY, emailVerified: true });
  await nextSecond(); // changing the address ends earlier sign-ins
  await signIn(PRIMARY);
  assert.equal(uids[PRIMARY], uid);
  assert.equal((await api(PRIMARY, 'GET', '/admin/session')).status, 200);
});

test('a new administrator confirms the email and replaces the password before anything opens', async () => {
  const email = 'new@voltare-e2e.test';
  const made = await api(PRIMARY, 'POST', '/admin/administrators', details(email));
  assert.equal(made.status, 201);
  assert.deepEqual([made.body.administrator.state, made.body.administrator.status], ['verify_email', 'active']);
  await signIn(email);
  assert.equal((await api(email, 'GET', '/admin/session')).body.user.adminAccess.state, 'verify_email');
  assert.equal((await api(email, 'GET', '/admin/colleges')).error, 'ADMIN_EMAIL_UNVERIFIED');
  assert.equal((await api(email, 'POST', '/admin/password', { password: OWN })).error, 'ADMIN_EMAIL_UNVERIFIED');
  await admin.auth().updateUser(uids[email], { emailVerified: true });
  await signIn(email);
  assert.equal((await api(email, 'GET', '/admin/colleges')).error, 'PASSWORD_CHANGE_REQUIRED');
  assert.equal((await api(email, 'POST', '/admin/password', { password: TEMP })).error, 'PASSWORD_UNCHANGED');
  assert.equal((await api(email, 'POST', '/admin/password', { password: 'short' })).status, 400);
  assert.equal((await api(email, 'POST', '/admin/password', { password: OWN })).status, 200);
  assert.equal(await passwordWorks(email, TEMP), false);
  assert.equal(await passwordWorks(email, OWN), true);
  await nextSecond();
  await signIn(email);
  assert.equal((await api(email, 'GET', '/admin/colleges')).status, 200);
  const saved = JSON.stringify([await profile(email), await log('administrator_created'), (await db.collection('securityAuditLogs').get()).docs.map((d) => d.data())]);
  assert.ok(!saved.includes(TEMP) && !saved.includes(OWN) && !saved.includes('tempPassword'));
});

test('duplicates, bad details and stale sign-ins are refused', async () => {
  const create = (over) => api(PRIMARY, 'POST', '/admin/administrators', details('dup@voltare-e2e.test', over));
  assert.equal((await create({ email: 'new@voltare-e2e.test' })).error, 'EMAIL_IN_USE');
  assert.equal((await create({ email: 'candidate@example.com' })).error, 'EMAIL_IN_USE');
  assert.equal((await create({ employeeId: 'vlt new' })).error, 'EMPLOYEE_ID_IN_USE');
  assert.equal((await create({ temporaryPassword: 'weakpassword' })).body.field, 'temporaryPassword');
  assert.equal((await create({ modules: [] })).error, 'MODULES_REQUIRED');
  assert.equal((await create({ primary: true })).status, 400);
  await assert.rejects(admin.auth().getUserByEmail('dup@voltare-e2e.test'), 'no sign-in is left behind');
  // The emulator refuses sign-ins from before the account was made; move that back.
  const moved = await fetch(`http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1/projects/${PROJECT}/accounts:update`,
    { method: 'POST', headers: { authorization: 'Bearer owner', 'content-type': 'application/json' }, body: JSON.stringify({ localId: uids[PRIMARY], validSince: '1' }) });
  assert.ok(moved.ok);
  await signIn(PRIMARY, 900);
  assert.equal((await create({})).error, 'REAUTH_REQUIRED');
  assert.equal((await api(PRIMARY, 'GET', '/admin/administrators')).status, 200, 'reading needs no fresh sign-in');
  await signIn(PRIMARY);
  const both = await Promise.all(['race1', 'race2'].map((name) => api(PRIMARY, 'POST', '/admin/administrators', details(name + '@voltare-e2e.test', { employeeId: 'RACE-1' }))));
  assert.deepEqual(both.map((r) => r.status).sort(), [201, 409], 'one employee ID, one administrator');
});

test('Admin adds and edits but cannot delete, manage access or read the logs', async () => {
  const email = 'editor@voltare-e2e.test';
  await administrator(email);
  for (const path of ['/admin/overview', '/admin/action-queue', '/admin/users?role=candidate', '/admin/colleges', '/admin/applications', '/admin/reviews', '/admin/role-mappings']) {
    assert.equal((await api(email, 'GET', path)).status, 200, path);
  }
  const overview = (await api(email, 'GET', '/admin/overview')).body;
  assert.equal(overview.recentActivity.length, 0);
  assert.equal((await api(email, 'GET', '/admin/action-queue')).body.groups.deletions, undefined);
  const candidate = uids['candidate@example.com'];
  assert.equal((await api(email, 'PATCH', `/admin/users/${candidate}/status`, { status: 'inactive' })).status, 200);
  assert.equal((await api(email, 'PATCH', `/admin/users/${candidate}/status`, { status: 'active' })).status, 200);
  assert.ok((await log('account_deactivated')).some((x) => x.actorName && x.actorRole === 'admin' && x.adminUserId === uids[email]));
  assert.equal((await api(email, 'PATCH', `/admin/colleges/${uids['college@klu.ac.in']}/approval`, { status: 'suspended', reason: 'Test' })).status, 200);
  assert.equal((await api(email, 'PATCH', `/admin/colleges/${uids['college@klu.ac.in']}/approval`, { status: 'approved' })).status, 200);
  for (const [method, path, body] of [['DELETE', `/admin/users/${candidate}`], ['DELETE', '/admin/jobs/x'], ['DELETE', '/admin/blogs/x'], ['GET', '/admin/activity'],
    ['GET', '/admin/audit-logs'], ['GET', '/admin/administrators'], ['POST', '/admin/administrators', details('x@voltare-e2e.test')],
    ['PATCH', `/admin/administrators/${uids[email]}`, { accessType: 'super_admin' }], ['PATCH', `/admin/administrators/${uids[PRIMARY]}/status`, { status: 'inactive' }],
    ['GET', '/admin/account-deletions'], ['POST', `/admin/users/${candidate}/account-type`, { to: 'college', reason: 'Test' }]]) {
    const r = await api(email, method, path, body);
    assert.deepEqual([r.status, r.error], [403, 'SUPER_ADMIN_REQUIRED'], method + ' ' + path);
  }
  for (const target of [uids[PRIMARY], uids[LEGACY], uids['new@voltare-e2e.test']]) {
    assert.equal((await api(email, 'PATCH', `/admin/users/${target}/status`, { status: 'inactive' })).status, 403, 'an administrator is not an ordinary account');
  }
  assert.equal((await api(email, 'PATCH', '/profile', { adminAccess: { level: 'super_admin' } })).status, 400);
  assert.equal((await api(email, 'PATCH', '/profile', { fullName: 'Asha R' })).body.user.adminAccess.level, 'admin');
  assert.equal((await api(email, 'GET', '/admin/colleges', undefined, { origin: '' })).error, 'WEB_ORIGIN_REQUIRED');
});

test('View Only reads its modules and changes nothing', async () => {
  const email = 'viewer@voltare-e2e.test';
  await administrator(email, { accessType: 'view_only', modules: ['colleges'] });
  assert.equal((await api(email, 'GET', '/admin/colleges')).status, 200);
  const overview = (await api(email, 'GET', '/admin/overview')).body;
  assert.ok('colleges' in overview.counts && !('candidates' in overview.counts));
  assert.ok(overview.recentRegistrations.every((row) => row.role === 'college'));
  assert.equal((await api(email, 'GET', '/admin/applications')).error, 'ACCESS_LEVEL');
  assert.equal((await api(email, 'GET', '/admin/users?role=candidate')).error, 'ACCESS_LEVEL');
  for (const [method, path, body] of [['PATCH', `/admin/colleges/${uids['college@klu.ac.in']}/approval`, { status: 'suspended', reason: 'x' }],
    ['PUT', '/admin/roster/x', { approve: true }], ['GET', '/admin/users/export?role=college'], ['POST', '/admin/jobs', {}],
    ['PATCH', `/admin/users/${uids['candidate@example.com']}/status`, { status: 'inactive' }]]) {
    assert.equal((await api(email, method, path, body)).status, 403, method + ' ' + path);
  }
  const denied = (await db.collection('securityAuditLogs').where('actorUid', '==', uids[email]).get()).docs.map((d) => d.data());
  assert.ok(denied.some((row) => row.eventType === 'access_denied'));
});

test('changes and deactivation reach an open session at once', async () => {
  const email = 'editor@voltare-e2e.test';
  const id = uids[email];
  const base = { fullName: 'Asha Rao', designation: 'HR Lead', employeeId: 'VLT-editor' };
  const edit = (over) => api(PRIMARY, 'PATCH', `/admin/administrators/${id}`, { ...base, accessType: 'admin', ...over });
  assert.equal((await edit({ modules: ['jobs'] })).status, 200);
  assert.equal((await api(email, 'GET', '/admin/colleges')).error, 'ACCESS_LEVEL');
  assert.equal((await edit({ accessType: 'super_admin' })).status, 200);
  assert.equal((await api(email, 'GET', '/admin/administrators')).status, 200);
  assert.equal((await edit({ accessType: 'view_only', employeeId: 'VLT-900' })).status, 200);
  assert.equal((await api(email, 'GET', '/admin/administrators')).status, 403);
  const [change] = (await log('administrator_access_changed')).filter((x) => x.newStatus === undefined && x.changes.some((c) => c.to === 'Super Admin'));
  assert.deepEqual(change.changes.find((c) => c.label === 'Access type'), { label: 'Access type', from: 'Admin', to: 'Super Admin' });
  assert.equal((await db.doc('adminEmployeeIds/VLTEDITOR').get()).exists, false, 'the old employee ID is free again');
  assert.equal((await api(PRIMARY, 'PATCH', `/admin/administrators/${id}/status`, { status: 'inactive' })).status, 200);
  assert.equal((await api(email, 'GET', '/admin/session')).status, 403);
  assert.equal((await admin.auth().getUser(id)).disabled, true);
  assert.equal((await api(PRIMARY, 'PATCH', `/admin/administrators/${id}/status`, { status: 'active' })).status, 200);
  await nextSecond();
  await signIn(email);
  assert.equal((await api(email, 'GET', '/admin/session')).status, 200);
});

test('a password reset signs the administrator out until they choose a new one', async () => {
  const email = 'new@voltare-e2e.test';
  assert.equal((await api(PRIMARY, 'POST', `/admin/administrators/${uids[email]}/password`, { temporaryPassword: 'An0ther!Temp99' })).status, 200);
  await nextSecond();
  await signIn(email);
  assert.equal(await passwordWorks(email, OWN), false);
  assert.equal((await api(email, 'GET', '/admin/colleges')).error, 'PASSWORD_CHANGE_REQUIRED');
  assert.equal((await log('administrator_password_reset')).length, 1);
});

test('the primary Super Admin and your own access are protected; other Super Admins can be managed', async () => {
  const target = `/admin/administrators/${uids[PRIMARY]}`;
  const demote = { accessType: 'view_only', fullName: 'Primary Admin', designation: 'Owner', employeeId: 'VLT-1' };
  assert.equal((await api(LEGACY, 'PATCH', target, demote)).error, 'PRIMARY_ADMIN_PROTECTED');
  assert.equal((await api(LEGACY, 'PATCH', target + '/status', { status: 'inactive' })).error, 'PRIMARY_ADMIN_PROTECTED');
  assert.equal((await api(LEGACY, 'POST', target + '/password', { temporaryPassword: TEMP })).error, 'PRIMARY_ADMIN_PROTECTED');
  assert.equal((await api(LEGACY, 'DELETE', `/admin/users/${uids[PRIMARY]}`)).status, 403);
  assert.equal((await api(PRIMARY, 'PATCH', target, demote)).status, 403);
  assert.equal((await api(PRIMARY, 'PATCH', target, { ...demote, accessType: 'super_admin' })).body.administrator.designation, 'Owner');
  assert.equal((await api(LEGACY, 'PATCH', `/admin/administrators/${uids[LEGACY]}/status`, { status: 'inactive' })).error, 'OWN_ACCESS_PROTECTED');
  const items = (await api(PRIMARY, 'GET', '/admin/administrators')).body.items;
  assert.deepEqual([items[0].email, items[0].primary], [PRIMARY, true]);
  assert.ok(items.some((x) => x.email === LEGACY) && !items.some((x) => x.email === 'candidate@example.com'));
  assert.ok(!JSON.stringify(items).includes('tempPassword'));
  const legacy = `/admin/administrators/${uids[LEGACY]}`;
  assert.equal((await api(PRIMARY, 'PATCH', legacy, { accessType: 'view_only', fullName: 'Old Admin', designation: 'Support', employeeId: '' })).status, 200);
  assert.equal((await api(LEGACY, 'GET', '/admin/administrators')).status, 403, 'the saved level wins over the environment list');
});

test('candidates, colleges and recruiters never reach administrator pages', async () => {
  for (const email of ['candidate@example.com', 'college@klu.ac.in', 'recruiter@example.com']) {
    for (const [method, path, body] of [['GET', '/admin/session'], ['GET', '/admin/administrators'], ['POST', '/admin/administrators', details('evil@voltare-e2e.test', { accessType: 'super_admin' })],
      ['POST', '/admin/password', { password: OWN }], ['GET', '/admin/users?role=candidate']]) {
      assert.equal((await api(email, method, path, body)).status, 403, email + ' ' + path);
    }
    const me = await api(email, 'GET', '/auth/me');
    assert.equal(me.status, 200); assert.equal(me.body.user.adminAccess, undefined);
  }
});

test('signing in again reopens a browser whose session was replaced by the phone', async () => {
  const email = LEGACY;
  const open = (deviceId) => api(email, 'POST', '/auth/session', { deviceId, platform: deviceId, forceReplace: true });
  await signIn(email);
  const browserToken = tokens[email];
  const browser = (await open('web')).body.sessionId;
  await nextSecond();
  await signIn(email);
  const phoneToken = tokens[email];
  const phone = (await open('android')).body.sessionId;
  tokens[email] = browserToken; sessions[email] = browser;
  assert.equal((await api(email, 'GET', '/admin/session')).error, 'SESSION_REPLACED', 'the replaced browser is closed');
  await nextSecond();
  await signIn(email);
  assert.equal((await api(email, 'GET', '/admin/session')).status, 200, 'a new sign-in opens it, with the old ID still stored');
  sessions[email] = (await open('web')).body.sessionId;
  assert.equal((await api(email, 'GET', '/admin/session')).status, 200);
  tokens[email] = phoneToken; sessions[email] = phone;
  assert.equal((await api(email, 'GET', '/admin/session')).error, 'SESSION_REPLACED', 'and now the phone is the one closed');
});
