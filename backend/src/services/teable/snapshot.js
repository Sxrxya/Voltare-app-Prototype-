const { teableRequest } = require('./teableHttp');

// Whole tables, read once and shared by everyone who needs them: a few columns
// of every row, so that lists and totals never cost one request per person.
const PAGE = 100; // Teable refuses more
const TOGETHER = 4;
const held = new Map();

async function readAll(tableId, fields) {
  const projection = fields.map((id) => `projection[]=${encodeURIComponent(id)}`).join('&');
  const rows = new Map(); // a row added or removed while paging may come twice
  for (let start = 0; ; start += PAGE * TOGETHER) {
    if (start >= 100000) throw Object.assign(new Error('Teable result exceeds the page limit.'), { name: 'TeableError', code: 'TOO_MANY_RECORDS' });
    const pages = await Promise.all(Array.from({ length: TOGETHER }, (_, i) =>
      teableRequest(`/table/${encodeURIComponent(tableId)}/record?fieldKeyType=id&take=${PAGE}&skip=${start + i * PAGE}&${projection}`, { timeoutMs: 20000 })));
    for (const page of pages) for (const row of page.records || []) rows.set(row.id, row);
    if (pages.some((page) => (page.records || []).length < PAGE)) return [...rows.values()];
  }
}

/**
 * Every row of a table. An answer younger than `ttlMs` is reused, and requests
 * that arrive together share one read. With `staleMs`, an older answer is given
 * at once while the next one is read; every answer says when it was read (`at`).
 */
async function snapshot(tableId, fields, { ttlMs = 5 * 60 * 1000, staleMs = 0, fresh = false } = {}) {
  const key = `${tableId}:${fields.join()}`;
  const entry = held.get(key) || {};
  held.set(key, entry);
  const age = entry.value ? Date.now() - entry.value.at : Infinity;
  if (!fresh && age < ttlMs) return entry.value;
  if (entry.pending) return !fresh && age < staleMs ? entry.value : entry.pending;
  entry.pending = readAll(tableId, fields).then((rows) => (entry.value = { rows, at: Date.now() }))
    .finally(() => { entry.pending = null; });
  if (!fresh && age < staleMs) {
    entry.pending.catch((error) => require('../requestErrors').logFailure(error, {}, 'TEABLE_SNAPSHOT'));
    return entry.value;
  }
  return entry.pending;
}
const forget = () => held.clear();

module.exports = { snapshot, readAll, forget };
