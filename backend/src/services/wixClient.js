const { config } = require('../config/env');

const WIX_API_BASE = 'https://www.wixapis.com/data/v2';

let jobsCache = {
  items: null,
  expiresAt: 0,
};

function wixHeaders() {
  return {
    Authorization: config.wixApiKey,
    'wix-site-id': config.wixSiteId,
    'Content-Type': 'application/json',
  };
}

function invalidateJobsCache() {
  jobsCache = { items: null, expiresAt: 0 };
}

async function getCollectionSchema() {
  const url = `${WIX_API_BASE}/collections/${encodeURIComponent(config.wixCollection)}`;
  const res = await fetch(url, {
    method: 'GET',
    headers: wixHeaders(),
    signal: AbortSignal.timeout(config.wixTimeoutMs),
  });
  if (!res.ok) {
    throw new Error(`Wix schema request failed with status ${res.status}`);
  }
  const data = await res.json();
  const collection = data.collection || data;
  return {
    id: collection.id || config.wixCollection,
    displayName: collection.displayName || config.wixCollection,
    fields: (collection.fields || []).map((f) => ({
      key: f.key,
      displayName: f.displayName,
      type: f.type,
    })),
  };
}

async function queryAllJobs({ forceRefresh = false } = {}) {
  const now = Date.now();
  if (!forceRefresh && jobsCache.items && now < jobsCache.expiresAt) {
    return jobsCache.items;
  }

  const allItems = [];
  let cursor = undefined;
  let offset = 0;
  const pageSize = 100;
  const maxPages = 50; // Safety guard against infinite pagination loops (up to 5,000 jobs)

  for (let page = 0; page < maxPages; page++) {
    const paging = cursor
      ? { limit: pageSize, cursor }
      : { limit: pageSize, offset };

    const res = await fetch(`${WIX_API_BASE}/items/query`, {
      method: 'POST',
      headers: wixHeaders(),
      body: JSON.stringify({
        dataCollectionId: config.wixCollection,
        query: { paging },
      }),
      signal: AbortSignal.timeout(config.wixTimeoutMs),
    });

    if (!res.ok) {
      throw new Error(`Wix items query failed with status ${res.status}`);
    }

    const body = await res.json();
    const batch = Array.isArray(body.dataItems) ? body.dataItems : [];
    for (const entry of batch) {
      allItems.push(entry.data || entry);
    }

    const meta = body.pagingMetadata || {};
    if (!meta.hasNext || batch.length === 0) {
      break;
    }

    if (meta.cursors && meta.cursors.next) {
      cursor = meta.cursors.next;
    } else {
      offset += batch.length;
    }
  }

  jobsCache = {
    items: allItems,
    expiresAt: now + config.cacheTtlMs,
  };
  return allItems;
}

async function getJobItemById(wixRecordId) {
  const url = `${WIX_API_BASE}/items/${encodeURIComponent(wixRecordId)}?dataCollectionId=${encodeURIComponent(config.wixCollection)}`;
  const res = await fetch(url, {
    method: 'GET',
    headers: wixHeaders(),
    signal: AbortSignal.timeout(config.wixTimeoutMs),
  });
  if (!res.ok) {
    throw new Error(`Wix get item failed with status ${res.status}`);
  }
  const body = await res.json();
  const item = body.dataItem || body;
  return item.data || item;
}

async function insertJobItem(fields) {
  const res = await fetch(`${WIX_API_BASE}/items`, {
    method: 'POST',
    headers: wixHeaders(),
    body: JSON.stringify({
      dataCollectionId: config.wixCollection,
      dataItem: { data: fields },
    }),
    signal: AbortSignal.timeout(config.wixTimeoutMs),
  });
  if (!res.ok) {
    throw new Error(`Wix insert item failed with status ${res.status}`);
  }
  invalidateJobsCache();
  const body = await res.json();
  const item = body.dataItem || body;
  return item.data || item;
}

async function updateJobItem(wixRecordId, fields) {
  const url = `${WIX_API_BASE}/items/${encodeURIComponent(wixRecordId)}`;
  const res = await fetch(url, {
    method: 'PUT',
    headers: wixHeaders(),
    body: JSON.stringify({
      dataCollectionId: config.wixCollection,
      dataItem: { id: wixRecordId, data: fields },
    }),
    signal: AbortSignal.timeout(config.wixTimeoutMs),
  });
  if (!res.ok) {
    throw new Error(`Wix update item failed with status ${res.status}`);
  }
  invalidateJobsCache();
  const body = await res.json();
  const item = body.dataItem || body;
  return item.data || item;
}

async function deleteJobItem(id) {
  const url = `${WIX_API_BASE}/items/${encodeURIComponent(id)}?dataCollectionId=${encodeURIComponent(config.wixCollection)}`;
  const res = await fetch(url,{method:'DELETE',headers:wixHeaders(),signal:AbortSignal.timeout(config.wixTimeoutMs)});
  if (!res.ok) throw new Error('Wix delete failed: '+res.status);
  invalidateJobsCache();
}
module.exports = {
  deleteJobItem,
  getCollectionSchema,
  queryAllJobs,
  getJobItemById,
  insertJobItem,
  updateJobItem,
  invalidateJobsCache,
};
