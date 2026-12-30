// VCI reports released from Teable, and the Human Resources totals, through the
// real Express app and the Auth/Firestore emulators. Its own demo project.
const test = require('node:test');
const assert = require('node:assert/strict');
const { FakeTeable, FakeWix, install, TEABLE } = require('./fakeServices');

const ORIGIN = 'https://voltare-app.web.app';
const PROJECT = 'demo-voltare-vci';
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
const teable = new FakeTeable();
const guard = install({ teable, wix: new FakeWix(), feed: () => new Response('', { status: 503 }) });
const T = { acc: 'tbljkkKvmd3BdKTuXA0', cand: 'tblbUWLPd10UbY025q0', apps: 'tblOQzfqKH2JZ30Tbpy', roles: 'tblbZoYPRJX9a974Ksn', vci: 'tblLTbFYqs8BVfQNwtJ' };
const ID = 'fldUhMjn5z6Qv7M1sLW', MAIL = 'fld9GgELaSfHQWcYMs9', BOX = 'fld3xkb5oBZiIUkniyf', TEST = 'fldYyXKBZpSMCccD29i';
const SKILLS = 'fldqCYIf5DLDRODeFtx';
const SCORES = ['Professionalism', 'Communication', 'Reasoning', 'Aptitude', 'Leadership', 'Skills', 'Academic', 'Projects', 'Experience', 'Role Fit'];
let base, server, admin, db, release;
const uids = {}, tokens = {};
let calls = 0, turn = 0;

async function signUp(email, { verified = true, role = 'candidate', profile = {} } = {}) {
  const { uid } = await admin.auth().createUser({ email, password: 'Passw0rd!e2e', emailVerified: verified });
  uids[email] = uid;
  await db.collection('userProfiles').doc(uid).set({ email, role, status: 'active', accountStatus: 'active', fullName: email.split('@')[0], ...profile });
  await token(email);
  return uid;
}
async function token(email) {
  const user = await admin.auth().getUser(uids[email]); const now = Math.floor(Date.now() / 1000);
  const enc = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  tokens[email] = enc({ alg: 'none', typ: 'JWT' }) + '.' + enc({ iss: 'https://securetoken.google.com/' + PROJECT, aud: PROJECT, auth_time: now, iat: now, exp: now + 3600,
    sub: user.uid, user_id: user.uid, email, email_verified: user.emailVerified, firebase: { sign_in_provider: 'password', identities: { email: [email] } } }) + '.';
}
async function api(email, method, path, body) {
  calls += 1;
  const r = await fetch(base + '/api' + path, { method, headers: { authorization: 'Bearer ' + tokens[email], origin: ORIGIN, 'x-forwarded-for': '10.3.' + Math.floor(calls / 90) + '.1',
    ...(body ? { 'content-type': 'application/json' } : {}) }, body: body && JSON.stringify(body) });
  const text = await r.text(); let json; try { json = JSON.parse(text); } catch { json = text; }
  return { status: r.status, body: json };
}
const C = { name: 'fld4fN9oqdDwI0zkRl1', email: 'fldYJcE9XsUcYV5nyJQ', roll: 'fldh0jMSwso4mdpimm8', degree: 'fldRvutafUEBAaPEzaP', college: 'fldb5RhYbiWnE06XtKd',
  year: 'fldyIOYprlPWL0vcYJV', type: 'fldH3OH8JVWagOFTK8y', cycle: 'fld1Zd9Vh3iLX0r4HRM', dept: 'fldlonW3XmI88nxZJlK', screener: 'fld9EIuRJYwdWCMik56' };
/** A Master Candidate record; returns its record and Unique ID. */
function master(email, roll, over = {}) {
  const f = { [C.name]: 'Person ' + roll, [C.email]: email, [C.roll]: roll, [C.degree]: 'BTK', [C.college]: 'Sathyabama', [C.year]: '2026', [C.type]: 'SIST', [C.cycle]: 'B1', [C.dept]: 'IT', ...over };
  const record = teable.seed(T.cand, f);
  return { record, id: teable.view(T.cand, teable.raw(T.cand, record), 'id').fields.fldw9AAsR5vj14fJJDq };
}
/** An assessment row; later calls are newer. */
function report(id, over = {}) {
  const names = teable.table(T.vci).byName;
  return teable.seed(T.vci, { [ID]: id, ...Object.fromEntries(SCORES.map((n) => [names.get(n).id, 7])), [TEST]: 30, ...over },
    { createdTime: new Date(Date.UTC(2026, 9, 1) + ++turn * 86400000).toISOString() });
}
const row = (id) => teable.raw(T.vci, id).fields;
const vci = async (email) => (await api(email, 'GET', '/vci')).body;
const notices = async (email) => (await api(email, 'GET', '/notifications')).body.items.filter((n) => n.type === 'VCI_AVAILABLE').length;
const flag = (email) => teable.find(T.acc, (f) => f.fldX7y32q8dr4HPAAfo === uids[email])[0]?.fields.fldiOU0MSQDmCRdSTNO === true;
const { forget } = require('../../src/services/teable/snapshot');
const check = (options) => { forget(); return release.checkTeable(options); };

test.before(async () => {
  admin = require('firebase-admin');
  const { createApp } = require('../../src/server');
  server = createApp().listen(0); await new Promise((r) => server.once('listening', r));
  base = 'http://127.0.0.1:' + server.address().port;
  db = require('../../src/middleware/auth').getFirebaseAdmin().firestore();
  release = require('../../src/services/vciRelease');
  await signUp(PRIMARY, { role: 'admin' });
});
test.after(async () => { server?.close(); guard.restore(); await Promise.all(admin?.apps.map((a) => a.delete()) || []); });

test('emails: filled only for one exact Unique ID, never replaced, and nothing else is written', async () => {
  const good = master('Mail.Good@example.com', 'AA01'), taken = master('taken@example.com', 'AA02'), bad = master('not an email', 'AA03'), none = master('', 'AA04');
  const twin = master('twin.one@example.com', 'AA05'); master('twin.two@example.com', 'AA05');
  const rows = { good: report(good.id), taken: report(taken.id, { [MAIL]: 'someone.else@example.com' }), bad: report(bad.id), none: report(none.id), twin: report(twin.id),
    near: report(good.id.replace('-B1-', '-B2-')), blank: report(''), named: report('Person AA01') };
  const writes = teable.writes.length;
  assert.equal((await check({ emails: true })).emails, 1);
  assert.equal(row(rows.good)[MAIL], 'Mail.Good@example.com');
  assert.equal(row(rows.taken)[MAIL], 'someone.else@example.com', 'a different address is left for a person');
  for (const key of ['bad', 'none', 'twin', 'near', 'blank', 'named']) assert.equal(row(rows[key])[MAIL], undefined, key);
  assert.deepEqual(teable.writes.slice(writes).map((w) => [w.op, w.id, w.keys]), [['update', rows.good, [MAIL]]]);
  assert.equal((await check({ emails: true })).emails, 0, 'nothing left to do');
  // A new report is filled by the next check.
  const next = report(master('later@example.com', 'AA06').id);
  await check({ emails: true }); assert.equal(row(next)[MAIL], 'later@example.com');
});

test('release: ticking the box shows the report, tells the candidate once and answers their request', async () => {
  const email = 'ticked@example.com'; const { id } = master('Ticked@Example.com', 'BB01'); const mine = report(id);
  await signUp(email);
  assert.equal((await vci(email)).status, 'pending', 'not ticked, not shown');
  assert.equal((await api(email, 'POST', '/vci/review')).body.requested, true);
  await check(); assert.equal((await vci(email)).report, undefined);
  row(mine)[BOX] = true;
  assert.equal((await check()).released, 1);
  const seen = await vci(email);
  assert.equal(seen.status, 'available'); assert.equal(seen.reportId, mine); assert.equal(seen.report.final, 72); assert.equal(seen.requestStatus, 'Completed');
  assert.equal(row(mine)[MAIL], 'Ticked@Example.com', 'the email is filled before the release');
  assert.equal(flag(email), true); assert.equal(await notices(email), 1);
  await check(); await Promise.all([1, 2, 3].map(() => vci(email)));
  assert.equal(await notices(email), 1); assert.equal((await check()).released, 0);
  assert.equal((await api(email, 'POST', '/vci/review')).body.error, 'VCI_TOO_EARLY');
  // Opening the tab many times at once, before the regular check, also releases once.
  const other = 'opens.first@example.com'; const second = report(master(other, 'BB02').id, { [BOX]: true });
  await signUp(other); assert.ok((await Promise.all([1, 2, 3, 4].map(() => vci(other)))).every((v) => v.status === 'available'));
  assert.equal((await vci(other)).reportId, second); assert.equal(await notices(other), 1); await check(); assert.equal(await notices(other), 1);
  const logged = await db.collection('adminActivityLogs').where('action', '==', 'vci_released').get();
  assert.equal(logged.docs.filter((d) => d.data().targetRecordId === uids[other]).length, 1);
});

test('release: a ticked report waits for its owner to sign up and verify, without any request', async () => {
  const email = 'comes.later@example.com'; const { id } = master(email, 'CC01'); const mine = report(id, { [BOX]: true });
  const { released, waiting } = await check(); assert.equal(released, 0); assert.ok(waiting >= 1);
  await signUp(email, { verified: false });
  assert.equal((await vci(email)).status, 'verify_email'); assert.equal((await check()).released, 0);
  await admin.auth().updateUser(uids[email], { emailVerified: true }); await token(email);
  assert.equal((await vci(email)).reportId, mine); assert.equal(await notices(email), 1);
});

test('release: a wrong email, a shared ID, missing scores or another person never show a report', async () => {
  const wrong = 'wrong.mail@example.com'; report(master(wrong, 'DD01').id, { [BOX]: true, [MAIL]: 'other@example.com' });
  const twin = 'twin@example.com'; report(master(twin, 'DD02').id, { [BOX]: true }); master('twin.other@example.com', 'DD02');
  const half = 'half@example.com'; const incomplete = report(master(half, 'DD03').id, { [BOX]: true, [SKILLS]: null });
  const high = 'high@example.com'; report(master(high, 'DD04').id, { [BOX]: true, [SKILLS]: 11 });
  for (const email of [wrong, twin, half, high]) { await signUp(email); assert.equal((await vci(email)).report, undefined, email); }
  await check();
  for (const email of [wrong, twin, half, high]) { assert.equal((await vci(email)).report, undefined, email); assert.equal(await notices(email), 0, email); }
  row(incomplete)[SKILLS] = 6; // corrected in Teable
  assert.equal((await vci(half)).status, 'available');
  // Somebody with no record of their own, and the owner of a different report.
  const stranger = 'stranger@example.com'; await signUp(stranger); assert.equal((await vci(stranger)).report, undefined);
});

test('correction: changed scores show at once; a report that became incomplete is kept back', async () => {
  const email = 'corrected@example.com'; const mine = report(master(email, 'EE01').id, { [BOX]: true });
  await signUp(email); assert.equal((await vci(email)).report.scores.Skills, 7);
  row(mine)[SKILLS] = 9; assert.equal((await vci(email)).report.scores.Skills, 9); assert.equal(await notices(email), 1);
  delete row(mine)[SKILLS]; let seen = await vci(email); assert.equal(seen.report, undefined); assert.equal(seen.status, 'unavailable');
  row(mine)[SKILLS] = 8; assert.equal((await vci(email)).report.scores.Skills, 8);
  row(mine)[MAIL] = 'changed@example.com'; assert.equal((await vci(email)).report, undefined);
  row(mine)[MAIL] = email; seen = await vci(email); assert.equal(seen.status, 'available'); assert.equal(await notices(email), 1);
});

test('withdrawal: clearing the box hides the report everywhere; ticking it again brings it back', async () => {
  const email = 'withdrawn@example.com'; const mine = report(master(email, 'FF01').id, { [BOX]: true });
  await signUp(email); assert.equal((await vci(email)).status, 'available'); await check();
  assert.equal((await api(PRIMARY, 'PATCH', '/admin/candidates/' + uids[email] + '/vci', { released: false })).body.error, 'VCI_TEABLE_CONTROLLED');
  row(mine)[BOX] = false;
  assert.equal((await check()).withdrawn, 1);
  const seen = await vci(email); assert.equal(seen.report, undefined); assert.equal(seen.status, 'pending'); assert.equal(flag(email), false);
  assert.ok(teable.raw(T.vci, mine), 'nothing is deleted');
  const listed = (await api(PRIMARY, 'GET', '/admin/vci/reports?status=withdrawn&refresh=true')).body; assert.ok(listed.items.some((r) => r.id === mine));
  await check(); assert.equal((await vci(email)).report, undefined);
  assert.equal((await api(PRIMARY, 'PATCH', '/admin/candidates/' + uids[email] + '/vci', { released: true })).body.error, 'VCI_TEABLE_CONTROLLED');
  row(mine)[BOX] = true; await check(); assert.equal((await vci(email)).reportId, mine); assert.equal(flag(email), true); assert.equal(await notices(email), 2);
  // Withdrawn by the candidate's own visit too, before the regular check.
  row(mine)[BOX] = false; assert.equal((await vci(email)).report, undefined); assert.equal((await check()).withdrawn, 0);
});

test('history: a newer ticked report replaces the older, and withdrawing either is respected', async () => {
  const email = 'twice@example.com'; const { id } = master(email, 'GG01'); const first = report(id, { [BOX]: true, [SKILLS]: 5 });
  await signUp(email); assert.equal((await vci(email)).reportId, first);
  const second = report(id, { [SKILLS]: 9 }); assert.equal((await vci(email)).reportId, first, 'a new row alone changes nothing');
  row(second)[BOX] = true; await check();
  let seen = await vci(email); assert.equal(seen.reportId, second); assert.deepEqual(seen.history.map((h) => [h.reportId, h.report.scores.Skills]), [[first, 5]]);
  row(second)[BOX] = false; await check(); seen = await vci(email); assert.equal(seen.reportId, first); assert.deepEqual(seen.history, []);
  row(second)[BOX] = true; seen = await vci(email); assert.equal(seen.reportId, second); assert.equal(seen.history.length, 1);
  row(first)[BOX] = false; seen = await vci(email); assert.equal(seen.reportId, second); assert.deepEqual(seen.history, []);
  row(second)[BOX] = false; assert.equal((await vci(email)).report, undefined, 'a hidden older report does not come back');
});

test('portal releases from before stay visible with an empty box, until the box is used', async () => {
  const email = 'from.portal@example.com'; const mine = report(master(email, 'HH01').id);
  await signUp(email); await vci(email); await api(email, 'POST', '/vci/review');
  const { ensureTeableAccount } = require('../../src/services/teableClient'); await ensureTeableAccount({ uid: uids[email], email });
  assert.equal((await api(PRIMARY, 'PATCH', '/admin/candidates/' + uids[email] + '/vci', { released: true })).status, 200);
  await check(); assert.equal((await vci(email)).reportId, mine); assert.equal(await notices(email), 1);
  row(mine)[BOX] = true; await check(); assert.equal((await vci(email)).reportId, mine); assert.equal(await notices(email), 1);
  row(mine)[BOX] = false; await check(); assert.equal((await vci(email)).report, undefined);
});

test('admin list: every report has a status, a reason and suggestions that link nothing', async () => {
  const list = async (query, who = PRIMARY) => (await api(who, 'GET', '/admin/vci/reports?' + query)).body;
  const all = await list('status=identity&refresh=true');
  const total = teable.table(T.vci).rows.size; assert.equal(Object.values(all.counts).reduce((a, b) => a + b), total);
  assert.deepEqual(Object.keys(all.counts), ['pending', 'released', 'identity', 'incomplete', 'withdrawn']);
  for (const reason of ['NO_ID', 'NO_CANDIDATE', 'ID_SHARED', 'NO_EMAIL', 'EMAIL_INVALID', 'EMAIL_CONFLICT']) assert.ok(all.reasons[reason] >= 1, reason);
  const near = await list('status=identity&suggested=true'); assert.equal(near.total, 1);
  assert.deepEqual(near.items[0].suggestions.map((s) => [s.name, s.differs]), [['Person AA01', 'cycle']]);
  assert.equal(near.items[0].name, '', 'a suggestion is not an owner');
  const incomplete = await list('status=incomplete'); assert.ok(incomplete.items.every((r) => r.problems[0].startsWith('Missing or invalid')));
  const found = await list('status=released&query=ticked@example'); assert.equal(found.total, 1); assert.equal(found.items[0].overall, 70); assert.equal(found.items[0].final, 72);
  const one = (await api(PRIMARY, 'GET', '/admin/vci/reports/' + found.items[0].id)).body; assert.equal(one.report.scores.Skills, 7);
  const writes = teable.writes.length; await list('status=pending&refresh=true'); assert.equal(teable.writes.length, writes, 'looking changes nothing');
  assert.equal((await api(PRIMARY, 'POST', '/admin/vci/reports/check')).status, 200);
});

test('human resources: totals, screeners, filters and details match Teable', async () => {
  const asha = { id: 'usrAsha', title: 'Same Name', email: 'asha@voltare-e2e.test' }, ravi = { id: 'usrRavi', title: 'Same Name', email: 'ravi@voltare-e2e.test' };
  const [analyst, sales] = ['HR Analyst', 'HR Sales'].map((title) => teable.seed(T.roles, { fldnhByP5CIsVJ1Vfoj: title, fldXhx1a5kyySX0vPwF: 'Open' }));
  const one = master('hr.one@example.com', 'JJ01', { [C.screener]: asha, [C.college]: 'HR College' }).record, two = master('hr.two@example.com', 'JJ02', { [C.screener]: ravi, [C.college]: 'HR College' }).record;
  const three = master('hr.three@example.com', 'JJ03', { [C.college]: 'HR College' }).record;
  const apply = (candidate, role, over) => teable.seed(T.apps, { fldl9TO1q70bMSV2o8k: [candidate], fldTHGnf7WgoimKznDD: [role], fldmHpr4vEqjka98Vpf: '2026-11-10T00:00:00.000Z', ...over });
  const D = 'fld6pZElN5DgoTIWAM6', BY = 'fldjxh8llZT5J5xMmEu', AT = 'fldDY5wDqLXwwWnPPZU';
  apply(one, analyst, { [D]: 'Selected', [BY]: ravi, [AT]: '2026-12-22T20:00:00.000Z', fldGyNBNbOqC7ZIts9c: 'Rejected' });
  apply(one, sales, { [D]: 'Rejected', fldLGesjWSXcVoAvu2b: 'Needs more practice' });
  apply(two, analyst, { [D]: 'BackUp', fldbxlqY2Lc5Zl98VgR: 'HR Sales', [BY]: ravi, [AT]: '2026-12-24T06:00:00.000Z' });
  apply(two, sales, { [BY]: ravi, [AT]: '2026-12-24T06:00:00.000Z' }); // a decision that was cleared again
  apply(three, analyst, {});
  forget();
  const get = async (path) => { const r = await api(PRIMARY, 'GET', '/admin/hr/' + path); assert.equal(r.status, 200, JSON.stringify(r.body)); return r.body; };
  const o = await get('overview?college=HR%20College');
  assert.deepEqual(o.totals, { applications: 5, candidates: 3, completed: 3, pending: 2, selected: 1, rejected: 1, backup: 1, completionRate: 60, screeners: 2 });
  assert.equal(o.unassigned.applications, 1); assert.deepEqual(o.recorded, { decisions: 3, screener: 2, date: 2 });
  assert.equal(o.screeners.length, 2, 'two people with one name stay apart');
  const [a, r] = ['usrAsha', 'usrRavi'].map((id) => o.screeners.find((s) => s.id === id));
  assert.deepEqual([a.applications, a.candidates, a.completed, a.selected, a.rejected, a.screenedByThem], [2, 1, 2, 1, 1, 0]);
  assert.deepEqual([r.applications, r.candidates, r.completed, r.pending, r.backup, r.screenedByThem], [2, 1, 1, 1, 1, 2]);
  assert.deepEqual(o.activity, [{ date: '2026-12-23', selected: 1, rejected: 0, backup: 0 }, { date: '2026-12-24', selected: 0, rejected: 0, backup: 1 }]);
  assert.deepEqual(o.rounds.round1, { selected: 0, rejected: 1 }, 'later rounds are separate from screening');
  const d = await get('applications?screener=usrAsha&sort=role&order=asc');
  assert.deepEqual(d.items.map((i) => [i.role, i.decision, i.screener?.id ?? null, i.screened]), [['HR Analyst', 'selected', 'usrRavi', '2026-12-23'], ['HR Sales', 'rejected', null, '']]);
  assert.equal(d.items[1].applicationRemark, 'Needs more practice'); assert.equal(d.person.email, 'asha@voltare-e2e.test');
  assert.equal((await get('applications?screener=usrRavi&work=screened')).total, 2); assert.equal((await get('applications?screener=unassigned&college=HR%20College')).total, 1);
  assert.equal((await get('applications?screener=usrRavi&state=pending')).total, 1); assert.equal((await get('applications?screener=usrRavi&query=jj02')).total, 2);
  assert.equal((await get('applications?screener=usrAsha&from=2026-12-23&to=2026-12-23&dateBy=screened')).total, 1);
  assert.equal((await api(PRIMARY, 'GET', '/admin/hr/overview?from=yesterday')).status, 400);
});

test('access: only administrators with the module get in, and View Only cannot start a check', async () => {
  const saved = (level, modules) => ({ role: 'admin', profile: { adminAccess: { level, modules, status: 'active', mustChangePassword: false } } });
  await signUp('hr.viewer@voltare-e2e.test', saved('view_only', ['recruiters'])); await signUp('vci.viewer@voltare-e2e.test', saved('view_only', ['vci']));
  await signUp('vci.admin@voltare-e2e.test', saved('admin', ['vci'])); await signUp('college@srm.ac.in', { role: 'college', profile: { collegeApprovalStatus: 'approved' } });
  const paths = ['/admin/hr/overview', '/admin/hr/applications?screener=usrAsha', '/admin/vci/reports'];
  const codes = async (email) => [...await Promise.all(paths.map(async (path) => (await api(email, 'GET', path)).status)), (await api(email, 'POST', '/admin/vci/reports/check')).status];
  assert.deepEqual(await codes('hr.viewer@voltare-e2e.test'), [200, 200, 403, 403]);
  assert.deepEqual(await codes('vci.viewer@voltare-e2e.test'), [403, 403, 200, 403]);
  assert.deepEqual(await codes('vci.admin@voltare-e2e.test'), [403, 403, 200, 200]);
  for (const email of ['ticked@example.com', 'college@srm.ac.in']) assert.deepEqual(await codes(email), [403, 403, 403, 403], email);
});

test('nothing left the machine, and Teable got no writes but emails and account flags', () => {
  assert.deepEqual(guard.external, []);
  const vciWrites = teable.writes.filter((w) => w.table === 'VCI_Report');
  assert.ok(vciWrites.length && vciWrites.every((w) => w.op === 'update' && w.keys.join() === MAIL), JSON.stringify(vciWrites.slice(0, 3)));
});
