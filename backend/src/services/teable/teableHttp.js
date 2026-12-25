const { config } = require('../../config/env');

const DEFAULT_TIMEOUT_MS = 10000;

function getToken(mode = 'read') {
  if (mode === 'write') {
    return config.teableWriteApiToken || config.teableApiToken;
  }
  return config.teableReadApiToken || config.teableApiToken;
}

function redactSecret(text) {
  return String(text || '').replace(/teable_[A-Za-z0-9_+/=-]+/g, '[REDACTED_TEABLE_TOKEN]');
}

async function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

// Teable advertises x-ratelimit-limit: 20. Bounding in-flight requests keeps a
// burst (roster, bulk lookup) from tripping 429s for every other user.
const MAX_IN_FLIGHT = Math.max(1, Number(process.env.TEABLE_MAX_CONCURRENCY) || 4);
let inFlight = 0;
const waiting = [];
async function acquire() {
  if (inFlight < MAX_IN_FLIGHT) { inFlight++; return; }
  await new Promise((resolve) => waiting.push(resolve));
}
function release() {
  const next = waiting.shift();
  if (next) next(); else inFlight--;
}

function retryDelay(res, attempt) {
  const after = Number(res?.headers?.get('retry-after'));
  if (after > 0) return Math.min(after * 1000, 10000);
  const jitter = Math.floor(Math.random() * 250);
  return Math.min(500 * 2 ** attempt, 8000) + jitter;
}

async function teableRequest(
  path,
  {
    method = 'GET',
    mode = method === 'GET' ? 'read' : 'write',
    body,
    headers = {},
    timeoutMs = DEFAULT_TIMEOUT_MS,
    retries = 2,
  } = {}
) {
  const token = getToken(mode);
  if (!token) {
    throw Object.assign(new Error('Teable access is not configured.'), {
      name:'TeableError',code:'TOKEN_MISSING',write:mode==='write'
    });
  }

  const url = `${config.teableBaseUrl}/api${path.startsWith('/') ? path : `/${path}`}`;
  const isFormData = typeof FormData !== 'undefined' && body instanceof FormData;

  const finalHeaders = {
    Authorization: `Bearer ${token}`,
    ...(!isFormData && body !== undefined ? { 'Content-Type': 'application/json' } : {}),
    ...headers,
  };

  // A timed-out POST may still have been applied by Teable, so only idempotent
  // methods retry on timeouts; any method retries a 429/503 (not processed).
  const idempotent = method === 'GET' || method === 'PATCH';
  const rateRetries = Math.max(retries, method === 'GET' ? 4 : 2);
  let lastErr;
  for (let attempt = 0; attempt <= rateRetries; attempt++) {
    let wait = 0;
    await acquire();
    try {
      const res = await fetch(url, {
        method,
        headers: finalHeaders,
        body:
          body === undefined
            ? undefined
            : isFormData
              ? body
              : JSON.stringify(body),
        signal: AbortSignal.timeout(timeoutMs),
      });

      if ((res.status === 429 || res.status === 503) && attempt < rateRetries) {
        await res.body?.cancel().catch(()=>{});
        wait = retryDelay(res, attempt);
      } else if (!res.ok) {
        await res.body?.cancel().catch(()=>{});
        const err = new Error('Teable request rejected.');
        err.status = res.status;
        throw err;
      } else {
        const contentType = res.headers.get('content-type') || '';
        return contentType.includes('application/json') ? await res.json() : await res.text();
      }
    } catch (err) {
      lastErr = err;
      if (!(idempotent && attempt < retries && (err.name === 'TimeoutError' || err.code === 'ECONNRESET'))) {
        throw Object.assign(new Error('Teable request failed.'), {
          name:'TeableError',write:mode==='write',status:err.status,
          code:err.name==='TimeoutError'?'TIMEOUT':err.cause?.code??err.code,
        });
      }
      wait = retryDelay(null, attempt);
    } finally {
      release();
    }
    await sleep(wait);
  }
  throw lastErr;
}

module.exports = {
  teableRequest,
  getToken,
  redactSecret,
};
