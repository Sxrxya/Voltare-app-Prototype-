const fs = require('fs');
const path = require('path');
const { teableRequest } = require('./teableHttp');

const DEFAULT_CACHE_TTL_MS = 30000;
const tableCache = new Map();

function getCacheEntry(key) {
  const entry = tableCache.get(key);
  if (!entry) return null;
  if (Date.now() > entry.expiresAt) {
    tableCache.delete(key);
    return null;
  }
  return entry.value;
}

function setCacheEntry(key, value, ttlMs = DEFAULT_CACHE_TTL_MS) {
  if (tableCache.size >= 256) tableCache.delete(tableCache.keys().next().value);
  tableCache.set(key, { value, expiresAt: Date.now() + ttlMs });
}

function invalidateTableCache(tableId) {
  for (const key of tableCache.keys()) {
    if (key.startsWith(`${tableId}:`)) {
      tableCache.delete(key);
    }
  }
}

function appendTeableAuditLog({ actor, action, tableId, recordId, detail }) {
  try {
    const logDir = path.resolve(__dirname, '../../../logs');
    fs.mkdirSync(logDir, { recursive: true });
    const entry = {
      timestamp: new Date().toISOString(),
      actorUid: actor?.uid || null,
      actorEmail: actor?.email || null,
      actorRole: actor?.role || null,
      action,
      tableId,
      recordId: recordId || null,
      detail: detail || null,
    };
    fs.appendFileSync(path.join(logDir, 'teable_audit.jsonl'), `${JSON.stringify(entry)}\n`);
  } catch (err) {
    require('../requestErrors').logFailure(err,{},'TEABLE_AUDIT');
  }
}

async function queryRecords(
  tableId,
  {
    take = 100,
    skip = 0,
    filter,
    orderBy,
    search,
    viewId,
    fieldKeyType = 'name',
    forceRefresh = false,
    cacheTtlMs = DEFAULT_CACHE_TTL_MS,
  } = {}
) {
  const params = new URLSearchParams();
  params.set('take', String(take));
  params.set('skip', String(skip));
  params.set('fieldKeyType', fieldKeyType);
  if (viewId) params.set('viewId', viewId);
  if (filter) params.set('filter', typeof filter === 'string' ? filter : JSON.stringify(filter));
  if (orderBy) params.set('orderBy', typeof orderBy === 'string' ? orderBy : JSON.stringify(orderBy));
  if (search) {
    const searchVal = Array.isArray(search) ? JSON.stringify(search) : String(search);
    params.set('search', searchVal);
  }

  const cacheKey = `${tableId}:${params.toString()}`;
  if (!forceRefresh) {
    const cached = getCacheEntry(cacheKey);
    if (cached) return cached;
  }

  const data = await teableRequest(`/table/${encodeURIComponent(tableId)}/record?${params.toString()}`, {
    method: 'GET',
    mode: 'read',
  });
  const records = Array.isArray(data.records) ? data.records : [];
  const result = {
    records,
    offset: data.offset || skip + records.length,
    total: typeof data.total === 'number' ? data.total : undefined,
  };
  if (!filter && !search) setCacheEntry(cacheKey, result, cacheTtlMs);
  return result;
}

async function fetchAllRecords(
  tableId,
  {
    filter,
    orderBy,
    search,
    viewId,
    fieldKeyType = 'name',
    pageSize = 100,
    maxPages = 300,
    forceRefresh = false,
  } = {}
) {
  // Teable rejects take > 100 with HTTP 400 (verified against the live API).
  const take = Math.min(Math.max(1, pageSize), 100);
  const all = [];
  let skip = 0;
  for (let p = 0; ; p++) {
    if (p >= maxPages) {
      throw Object.assign(new Error('Teable result exceeds the page limit.'), { name: 'TeableError', code: 'TOO_MANY_RECORDS' });
    }
    const page = await queryRecords(tableId, {
      take,
      skip,
      filter,
      orderBy,
      search,
      viewId,
      fieldKeyType,
      forceRefresh,
    });
    all.push(...page.records);
    if (page.records.length < take) break;
    skip += page.records.length;
  }
  return all;
}

/**
 * Batched lookup: rows whose field matches any of `values`, using OR filters of
 * `chunk` values per request instead of one request per value. Results are
 * de-duplicated; callers must still apply their own exact comparison when
 * using the case-insensitive `contains` operator.
 */
async function queryAnyOf(tableId, fieldId, values, { operator = 'is', fieldKeyType = 'name', chunk = 20 } = {}) {
  const unique = [...new Set(values.filter((v) => v != null && v !== ''))];
  const groups = [];
  for (let i = 0; i < unique.length; i += chunk) groups.push(unique.slice(i, i + chunk));
  const pages = await Promise.all(groups.map((group) => fetchAllRecords(tableId, {
    filter: { conjunction: 'or', filterSet: group.map((value) => ({ fieldId, operator, value })) },
    fieldKeyType, forceRefresh: true,
  })));
  const byId = new Map();
  for (const row of pages.flat()) byId.set(row.id, row);
  return [...byId.values()];
}

async function getRecord(tableId, recordId, { fieldKeyType = 'name' } = {}) {
  return teableRequest(
    `/table/${encodeURIComponent(tableId)}/record/${encodeURIComponent(recordId)}?fieldKeyType=${encodeURIComponent(fieldKeyType)}`,
    { method: 'GET', mode: 'read' }
  );
}

async function invalidateSharedTableCache(tableId) {
  if(tableId===require('../../config/env').config.teableTableRoles) {
    await require('../cache').invalidate('roles');
  }
}
async function createRecords(
  tableId,
  records,
  { fieldKeyType = 'name', typecast = true, actor = null } = {}
) {
  const body = await teableRequest(`/table/${encodeURIComponent(tableId)}/record`, {
    method: 'POST',
    mode: 'write',
    retries: 0,
    body: {
      fieldKeyType,
      typecast,
      records: records.map((fields) => (fields && fields.fields ? fields : { fields })),
    },
  });
  invalidateTableCache(tableId);
  await invalidateSharedTableCache(tableId);
  const created = Array.isArray(body.records) ? body.records : [];
  appendTeableAuditLog({
    actor,
    action: 'CREATE_RECORDS',
    tableId,
    recordId: created.map((r) => r.id).join(','),
    detail: { count: created.length },
  });
  return created;
}

async function updateRecord(
  tableId,
  recordId,
  fields,
  { fieldKeyType = 'name', typecast = true, actor = null } = {}
) {
  const updated = await teableRequest(
    `/table/${encodeURIComponent(tableId)}/record/${encodeURIComponent(recordId)}`,
    {
      method: 'PATCH',
      mode: 'write',
      body: {
        fieldKeyType,
        typecast,
        record: { fields },
      },
    }
  );
  invalidateTableCache(tableId);
  await invalidateSharedTableCache(tableId);
  appendTeableAuditLog({
    actor,
    action: 'UPDATE_RECORD',
    tableId,
    recordId,
    detail: { updatedKeys: Object.keys(fields || {}) },
  });
  return updated;
}

/** Up to 100 rows in one request: [{ id, fields }]. */
async function updateRecords(tableId, records, { fieldKeyType = 'name', typecast = true, actor = null } = {}) {
  await teableRequest(`/table/${encodeURIComponent(tableId)}/record`, {
    method: 'PATCH', mode: 'write', timeoutMs: 30000, body: { fieldKeyType, typecast, records },
  });
  invalidateTableCache(tableId);
  await invalidateSharedTableCache(tableId);
  appendTeableAuditLog({ actor, action: 'UPDATE_RECORDS', tableId, recordId: records.map(({ id }) => id).join(','),
    detail: { count: records.length, updatedKeys: [...new Set(records.flatMap(({ fields }) => Object.keys(fields)))] } });
}

async function deleteRecord(tableId, recordId, { actor = null } = {}) {
  await teableRequest(`/table/${encodeURIComponent(tableId)}/record/${encodeURIComponent(recordId)}`, {
    method: 'DELETE', mode: 'write',
  });
  invalidateTableCache(tableId);
  await invalidateSharedTableCache(tableId);
  appendTeableAuditLog({ actor, action: 'DELETE_RECORD', tableId, recordId });
}

async function uploadAttachment(
  tableId,
  recordId,
  fieldId,
  { fileName, mimeType, buffer, actor = null }
) {
  const form = new FormData();
  const blob = new Blob([buffer], { type: mimeType || 'application/octet-stream' });
  form.append('file', blob, fileName);

  const result = await teableRequest(
    `/table/${encodeURIComponent(tableId)}/record/${encodeURIComponent(recordId)}/${encodeURIComponent(fieldId)}/uploadAttachment`,
    {
      method: 'POST',
      mode: 'write',
      body: form,
      retries: 0,
      timeoutMs: 20000,
    }
  );
  invalidateTableCache(tableId);
  await invalidateSharedTableCache(tableId);
  appendTeableAuditLog({
    actor,
    action: 'UPLOAD_ATTACHMENT',
    tableId,
    recordId,
    detail: { fieldId, sizeBytes: buffer.length },
  });
  return result;
}

module.exports = {
  deleteRecord,
  queryAnyOf,
  queryRecords,
  fetchAllRecords,
  getRecord,
  createRecords,
  updateRecord,
  updateRecords,
  uploadAttachment,
  invalidateTableCache,
};
