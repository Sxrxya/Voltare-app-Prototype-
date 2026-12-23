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

  let lastErr;
  for (let attempt = 0; attempt <= retries; attempt++) {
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

      if ((res.status === 429 || res.status === 503) && attempt < retries) {
        const retryAfter = Number(res.headers.get('retry-after') || 0);
        await sleep(retryAfter > 0 ? retryAfter * 1000 : 400 * (attempt + 1));
        continue;
      }

      if (!res.ok) {
        await res.body?.cancel().catch(()=>{});
        const err = new Error('Teable request rejected.');
        err.status = res.status;
        throw err;
      }

      const contentType = res.headers.get('content-type') || '';
      if (contentType.includes('application/json')) {
        return await res.json();
      }
      return await res.text();
    } catch (err) {
      lastErr = err;
      if (attempt < retries && (err.name === 'TimeoutError' || err.code === 'ECONNRESET')) {
        await sleep(300 * (attempt + 1));
        continue;
      }
      throw Object.assign(new Error('Teable request failed.'), {
        name:'TeableError',write:mode==='write',status:err.status,
        code:err.name==='TimeoutError'?'TIMEOUT':err.cause?.code??err.code,
      });
    }
  }
  throw lastErr;
}

module.exports = {
  teableRequest,
  getToken,
  redactSecret,
};
