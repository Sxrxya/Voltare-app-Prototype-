const test = require('node:test');
const assert = require('node:assert/strict');

const { createApp } = require('../src/server');
const { serializeProfile } = require('../src/routes/profiles');
const { resolveAuthoritativeTokenRole } = require('../src/routes/deviceTokens');
const { setCollegeApprovalWithAudit } = require('../src/services/adminStore');
const {
  buildCollegeApprovalNotification,
  registerDeviceToken,
  removeDeviceToken,
  sendPush,
  tokenDocId,
} = require('../src/services/fcmService');

test('serializeProfile exposes collegeApprovalStatus for pending, approved, and rejected colleges', () => {
  const pending = serializeProfile(
    'col-1',
    'tpo@example.edu',
    { collegeApprovalStatus: 'pending' },
    'college'
  );
  assert.equal(pending.collegeApprovalStatus, 'pending');
  assert.equal(pending.collegeVerified, false);

  const approved = serializeProfile(
    'col-1',
    'tpo@example.edu',
    { collegeApprovalStatus: 'approved' },
    'college'
  );
  assert.equal(approved.collegeApprovalStatus, 'approved');
  assert.equal(approved.collegeVerified, true);

  const rejected = serializeProfile(
    'col-1',
    'tpo@example.edu',
    { collegeApprovalStatus: 'rejected' },
    'college'
  );
  assert.equal(rejected.collegeApprovalStatus, 'rejected');
  assert.equal(rejected.collegeVerified, false);

  const candidate = serializeProfile('cand-1', 'c@gmail.com', {}, 'candidate');
  assert.equal(candidate.collegeApprovalStatus, null);
  assert.equal(candidate.collegeVerified, true);
});

test('setCollegeApprovalWithAudit skips duplicate status transitions to prevent duplicate notifications', async () => {
  let batchCreated = false;
  const firebaseAdmin = {
    firestore: () => ({
      batch: () => {
        batchCreated = true;
        return { update() {}, create() {}, async commit() {} };
      },
      collection: () => ({ doc: () => ({ id: 'evt-1' }) }),
    }),
  };

  const result = await setCollegeApprovalWithAudit(firebaseAdmin, {
    adminUserId: 'admin-1',
    targetId: 'col-1',
    profileRef: {},
    status: 'approved',
    previousStatus: 'approved',
  });

  assert.deepEqual(result, { statusChanged: false, eventId: null });
  assert.equal(batchCreated, false);
});

test('resolveAuthoritativeTokenRole uses server and profile roles only', () => {
  assert.equal(
    resolveAuthoritativeTokenRole({ user: { role: 'superAdmin' } }, { role: 'candidate' }),
    'super_admin'
  );
  assert.equal(
    resolveAuthoritativeTokenRole({ user: { role: 'candidate' } }, { role: 'college' }),
    'college'
  );
  assert.equal(
    resolveAuthoritativeTokenRole({ user: { role: 'candidate' } }, null),
    'candidate'
  );
});

test('buildCollegeApprovalNotification uses required approval title and message', () => {
  const approved = buildCollegeApprovalNotification('approved');
  assert.equal(approved.title, 'College Registration Approved');
  assert.equal(
    approved.body,
    'Your college registration has been approved. You can now access the Voltare College dashboard.'
  );
  assert.deepEqual(approved.data, {
    type: 'COLLEGE_APPROVED',
    route: '/college',
    audience: 'college',
  });

  const rejected = buildCollegeApprovalNotification('rejected');
  assert.equal(rejected.data.type, 'COLLEGE_REJECTED');
  assert.equal(rejected.data.route, '/college');
  assert.equal(rejected.data.audience, 'college');

  const all = ['approved', 'rejected', 'suspended', 'needs_info', 'pending'].map(buildCollegeApprovalNotification);
  assert.equal(new Set(all.map((message) => message.title)).size, 5, 'every decision reads differently');
  assert.equal(new Set(all.map((message) => message.data.type)).size, 5);
});

test('registerDeviceToken, removeDeviceToken ownership check, and multicast college send work', async () => {
  const store = new Map();
  let multicastPayload = null;
  const makeRef = (id) => ({
    id,
    async get() {
      return { exists: store.has(id), data: () => store.get(id) };
    },
    async set(data) {
      store.set(id, data);
    },
    async delete() {
      store.delete(id);
    },
  });

  const firestore = () => ({
    collection() {
      return {
        doc: (id) => makeRef(id),
        where(field, _op, value) {
          const filters = [[field, value]];
          const query = {
            where(nextField, _nextOp, nextValue) {
              filters.push([nextField, nextValue]);
              return query;
            },
            async get() {
              const docs = [];
              for (const [id, data] of store.entries()) {
                if (filters.every(([k, v]) => data[k] === v)) {
                  docs.push({ id, ref: makeRef(id), data: () => data });
                }
              }
              return { docs };
            },
          };
          return query;
        },
      };
    },
  });
  firestore.FieldValue = { serverTimestamp: () => 'ts' };

  const firebaseAdmin = {
    firestore,
    messaging: () => ({
      async sendEachForMulticast(payload) {
        multicastPayload = payload;
        return {
          successCount: 1,
          failureCount: 1,
          responses: [
            { success: true },
            {
              success: false,
              error: { code: 'messaging/registration-token-not-registered' },
            },
          ],
        };
      },
    }),
  };

  await registerDeviceToken(firebaseAdmin, {
    uid: 'col-1',
    role: 'college',
    token: 'college-token-device-1',
    platform: 'android',
  });
  await registerDeviceToken(firebaseAdmin, {
    uid: 'col-1',
    role: 'college',
    token: 'college-token-device-2',
    platform: 'web',
  });
  await registerDeviceToken(firebaseAdmin, {
    uid: 'cand-1',
    role: 'candidate',
    token: 'candidate-token-1',
    platform: 'android',
  });

  // Candidate cannot remove college's device token
  const unauthorizedDelete = await removeDeviceToken(firebaseAdmin, {
    uid: 'cand-1',
    token: 'college-token-device-1',
  });
  assert.equal(unauthorizedDelete, false);
  assert.equal(store.has(tokenDocId('college-token-device-1')), true);

  // Send reaches both college devices ONLY, never the candidate token
  const sendResult = await sendPush(firebaseAdmin, {
    uid: 'col-1', title: 'College Registration Approved', body: 'Text', data: { eventId: 'evt-42' },
  });
  assert.deepEqual(sendResult, { sent: 1, failed: 1 });
  assert.deepEqual(
    multicastPayload.tokens.sort(),
    ['college-token-device-1', 'college-token-device-2'].sort()
  );
  assert.equal(multicastPayload.notification.title, 'College Registration Approved');
  assert.equal(multicastPayload.data.eventId, 'evt-42');

  // Stale unregistered token was cleaned up automatically
  assert.equal(store.has(tokenDocId('college-token-device-2')), false);
  assert.equal(store.has(tokenDocId('college-token-device-1')), true);
  assert.equal(store.has(tokenDocId('candidate-token-1')), true);

  // Owner can remove their own token on logout
  const ownerDelete = await removeDeviceToken(firebaseAdmin, {
    uid: 'col-1',
    token: 'college-token-device-1',
  });
  assert.equal(ownerDelete, true);
  assert.equal(store.has(tokenDocId('college-token-device-1')), false);
});

test('device-tokens endpoints require Firebase authentication', async () => {
  const app = createApp();
  const server = app.listen(0);
  const { port } = server.address();
  const baseUrl = `http://127.0.0.1:${port}`;

  try {
    const putRes = await fetch(`${baseUrl}/api/device-tokens`, {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ token: 'abcdefghijklmno', platform: 'android' }),
    });
    const delRes = await fetch(`${baseUrl}/api/device-tokens`, {
      method: 'DELETE',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ token: 'abcdefghijklmno' }),
    });

    assert.equal(putRes.status, 401);
    assert.equal(delRes.status, 401);
  } finally {
    server.close();
  }
});
