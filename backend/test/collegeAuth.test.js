const test = require('node:test');
const assert = require('node:assert/strict');

const { createApp } = require('../src/server');
const { validateCollegeEmail, emailDomainType } = require('../src/services/collegeEmailPolicy');
const { AWAITING_EMAIL, collegeStatus } = require('../src/services/collegeStatus');

test('a college may register with an institutional or a personal address', () => {
  for (const email of ['tpo@example.ac.in', 'tpo@campus.example.edu', 'principal@college.org', 'college@gmail.com', 'office@outlook.com']) {
    assert.equal(validateCollegeEmail(email).allowed, true, email);
  }
  for (const email of ['', 'not-an-email', 'a@b', 'a b@example.edu', 'a@b@c.edu']) {
    assert.equal(validateCollegeEmail(email).code, 'INVALID_COLLEGE_EMAIL', email);
  }
});

test('the email domain is only a hint for the reviewing administrator', () => {
  const academic = ['ac.in', 'edu'];
  assert.equal(emailDomainType('a@gmail.com', academic), 'personal');
  assert.equal(emailDomainType('a@mail.gmail.com', academic), 'personal');
  assert.equal(emailDomainType('a@x.ac.in', academic), 'academic');
  assert.equal(emailDomainType('a@notac.in', academic), 'other');
});

test('a request waits for the email first and then for the administrator', () => {
  const at = (collegeApprovalStatus, verified) => collegeStatus({ collegeApprovalStatus }, verified);
  assert.equal(at(AWAITING_EMAIL, false), AWAITING_EMAIL);
  assert.equal(at(AWAITING_EMAIL, true), 'pending', 'verifying never approves');
  assert.equal(at('pending', false), AWAITING_EMAIL);
  assert.equal(at(undefined, true), 'pending');
  for (const decided of ['approved', 'rejected', 'suspended', 'needs_info']) {
    assert.equal(at(decided, true), decided); assert.equal(at(decided, false), decided);
  }
});

test('released apps can still check a college address before signing up', async () => {
  const server = createApp().listen(0);
  const ask = (email) => fetch(`http://127.0.0.1:${server.address().port}/api/college/validate-email`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ email }),
  });
  try {
    for (const email of ['placement@gmail.com', 'tpo@example.edu', 'tpo@college.org']) {
      const res = await ask(email);
      assert.equal(res.status, 200); assert.deepEqual(await res.json(), { allowed: true });
    }
    assert.equal((await ask('invalid')).status, 400);
  } finally {
    server.close();
  }
});

test('college profile bootstrap remains protected by Firebase authentication', async () => {
  const app = createApp();
  const server = app.listen(0);
  const { port } = server.address();
  const baseUrl = `http://127.0.0.1:${port}`;

  try {
    const res = await fetch(`${baseUrl}/api/profile/bootstrap`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ accountType: 'college', institutionName: 'Test' }),
    });
    assert.equal(res.status, 401);
  } finally {
    server.close();
  }
});
