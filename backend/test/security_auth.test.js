const test = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');

const { hasPermission, normalizeRole } = require('../src/services/rbac');
const {
  normalizeTeableDegree,
  mapTeableAccountToAuthUser,
  mapProfilePatchToTeableFields,
} = require('../src/services/accountMapper');
const { buildSecurityEvent } = require('../src/services/auditService');
const {
  createOrReplaceSession,
  verifySession,
  logoutAllDevices,
} = require('../src/services/sessionService');
const { setCollegeApprovalWithAudit } = require('../src/services/adminStore');
const {
  requirePermission,
  requireMfa,
  verifyFirebaseIdToken,
} = require('../src/middleware/auth');
const { config } = require('../src/config/env');
const { createApp } = require('../src/server');

function createMockFirebaseAdmin(initialSessions = {}) {
  const sessions = { ...initialSessions };
  const audits = {};
  const deviceTokens = [
    { id: 'u1_t1', data: () => ({ uid: 'u1' }) },
  ];
  let revokedUsers = [];

  const firestoreMock = () => ({
    collection(name) {
      return {
        doc(id) {
          return {
            id,
            async get() {
              if (name === config.sessionCollection) {
                return {
                  exists: Boolean(sessions[id]),
                  data: () => sessions[id],
                };
              }
              return { exists: false, data: () => null };
            },
            async set(data) {
              if (name === config.auditCollection) audits[id] = data;
              if (name === config.sessionCollection) {
                sessions[id] = { ...(sessions[id] || {}), ...data };
              }
            },
            async delete() {},
          };
        },
        where() {
          return {
            async get() {
              return {
                empty: deviceTokens.length === 0,
                docs: deviceTokens.map((d) => ({ ref: { id: d.id } })),
              };
            },
          };
        },
      };
    },
    async runTransaction(fn) {
      const tx = {
        async get(ref) {
          return ref.get();
        },
        set(ref, data) {
          sessions[ref.id] = { ...(sessions[ref.id] || {}), ...data };
        },
      };
      return fn(tx);
    },
    batch() {
      const ops = [];
      return {
        update(ref, data) {
          ops.push(['update', ref, data]);
        },
        create(ref, data) {
          ops.push(['create', ref, data]);
        },
        delete(ref) {
          ops.push(['delete', ref]);
        },
        async commit() {},
      };
    },
  });
  firestoreMock.FieldValue = {
    serverTimestamp: () => 'SERVER_TS',
  };

  return {
    firestore: firestoreMock,
    auth: () => ({
      async revokeRefreshTokens(uid) {
        revokedUsers.push(uid);
      },
    }),
    _sessions: sessions,
    _audits: audits,
    _revokedUsers: revokedUsers,
  };
}

test('RBAC normalizes roles and enforces deny-by-default permissions', () => {
  assert.equal(normalizeRole('super_admin'), 'superAdmin');
  assert.equal(normalizeRole('admin'), 'superAdmin');
  assert.equal(normalizeRole('college'), 'college');
  assert.equal(normalizeRole('unknown_role'), 'candidate');

  assert.equal(hasPermission('candidate', 'jobs.read'), true);
  assert.equal(hasPermission('candidate', 'colleges.approve'), false);
  assert.equal(hasPermission('candidate', 'applications.update.stage'), false);

  assert.equal(hasPermission('college', 'applications.read.institution'), true);
  assert.equal(hasPermission('college', 'applications.update.stage'), false);
  assert.equal(hasPermission('college', 'colleges.approve'), false);

  assert.equal(hasPermission('recruiter', 'applications.update.stage'), true);
  assert.equal(hasPermission('recruiter', 'colleges.approve'), false);
  assert.equal(hasPermission('recruiter', 'roles.manage'), false);

  assert.equal(hasPermission('superAdmin', 'colleges.approve'), true);
  assert.equal(hasPermission('superAdmin', 'audit.read'), true);
});

test('requirePermission middleware denies unauthorized roles with 403', () => {
  const middleware = requirePermission('colleges.approve');
  let statusCode = 0;
  let body = null;
  const res = {
    status(code) {
      statusCode = code;
      return this;
    },
    json(payload) {
      body = payload;
      return this;
    },
  };

  let nextCalled = false;
  middleware({ user: { role: 'candidate' } }, res, () => {
    nextCalled = true;
  });
  assert.equal(nextCalled, false);
  assert.equal(statusCode, 403);
  assert.equal(body.error, 'FORBIDDEN');

  nextCalled = false;
  middleware({ user: { role: 'superAdmin' } }, res, () => {
    nextCalled = true;
  });
  assert.equal(nextCalled, true);
});

test('requireMfa blocks privileged users without second factor when enabled', () => {
  const prev = config.requireMfaForPrivileged;
  config.requireMfaForPrivileged = true;
  try {
    let statusCode = 0;
    let body = null;
    const res = {
      status(code) {
        statusCode = code;
        return this;
      },
      json(payload) {
        body = payload;
        return this;
      },
    };
    let nextCalled = false;
    requireMfa({ user: { role: 'superAdmin', mfaVerified: false } }, res, () => {
      nextCalled = true;
    });
    assert.equal(nextCalled, false);
    assert.equal(statusCode, 403);
    assert.equal(body.error, 'MFA_REQUIRED');

    nextCalled = false;
    requireMfa({ user: { role: 'superAdmin', mfaVerified: true } }, res, () => {
      nextCalled = true;
    });
    assert.equal(nextCalled, true);
  } finally {
    config.requireMfaForPrivileged = prev;
  }
});

test('verifyFirebaseIdToken fails closed with 503 when Firebase Admin is unavailable', async () => {
  await assert.rejects(
    () => verifyFirebaseIdToken('eyJ.fake.token'),
    (err) => err && err.statusCode === 503 && err.publicCode === 'FIREBASE_ADMIN_UNAVAILABLE'
  );
});

test('single-active-session detects conflicts, replaces on confirmation, and revokes on logout-all', async () => {
  const mockAdmin = createMockFirebaseAdmin();

  const first = await createOrReplaceSession(mockAdmin, {
    uid: 'u1',
    deviceInfo: { deviceId: 'dev-a', label: 'Pixel 8', platform: 'android' },
  });
  assert.equal(first.conflict, false);
  assert.ok(first.sessionId.length >= 32);

  // Different device without forceReplace -> conflict
  const conflict = await createOrReplaceSession(mockAdmin, {
    uid: 'u1',
    deviceInfo: { deviceId: 'dev-b', label: 'Chrome Web', platform: 'web' },
    forceReplace: false,
  });
  assert.equal(conflict.conflict, true);

  // Replace with forceReplace=true -> invalidates old sessionId
  const replaced = await createOrReplaceSession(mockAdmin, {
    uid: 'u1',
    deviceInfo: { deviceId: 'dev-b', label: 'Chrome Web', platform: 'web' },
    forceReplace: true,
  });
  assert.equal(replaced.conflict, false);
  assert.equal(replaced.replaced, true);
  assert.notEqual(replaced.sessionId, first.sessionId);

  const oldCheck = await verifySession(mockAdmin, {
    uid: 'u1',
    sessionId: first.sessionId,
  });
  assert.equal(oldCheck.valid, false);
  assert.equal(oldCheck.reason, 'SESSION_REPLACED');

  const newCheck = await verifySession(mockAdmin, {
    uid: 'u1',
    sessionId: replaced.sessionId,
  });
  assert.equal(newCheck.valid, true);

  await logoutAllDevices(mockAdmin, { uid: 'u1' });
  assert.ok(mockAdmin._revokedUsers.includes('u1'));

  const postLogoutCheck = await verifySession(mockAdmin, {
    uid: 'u1',
    sessionId: replaced.sessionId,
    authTimeSeconds: 1000,
  });
  assert.equal(postLogoutCheck.valid, false);
});

test('audit service strips passwords, OTPs, and raw tokens from metadata', () => {
  const mockAdmin = createMockFirebaseAdmin();
  const event = buildSecurityEvent(mockAdmin, {
    actorUid: 'u1',
    eventType: 'login',
    metadata: {
      password: 'secret-password',
      otp: '123456',
      idToken: 'eyJ...',
      deviceLabel: 'Pixel 8',
    },
  });
  assert.equal(event.metadata.password, undefined);
  assert.equal(event.metadata.otp, undefined);
  assert.equal(event.metadata.idToken, undefined);
  assert.equal(event.metadata.deviceLabel, 'Pixel 8');
});

test('setCollegeApprovalWithAudit handles suspended state cleanly', async () => {
  const mockAdmin = createMockFirebaseAdmin();
  const profileRef = { id: 'col-1' };
  const result = await setCollegeApprovalWithAudit(mockAdmin, {
    adminUserId: 'admin-1',
    targetId: 'col-1',
    profileRef,
    status: 'suspended',
    previousStatus: 'approved',
    reason: 'Policy violation',
  });
  assert.equal(result.statusChanged, true);
});

test('production /health returns minimal payload without leaking internal metadata', async () => {
  const prevEnv = config.nodeEnv;
  config.nodeEnv = 'production';
  const app = createApp();
  const server = http.createServer(app);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  try {
    const port = server.address().port;
    const res = await fetch(`http://127.0.0.1:${port}/health`);
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.deepEqual(body, { status: 'ok' });
  } finally {
    config.nodeEnv = prevEnv;
    await new Promise((resolve) => server.close(resolve));
  }
});

test('accountMapper normalizes and maps Teable degree singleSelect options', () => {
  assert.equal(normalizeTeableDegree('b.tech'), 'B.tech');
  assert.equal(normalizeTeableDegree('BE'), 'B.E');
  assert.equal(normalizeTeableDegree('B.Sc'), 'Bsc');
  assert.equal(normalizeTeableDegree('UnknownDegree'), null);

  const mapped = mapTeableAccountToAuthUser({
    fields: {
      firebase_uid: 'uid-1',
      email: 'c@example.com',
      degree: 'B.tech',
    },
  });
  assert.equal(mapped.degree, 'B.tech');

  const patch = mapProfilePatchToTeableFields({ degree: 'bca' });
  assert.equal(patch.degree, 'BCA');
});
