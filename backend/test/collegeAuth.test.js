const test = require('node:test');
const assert = require('node:assert/strict');

const { config } = require('../src/config/env');
const { createApp } = require('../src/server');
const {
  PERSONAL_EMAIL_MESSAGE,
  validateCollegeEmail,
} = require('../src/services/collegeEmailPolicy');

test('college email policy denies by default when allowlist is empty', () => {
  const result = validateCollegeEmail('tpo@example-college.edu', []);
  assert.equal(result.allowed, false);
  assert.equal(result.code, 'COLLEGE_DOMAIN_NOT_ALLOWLISTED');
});

test('college email policy always blocks personal email providers', () => {
  const personalSamples = [
    'college@gmail.com',
    'tpo@yahoo.com',
    'placement@outlook.com',
    'office@hotmail.com',
    'admin@icloud.com',
    'cell@proton.me',
    'mail@sub.gmail.com',
  ];

  for (const email of personalSamples) {
    const result = validateCollegeEmail(email, ['gmail.com', 'yahoo.com', 'example.edu']);
    assert.equal(result.allowed, false, `Expected ${email} to be blocked`);
    assert.equal(result.code, 'PERSONAL_EMAIL_NOT_ALLOWED');
    assert.equal(result.message, PERSONAL_EMAIL_MESSAGE);
  }
});

test('college email policy rejects malformed email addresses', () => {
  for (const email of ['', 'not-an-email', 'a@b', 'a b@example.edu', 'a@b@c.edu']) {
    const result = validateCollegeEmail(email, ['example.edu']);
    assert.equal(result.allowed, false, `Expected ${email} to be invalid`);
    assert.equal(result.code, 'INVALID_COLLEGE_EMAIL');
  }
});

test('college email policy allows configured organisation domains and subdomains', () => {
  const allowed = validateCollegeEmail('tpo@campus.example.edu', ['example.edu']);
  assert.equal(allowed.allowed, true);
  assert.equal(allowed.domain, 'campus.example.edu');

  const exact = validateCollegeEmail('tpo@example.edu', ['example.edu']);
  assert.equal(exact.allowed, true);

  const rejected = validateCollegeEmail('tpo@other.edu', ['example.edu']);
  assert.equal(rejected.allowed, false);
  assert.equal(rejected.code, 'COLLEGE_DOMAIN_NOT_ALLOWLISTED');

  const suffixSpoof = validateCollegeEmail('tpo@notexample.edu', ['example.edu']);
  assert.equal(suffixSpoof.allowed, false);
  assert.equal(suffixSpoof.code, 'COLLEGE_DOMAIN_NOT_ALLOWLISTED');
});

test('POST /api/college/validate-email enforces blocklist and allowlist', async () => {
  const originalAllowlist = config.collegeAllowedDomains;
  const app = createApp();
  const server = app.listen(0);
  const { port } = server.address();
  const baseUrl = `http://127.0.0.1:${port}`;

  try {
    config.collegeAllowedDomains = [];

    const personalRes = await fetch(`${baseUrl}/api/college/validate-email`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: 'placement@gmail.com' }),
    });
    assert.equal(personalRes.status, 403);
    const personalBody = await personalRes.json();
    assert.equal(personalBody.allowed, false);
    assert.equal(personalBody.error, 'PERSONAL_EMAIL_NOT_ALLOWED');
    assert.equal(personalBody.message, PERSONAL_EMAIL_MESSAGE);

    const emptyAllowlistRes = await fetch(`${baseUrl}/api/college/validate-email`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: 'tpo@example.edu' }),
    });
    assert.equal(emptyAllowlistRes.status, 403);
    const emptyBody = await emptyAllowlistRes.json();
    assert.equal(emptyBody.allowed, false);
    assert.equal(emptyBody.error, 'COLLEGE_DOMAIN_NOT_ALLOWLISTED');

    config.collegeAllowedDomains = ['example.edu'];
    const allowedRes = await fetch(`${baseUrl}/api/college/validate-email`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: 'tpo@example.edu' }),
    });
    assert.equal(allowedRes.status, 200);
    const allowedBody = await allowedRes.json();
    assert.equal(allowedBody.allowed, true);

    const invalidRes = await fetch(`${baseUrl}/api/college/validate-email`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: 'invalid' }),
    });
    assert.equal(invalidRes.status, 400);
  } finally {
    config.collegeAllowedDomains = originalAllowlist;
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
