const test = require('node:test');
const assert = require('node:assert/strict');
const {
  mapTeableAccountToAuthUser,
  mapProfilePatchToTeableFields,
} = require('../src/services/accountMapper');
const { createApp } = require('../src/server');

test('mapTeableAccountToAuthUser maps Teable record including attachments and VCI flag', () => {
  const user = mapTeableAccountToAuthUser(
    {
      id: 'rec123',
      fields: {
        firebase_uid: 'uid_abc',
        email: 'rahul@example.com',
        role: 'candidate',
        full_name: 'Rahul Sharma',
        phone: '+91 98401 23456',
        college_name: "St. Xavier's",
        department: 'CSE',
        graduation_year: 2026,
        linkedin_url: 'https://linkedin.com/in/rahul',
        skills: 'Flutter, Dart',
        has_completed_vci: false,
        profile_pic: [{ id: 'att1', name: 'avatar.jpg', presignedUrl: 'https://cdn.teable.ai/avatar.jpg' }],
        resume: [{ id: 'att2', name: 'rahul_cv.pdf', presignedUrl: 'https://cdn.teable.ai/rahul_cv.pdf' }],
      },
    },
    { uid: 'uid_abc', email: 'rahul@example.com', role: 'candidate' }
  );
  assert.equal(user.id, 'uid_abc');
  assert.equal(user.fullName, 'Rahul Sharma');
  assert.equal(user.profilePicUrl, 'https://cdn.teable.ai/avatar.jpg');
  assert.equal(user.resumeId, 'att2');
  assert.equal(user.resumeName, 'rahul_cv.pdf');
  assert.equal(user.hasCompletedVci, false);
});

test('mapProfilePatchToTeableFields ignores role and hasCompletedVci', () => {
  const fields = mapProfilePatchToTeableFields({
    fullName: 'Rahul S.',
    phone: '9999999999',
    role: 'superAdmin',
    hasCompletedVci: true,
    skills: 'Node.js, Flutter',
  });
  assert.equal(fields.full_name, 'Rahul S.');
  assert.equal(fields.role, undefined);
  assert.equal(fields.has_completed_vci, undefined);
});

test('Profile and resume endpoints require Firebase auth', async () => {
  const app = createApp();
  const server = app.listen(0);
  const { port } = server.address();
  try {
    const getRes = await fetch(`http://127.0.0.1:${port}/api/profile`);
    assert.equal(getRes.status, 401);

    const patchRes = await fetch(`http://127.0.0.1:${port}/api/profile`, {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ fullName: 'Test' }),
    });
    assert.equal(patchRes.status, 401);

    const avatarRes = await fetch(`http://127.0.0.1:${port}/api/profile/avatar`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: '{}',
    });
    assert.equal(avatarRes.status, 401);
  } finally {
    server.close();
  }
});
