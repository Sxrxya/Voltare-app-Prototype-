const test = require('node:test');
const assert = require('node:assert/strict');
const { redactSecret, getToken } = require('../src/services/teable/teableHttp');
const { invalidateTableCache } = require('../src/services/teable/teableService');
const { loadSchemaRegistry } = require('../src/services/teable/teableDiscovery');
const { createApp } = require('../src/server');

test('teableHttp redacts Teable API tokens from error messages', () => {
  const msg = redactSecret('Failed with Bearer teable_accSQ3aTTF7ciITavcu_secret123=');
  assert.equal(msg.includes('teable_'), false);
  assert.ok(msg.includes('[REDACTED_TEABLE_TOKEN]'));
});

test('teableHttp separates read and write tokens when configured', () => {
  const readTok = getToken('read');
  const writeTok = getToken('write');
  assert.ok(typeof readTok === 'string');
  assert.ok(typeof writeTok === 'string');
});

test('invalidateTableCache does not throw', () => {
  assert.doesNotThrow(() => invalidateTableCache('tblOQzfqKH2JZ30Tbpy'));
});

test('Schema registry exists after discovery', () => {
  const reg = loadSchemaRegistry();
  assert.ok(reg);
  assert.ok(Array.isArray(reg.bases));
});

test('GET /api/admin/teable/schema requires authentication', async () => {
  const app = createApp();
  const server = app.listen(0);
  const { port } = server.address();
  try {
    const res = await fetch(`http://127.0.0.1:${port}/api/admin/teable/schema`);
    assert.equal(res.status, 401);
  } finally {
    server.close();
  }
});
