const test = require('node:test');
const assert = require('node:assert/strict');
const { rollMatches, completeRoll, sameDegree, degreeFamily } = require('../src/services/applicantMatch');
const { guardedCreate } = require('../src/services/operationGuard');

test('equivalent degree spellings match while real differences do not', () => {
  for (const other of ['B.tech', 'BTECH', 'B-TECH', 'B tech', 'BTK', 'Bachelor of Technology (B.Tech)', 'B.Tech - Information Technology']) {
    assert.ok(sameDegree('B.Tech', other), other);
  }
  assert.ok(sameDegree('B.E', 'Bachelor Of Engineering')); assert.ok(sameDegree('BE', 'B.E - Computer Science'));
  assert.ok(sameDegree('Bsc', 'B.SC(IT)')); assert.ok(sameDegree('B.com', 'B.COM(CA)'));
  assert.ok(!sameDegree('B.Tech', 'B.E')); assert.ok(!sameDegree('BBA', 'MBA')); assert.ok(!sameDegree('B.Tech', undefined));
  assert.equal(degreeFamily('EEE'), null); assert.equal(degreeFamily('CSE'), null); assert.equal(degreeFamily('BEE'), null);
});

test('stored roll shapes from the live table match the full number, real conflicts do not', () => {
  assert.ok(rollMatches('717622104521', '717622104521')); assert.ok(rollMatches('22 csr 104', '22CSR104'));
  assert.ok(rollMatches('4521', '717622104521')); assert.ok(rollMatches('9', '21CS0009')); assert.ok(rollMatches(undefined, '21CS0009'));
  assert.ok(rollMatches('7.17622E+11', '717622104521'));
  assert.ok(!rollMatches('7.17622E+11', '717999104521')); assert.ok(!rollMatches('7.17622E+11', '7176221045'));
  assert.ok(!rollMatches('21CS1234', '99XX0000')); assert.ok(!rollMatches('21CS1234', '1234'));
  assert.ok(!rollMatches('4521', '717622104522')); assert.ok(!rollMatches('4521', '--'));
  assert.equal(completeRoll('7.17622E+11'), ''); assert.equal(completeRoll('4521'), ''); assert.equal(completeRoll(' 21CS1234 '), '21CS1234');
});

test('an unconfirmed create is retried only after its grace period', async () => {
  const docs = new Map();
  const doc = (id) => ({ id, get: async () => ({ exists: docs.has(id), data: () => docs.get(id) }),
    delete: async () => docs.delete(id), set: async (data) => docs.set(id, { ...docs.get(id), ...data }) });
  const db = { collection: () => ({ doc }), runTransaction: async (fn) => fn({ get: (ref) => ref.get(),
    create: (ref, data) => docs.set(ref.id, data), delete: (ref) => docs.delete(ref.id) }) };
  let calls = 0;
  const action = { findExisting: async () => null, create: async () => ({ id: 'rec' + ++calls }), staleAfterMs: 120000 };
  docs.set('k', { startedAt: new Date(Date.now() - 30000).toISOString() });
  await assert.rejects(guardedCreate(db, 'k', action), { publicCode: 'WRITE_PENDING_REVIEW' });
  docs.set('k', { startedAt: new Date(Date.now() - 180000).toISOString() });
  assert.deepEqual(await guardedCreate(db, 'k', action), { id: 'rec1' });
  docs.set('k', { startedAt: new Date(Date.now() - 180000).toISOString(), recordId: 'recGone' });
  await assert.rejects(guardedCreate(db, 'k', action), { publicCode: 'WRITE_PENDING_REVIEW' }, 'a confirmed row is never recreated');
});
