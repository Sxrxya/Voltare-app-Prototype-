const {createHash, randomUUID} = require('node:crypto');
const {config} = require('../config/env');

// Cache contents are public recruitment data. Authentication and permanent
// application receipts never enter this service.
function createCache({remote, now = Date.now, maxEntries = 128, log = () => {}} = {}) {
  const memory = new Map(), flights = new Map(), generations = new Map();
  let memoryBytes=0;
  const stats = {hit:0, miss:0, source:0, error:0};
  const keyFor = (group, params) => createHash('sha256').update(JSON.stringify(params)).digest('hex');
  function clear(group) {
    generations.set(group, randomUUID());
    for (const [key, entry] of memory) if (entry.group === group) {memoryBytes-=entry.bytes;memory.delete(key);}
  }
  async function read(group, params, ttl, source, {refresh=false, valid=()=>true} = {}) {
    const generation = generations.get(group);
    const identity = group + ':' + keyFor(group, params);
    const flightKey = identity + ':' + generation + ':' + refresh;
    if (flights.has(flightKey)) return structuredClone(await flights.get(flightKey));
    const work = (async () => {
      const versionKey = `${config.cachePrefix}:${group}:generation`;
      const versionResult = remote ? await (remote.generation ? remote.generation(versionKey) : remote.get(versionKey)) : {ok:false};
      const shared = versionResult.ok;
      const version = versionResult.value || 'initial';
      const key = `${config.cachePrefix}:${group}:${version}:${keyFor(group, params)}`;
      if (!refresh) {
        if (shared) {
          const entry = await remote.get(key);
          if (entry.ok && entry.value != null) {
            try {
              const parsed = JSON.parse(entry.value);
              if (valid(parsed)) { stats.hit++; log('hit', group); return parsed; }
            } catch { stats.error++; }
          }
        } else {
          const entry = memory.get(identity);
          if (entry && entry.expires > now()) { stats.hit++; log('hit',group); return entry.value; }
        }
      }
      stats.miss++; stats.source++; log('miss',group);
      const value = await source();
      if (!valid(value)) throw Object.assign(new Error('Invalid cache source response.'),{code:'INVALID_RESPONSE'});
      if (generations.get(group) === generation) {
        const json = JSON.stringify(value);
        // Limit individual entries, as well as the number of local entries.
        if (Buffer.byteLength(json) <= 2 * 1024 * 1024) {
          if (shared) await remote.set(key, json, ttl);
          const bytes=Buffer.byteLength(json);
          const old=memory.get(identity);
          if(old){memoryBytes-=old.bytes;memory.delete(identity);}
          while(memory.size && (memory.size>=maxEntries || memoryBytes+bytes>8*1024*1024)){
            const oldest=memory.keys().next().value;
            memoryBytes-=memory.get(oldest).bytes;memory.delete(oldest);
          }
          memory.set(identity,{group,value:JSON.parse(json),bytes,expires:now()+ttl*1000});
          memoryBytes+=bytes;
        }
      }
      return value;
    })();
    flights.set(flightKey,work);
    try { return structuredClone(await work); }
    finally { if (flights.get(flightKey)===work) flights.delete(flightKey); }
  }
  async function invalidate(group) {
    clear(group);
    if (remote) await remote.invalidate(`${config.cachePrefix}:${group}:generation`);
  }
  return {read,invalidate,stats};
}
const redis = require('./redis');
const cache = createCache({remote:redis,log:(event,group)=>{
  if(config.cacheLog) console.info(JSON.stringify({event:'cache_'+event,group}));
}});
module.exports = {...cache,createCache};
