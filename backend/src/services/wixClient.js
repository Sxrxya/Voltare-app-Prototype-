const { config } = require('../config/env');

const WIX_API_BASE = 'https://www.wixapis.com/data/v2';

const cache = require('./cache');
const scope = () => [config.wixSiteId,config.wixCollection];

function wixHeaders() {
  return {
    Authorization: config.wixApiKey,
    'wix-site-id': config.wixSiteId,
    'Content-Type': 'application/json',
  };
}

async function invalidateJobsCache() {
  await cache.invalidate('jobs');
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
  return cache.read('jobs',['all',...scope()],Math.ceil(config.cacheTtlMs/1000),fetchAllJobs,{
    refresh:forceRefresh,valid:value=>Array.isArray(value)&&value.every(row=>row&&typeof row._id==='string')
  });
}
async function fetchAllJobs() {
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
    if(!Array.isArray(body.dataItems))throw Object.assign(new Error('Invalid Wix result.'),{code:'INVALID_RESPONSE'});
    const batch = body.dataItems;
    for (const entry of batch) {
      allItems.push(entry.data || entry);
    }

    const meta = body.pagingMetadata || {};
    if (meta.hasNext && (batch.length===0 || page===maxPages-1)) {
      throw Object.assign(new Error('Incomplete Wix pagination.'),{code:'INVALID_RESPONSE'});
    }
    if (!meta.hasNext) {
      break;
    }

    if (meta.cursors && meta.cursors.next) {
      cursor = meta.cursors.next;
    } else {
      offset += batch.length;
    }
  }

  return allItems;
}

async function getJobItemById(wixRecordId,{forceRefresh=false}={}) {
  return cache.read('jobs',['detail',...scope(),wixRecordId],Math.ceil(config.cacheTtlMs/1000),()=>fetchJobItem(wixRecordId),{
    refresh:forceRefresh,valid:item=>item&&item._id===wixRecordId
  });
}
async function fetchJobItem(wixRecordId) {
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
  await invalidateJobsCache();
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
  await invalidateJobsCache();
  const body = await res.json();
  const item = body.dataItem || body;
  return item.data || item;
}

async function deleteJobItem(id) {
  const url = `${WIX_API_BASE}/items/${encodeURIComponent(id)}?dataCollectionId=${encodeURIComponent(config.wixCollection)}`;
  const res = await fetch(url,{method:'DELETE',headers:wixHeaders(),signal:AbortSignal.timeout(config.wixTimeoutMs)});
  if (!res.ok) throw new Error('Wix delete failed: '+res.status);
  await invalidateJobsCache();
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
