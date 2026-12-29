const test = require('node:test');
const assert = require('node:assert/strict');
const { POLICY, MODULES, resolveAccess, can, refusal } = require('../src/services/adminAccess');
const { hasPermission } = require('../src/services/rbac');
const { createSchema, hashPassword, samePassword } = require('../src/services/administrators');
const { verifySession } = require('../src/services/sessionService');

const account = { uid: 'u1', email: 'a@voltare-test.in', emailVerified: true };
const access = (level, extra = {}, who = account) => resolveAccess(who, { adminAccess: { level, status: 'active', modules: Object.keys(MODULES), ...extra } });
const refused = (who, route, query = {}) => {
  const [method, path] = route.split(' ');
  return refusal(who, { method, route: { path }, query })?.[0] || null;
};
const routes = () => {
  const found = [];
  const walk = (stack) => stack.forEach((layer) => {
    if (layer.route) for (const path of [layer.route.path].flat()) for (const method of Object.keys(layer.route.methods)) found.push(`${method.toUpperCase()} ${path}`);
    else if (layer.handle?.stack) walk(layer.handle.stack);
  });
  const app = require('../src/server').createApp();
  walk((app._router || app.router).stack);
  return found.filter((route) => route.includes('/admin'));
};

test('every admin route has an access rule and every rule has a route', () => {
  const live = [...new Set(routes())].sort();
  assert.ok(live.length > 45);
  assert.deepEqual(live, Object.keys(POLICY).sort());
});

test('levels: Admin never deletes or manages access, View Only never writes', () => {
  const [full, admin, viewer] = [access('super_admin'), access('admin'), access('view_only')];
  for (const route of Object.keys(POLICY)) {
    const query = { role: 'candidate' };
    assert.equal(refused(full, route, query), null, route);
    const setup = ['GET /admin/session', 'POST /admin/password'].includes(route);
    if (!setup && !route.startsWith('GET ')) assert.ok(refused(viewer, route, query), 'view only: ' + route);
    if (route.startsWith('DELETE ') || /administrators|audit-logs|admin\/activity|account-deletions|account-type|teable/.test(route)) {
      assert.ok(refused(admin, route, query), 'admin: ' + route);
      assert.ok(refused(viewer, route, query), 'view only: ' + route);
    }
  }
  assert.equal(refused(admin, 'PATCH /admin/jobs/:wixRecordId'), null);
  assert.equal(refused(viewer, 'GET /admin/applications'), null);
  assert.equal(refused(viewer, 'GET /admin/users/export', { role: 'candidate' }), 'ACCESS_LEVEL');
  assert.equal(refused(admin, 'GET /admin/unknown'), 'SUPER_ADMIN_REQUIRED');
});

test('modules limit Admin and View Only, and an unfiltered account list is for Super Admins', () => {
  const jobsOnly = access('admin', { modules: ['jobs'] });
  assert.equal(refused(jobsOnly, 'POST /admin/jobs'), null);
  assert.equal(refused(jobsOnly, 'GET /admin/applications'), 'ACCESS_LEVEL');
  assert.equal(refused(jobsOnly, 'GET /admin/users', { role: 'candidate' }), 'ACCESS_LEVEL');
  assert.equal(refused(access('admin'), 'GET /admin/users', {}), 'SUPER_ADMIN_REQUIRED');
  assert.equal(refused(access('view_only', { modules: ['vci'] }), 'GET /admin/users', { role: 'candidate' }), null);
  assert.equal(can(jobsOnly, 'jobs', 'delete'), false);
});

test('the saved record decides: it overrides claims, and setup, deactivation and unknown levels close the portal', () => {
  const claims = { admin: true, role: 'super_admin' };
  assert.equal(resolveAccess({ ...account, claims }, {}).level, 'super_admin');
  assert.equal(resolveAccess({ ...account, claims }, { adminAccess: { level: 'view_only', modules: ['jobs'] } }).level, 'view_only');
  assert.equal(resolveAccess(account, { role: 'admin' }), null);
  assert.equal(access('owner').level, 'view_only');
  assert.equal(refused(access('admin', { status: 'inactive' }), 'GET /admin/session'), 'FORBIDDEN');
  assert.equal(refused(null, 'GET /admin/session'), 'FORBIDDEN');
  const unverified = access('super_admin', {}, { ...account, emailVerified: false });
  assert.equal(refused(unverified, 'GET /admin/administrators'), 'ADMIN_EMAIL_UNVERIFIED');
  assert.equal(refused(access('super_admin', { mustChangePassword: true }), 'GET /admin/administrators'), 'PASSWORD_CHANGE_REQUIRED');
  assert.equal(refused(access('admin', { mustChangePassword: true }), 'POST /admin/password'), null);
  const primary = access('view_only', { primary: true, status: 'inactive', mustChangePassword: true });
  assert.deepEqual([primary.level, primary.active, primary.state], ['super_admin', true, 'active']);
  assert.equal(hasPermission('administrator', 'applications.create.self'), false);
});

test('add-administrator details are validated and unknown fields refused', () => {
  const good = { accessType: 'admin', fullName: 'Asha Rao', designation: 'HR Lead', email: 'Asha@Voltare-Test.in', temporaryPassword: 'Str0ng!Passw0rd', employeeId: 'VLT-001' };
  assert.equal(createSchema.parse(good).email, 'asha@voltare-test.in');
  for (const wrong of [{ accessType: 'owner' }, { fullName: ' ' }, { designation: '' }, { email: 'asha' }, { temporaryPassword: 'password' },
    { temporaryPassword: 'alllowercase1!' }, { employeeId: '' }, { employeeId: '-1' }, { role: 'super_admin' }, { primary: true }, { modules: ['everything'] }]) {
    assert.equal(createSchema.safeParse({ ...good, ...wrong }).success, false, JSON.stringify(wrong));
  }
});

test('the temporary password is kept only as a salted hash', async () => {
  const [a, b] = [await hashPassword('Str0ng!Passw0rd'), await hashPassword('Str0ng!Passw0rd')];
  assert.notEqual(a, b);
  assert.ok(!a.includes('Str0ng'));
  assert.equal(await samePassword('Str0ng!Passw0rd', a), true);
  assert.equal(await samePassword('Str0ng!Passw0rD', a), false);
  assert.equal(await samePassword('x', undefined), false);
});

test('a replaced session stays closed until that device signs in again', async () => {
  const lastLoginAt = '2026-12-28T10:00:00.000Z';
  const at = Date.parse(lastLoginAt) / 1000;
  const firebase = (state) => ({ firestore: () => ({ collection: () => ({ doc: () => ({ get: async () => ({ exists: true, data: () => state }) }) }) }) });
  const check = (authTimeSeconds, extra = {}) => verifySession(firebase({ activeSessionId: 'phone', lastLoginAt, ...extra }), { uid: 'u', sessionId: 'browser', authTimeSeconds });
  assert.equal((await check(at - 3600)).reason, 'SESSION_REPLACED');
  assert.equal((await check(undefined)).reason, 'SESSION_REPLACED');
  assert.equal((await check(at + 60)).valid, true);
  assert.equal((await check(at + 60, { revokedAfterSeconds: at + 120 })).reason, 'SESSION_REVOKED');
});
