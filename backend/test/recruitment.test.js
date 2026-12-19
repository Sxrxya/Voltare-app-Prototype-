const test = require('node:test');
const assert = require('node:assert/strict');
const { createApp } = require('../src/server');
const { mapPrimary, linkIds, verifiedEmail, appField, applicationResponse } = require('../src/services/recruitment');
const { guardedCreate } = require('../src/services/operationGuard');
const { pdf } = require('../src/services/recruitmentFiles');

test('Wix maps by stable Job ID and rejects ambiguous or closed matches', () => {
  const wix = [{ _id: 'w1', job_id: 'JOB-1', job_title: 'Original title' }];
  const role = { id: 'rec1', title: 'Renamed title', company: 'Company', jobId: 'JOB-1', status: 'Open' };
  assert.deepEqual(mapPrimary('w1', wix, [role]), { roleId: 'rec1', status: 'matched', jobId: 'JOB-1' });
  assert.equal(mapPrimary('w1', wix, [{ ...role, jobId: 'JOB-2' }]).status, 'missing');
  assert.equal(mapPrimary('w1', wix, [role, { ...role, id: 'rec2', status: 'Closed' }]).status, 'ambiguous');
  assert.equal(mapPrimary('w1', wix, [{ ...role, status: 'Closed' }]).status, 'ineligible');
  assert.equal(mapPrimary('missing', wix, [role]).status, 'wix_not_found');
});

test('historical lookup requires verified Firebase email and reads the live link shape', () => {
  assert.throws(() => verifiedEmail({ email: 'one@example.com' }), { publicCode: 'EMAIL_VERIFICATION_REQUIRED' });
  assert.equal(verifiedEmail({ emailVerified: true, email: ' One@Example.com ' }), 'one@example.com');
  assert.deepEqual(linkIds({ id: 'recOne', title: 'Label' }), ['recOne']);
  assert.deepEqual(linkIds([{ id: 'recTwo' }, 'recThree']), ['recTwo', 'recThree']);
  const row = { id: 'a1', fields: {
    [appField.stage]: 'Round 2', [appField.round2]: 'Rejected', [appField.websiteSubmission]: 'web1',
  } };
  const view = applicationResponse(row, { id: 'recOne', title: 'Engineer' });
  assert.equal(view.submissionSource, 'fillout_external');
  assert.equal(view.stage, 'Round 2');
  assert.equal(view.applicationStatus, 'Rejected');
});

test('an uncertain Teable create cannot be repeated and can be reconciled on a retry', async () => {
  const docs = new Map();
  const db = {
    collection: () => ({ doc: (id) => ({
      id, get: async () => ({ exists: docs.has(id) }),
      delete: async () => docs.delete(id), set: async (data) => docs.set(id, data),
    }) }),
    runTransaction: async (fn) => fn({ get: (ref) => ref.get(), create: (ref, data) => docs.set(ref.id, data) }),
  };
  let attempts = 0;
  let record;
  const action = {
    findExisting: async () => record,
    create: async () => {
      attempts++;
      throw new Error('network response lost');
    },
  };
  await assert.rejects(guardedCreate(db, 'key', action), /network response lost/);
  await assert.rejects(guardedCreate(db, 'key', action), { publicCode: 'WRITE_PENDING_REVIEW' });
  record = { id: 'recConfirmed' };
  assert.deepEqual(await guardedCreate(db, 'key', action), record);
  assert.equal(attempts, 1);
});

test('native PDF handling checks contents and filenames', () => {
  const sample = Buffer.from('%PDF-1.7\n');
  assert.equal(pdf('resume.pdf', sample).mimeType, 'application/pdf');
  assert.throws(() => pdf('resume.pdf', Buffer.from('incorrect')), { publicCode: 'INVALID_RESUME' });
  assert.throws(() => pdf('../resume.pdf', sample), { publicCode: 'INVALID_RESUME' });
});

test('recruitment reads and admin writes require a Firebase bearer token', async (t) => {
  const server = createApp().listen(0, '127.0.0.1');
  t.after(() => server.close());
  if (!server.listening) await new Promise((resolve) => server.once('listening', resolve));
  const url = 'http://127.0.0.1:' + server.address().port + '/api';
  for (const [method, path] of [
    ['GET', '/application-roles?wixRecordId=w1'],
    ['GET', '/applications'], ['POST', '/applications'], ['GET', '/vci'],
    ['GET', '/admin/applications'], ['PATCH', '/admin/roles/recAbcdef1234/status'],
    ['PATCH', '/admin/candidates/test/vci'], ['GET', '/notifications'],
  ]) {
    const response = await fetch(url + path, { method });
    assert.equal(response.status, 401, method + ' ' + path);
  }
});
