const test = require('node:test');
const assert = require('node:assert/strict');

process.env.ADMIN_EMAILS = 'admin@example.com';

const { createApp } = require('../src/server');
const {
  requireBrowserOrigin,
  resolveServerRole,
} = require('../src/middleware/auth');
const {
  mapManagedUser,
  setCollegeApprovalWithAudit,
  setAccountStatusWithAudit,
} = require('../src/services/adminStore');

test('only server-authorized identities resolve as administrators', () => {
  assert.equal(
    resolveServerRole({
      uid: 'uid-1',
      email: 'admin@example.com',
      email_verified: true,
    }),
    'superAdmin'
  );
  assert.equal(
    resolveServerRole({
      uid: 'uid-2',
      email: 'admin@example.com',
      email_verified: false,
    }),
    'candidate'
  );
  assert.equal(
    resolveServerRole({
      uid: 'uid-3',
      email: 'user@example.com',
      role: 'super_admin',
    }),
    'superAdmin'
  );
  assert.equal(
    resolveServerRole({
      uid: 'uid-4',
      email: 'user@example.com',
      role: 'candidate',
    }),
    'candidate'
  );
});

test('managed user rows expose auth providers and server-side account status', () => {
  const mapped = mapManagedUser(
    {
      uid: 'uid-1',
      email: 'candidate@example.com',
      displayName: 'Candidate',
      disabled: true,
      providerData: [{ providerId: 'google.com' }, { providerId: 'password' }],
      metadata: { creationTime: '2026-01-02T03:04:05.000Z' },
      customClaims: {},
    },
    {
      role: 'candidate',
      collegeName: 'Example College',
      collegeId: 'college-1',
      department: 'Engineering',
      graduationYear: 2027,
      linkedinUrl: 'https://linkedin.example/candidate',
      companyName: 'Example Company',
      representativeDesignation: 'Coordinator',
      institutionAddress: 'Example Street',
    }
  );

  assert.equal(mapped.role, 'candidate');
  assert.equal(mapped.status, 'inactive');
  assert.deepEqual(mapped.providers, ['google.com', 'password']);
  assert.equal(mapped.collegeName, 'Example College');
  assert.equal(mapped.collegeId, 'college-1');
  assert.equal(mapped.department, 'Engineering');
  assert.equal(mapped.graduationYear, 2027);
  assert.equal(mapped.linkedinUrl, 'https://linkedin.example/candidate');
  assert.equal(mapped.companyName, 'Example Company');
  assert.equal(mapped.designation, 'Coordinator');
  assert.equal(mapped.address, 'Example Street');
  assert.equal(mapped.createdAt, '2026-01-02T03:04:05.000Z');
});

test('college approval and its audit record commit in the same Firestore batch', async () => {
  const events = [];
  const timestamp = { serverTimestamp: true };
  const profileRef = { path: 'userProfiles/college-1' };
  const activityRef = { path: 'adminActivityLogs/new-record' };
  const batch = {
    update(reference, data) {
      events.push(['update', reference, data]);
    },
    create(reference, data) {
      events.push(['create', reference, data]);
    },
    async commit() {
      events.push(['commit']);
    },
  };
  const firestore = () => ({
    collection(name) {
      assert.equal(name, 'adminActivityLogs');
      return { doc: () => activityRef };
    },
    batch: () => batch,
  });
  firestore.FieldValue = { serverTimestamp: () => timestamp };

  await setCollegeApprovalWithAudit(
    { firestore },
    {
      adminUserId: 'admin-1',
      targetId: 'college-1',
      profileRef,
      status: 'approved',
    }
  );

  assert.equal(events.length, 3);
  assert.equal(events[0][0], 'update');
  assert.equal(events[0][1], profileRef);
  assert.equal(events[0][2].collegeApprovalStatus, 'approved');
  assert.equal(events[1][0], 'create');
  assert.equal(events[1][1], activityRef);
  assert.equal(events[1][2].action, 'college_approved');
  assert.equal(events[1][2].result, 'success');
  assert.equal(events[2][0], 'commit');
});

test('account status audit marks cross-service failures as partial', async () => {
  const events = [];
  const timestamp = { serverTimestamp: true };
  const activityRef = {
    async update(data) {
      events.push(['activity-update', data]);
    },
  };
  const profileRef = {
    async set() {
      events.push(['profile-update']);
      throw new Error('Firestore unavailable');
    },
  };
  const firestore = () => ({
    collection(name) {
      if (name === 'adminActivityLogs') {
        return {
          async add(data) {
            events.push(['activity-create', data]);
            return { id: 'activity-1' };
          },
          doc: () => activityRef,
        };
      }
      assert.equal(name, 'userProfiles');
      return { doc: () => profileRef };
    },
  });
  firestore.FieldValue = { serverTimestamp: () => timestamp };
  const firebaseAdmin = {
    firestore,
    auth: () => ({
      async updateUser() {
        events.push(['auth-update']);
      },
    }),
  };

  await assert.rejects(
    setAccountStatusWithAudit(firebaseAdmin, {
      adminUserId: 'admin-1',
      targetId: 'candidate-1',
      role: 'candidate',
      email: 'candidate@example.com',
      status: 'inactive',
    }),
    /Firestore unavailable/
  );

  assert.deepEqual(events.map(([name]) => name), [
    'activity-create',
    'auth-update',
    'profile-update',
    'activity-update',
  ]);
  assert.equal(events[0][1].result, 'pending');
  assert.equal(events[3][1].result, 'partial');
});

test('admin APIs and profile bootstrap reject requests without Firebase auth', async () => {
  const app = createApp();
  const server = app.listen(0);
  const { port } = server.address();
  const baseUrl = `http://127.0.0.1:${port}`;

  try {
    const adminResponse = await fetch(`${baseUrl}/api/admin/overview`, {
      headers: { Origin: 'http://localhost:3000' },
    });
    const profileResponse = await fetch(`${baseUrl}/api/profile/bootstrap`, {
      method: 'POST',
      headers: {
        Origin: 'http://localhost:3000',
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ accountType: 'admin' }),
    });

    assert.equal(adminResponse.status, 401);
    assert.equal(profileResponse.status, 401);
  } finally {
    server.close();
  }
});

test('admin API requires an allowed browser origin', () => {
  const callMiddleware = (origin) => {
    const req = { headers: origin ? { origin } : {} };
    const res = {
      statusCode: 200,
      status(code) {
        this.statusCode = code;
        return this;
      },
      json() {
        return this;
      },
    };
    let continued = false;
    requireBrowserOrigin(req, res, () => {
      continued = true;
    });
    return { continued, statusCode: res.statusCode };
  };

  assert.deepEqual(callMiddleware('http://localhost:3000'), {
    continued: true,
    statusCode: 200,
  });
  assert.deepEqual(callMiddleware(undefined), {
    continued: false,
    statusCode: 403,
  });
});
