import { getDemoResume, handleDemoApiRequest } from './demoApi';

// Auth token is stored strictly in JS memory (never localStorage or sessionStorage).
let memoryAuthToken: string | null = null;

function isStandaloneDemoMode(): boolean {
  if (import.meta.env.VITE_STANDALONE_DEMO === 'true') return true;
  if (typeof window !== 'undefined') {
    const proto = window.location.protocol;
    if (proto === 'capacitor:' || proto === 'file:') return true;
    if ((window as unknown as { Capacitor?: { isNativePlatform?: () => boolean } }).Capacitor?.isNativePlatform?.()) {
      return true;
    }
  }
  return false;
}

export function setAuthToken(token: string | null): void {
  memoryAuthToken = token;
}

export function getAuthToken(): string | null {
  return memoryAuthToken;
}

export class ApiError extends Error {
  status: number;
  code: string;
  constructor(status: number, code: string, message: string) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

export async function apiRequest<T>(
  path: string,
  options: {
    method?: 'GET' | 'POST' | 'PATCH' | 'DELETE';
    body?: unknown;
  } = {}
): Promise<T> {
  const method = options.method || 'GET';

  if (isStandaloneDemoMode() || memoryAuthToken?.startsWith('demo:')) {
    return handleDemoApiRequest<T>(
      path,
      method,
      options.body,
      memoryAuthToken,
      (status, code, message) => new ApiError(status, code, message)
    );
  }

  const headers: Record<string, string> = {
    'Content-Type': 'application/json',
  };
  if (memoryAuthToken) {
    headers.Authorization = `Bearer ${memoryAuthToken}`;
  }

  let res: Response;
  try {
    res = await fetch(`/api${path}`, {
      method,
      headers,
      body: options.body !== undefined ? JSON.stringify(options.body) : undefined,
    });
  } catch {
    return handleDemoApiRequest<T>(
      path,
      method,
      options.body,
      memoryAuthToken,
      (status, code, message) => new ApiError(status, code, message)
    );
  }

  if (!res.ok) {
    let code = 'REQUEST_FAILED';
    let message = 'Request failed. Please try again.';
    try {
      const errJson = (await res.json()) as { error?: string; message?: string };
      if (errJson.error) code = errJson.error;
      if (errJson.message) message = errJson.message;
    } catch {
      // Static host returned non-JSON 404 — fall back seamlessly to standalone Demo Mode
      if (res.status === 404) {
        return handleDemoApiRequest<T>(
          path,
          method,
          options.body,
          memoryAuthToken,
          (status, errCode, errMsg) => new ApiError(status, errCode, errMsg)
        );
      }
    }
    throw new ApiError(res.status, code, message);
  }

  return (await res.json()) as T;
}

export async function downloadProtectedResume(resumeId: string, fileName: string): Promise<void> {
  if (isStandaloneDemoMode() || memoryAuthToken?.startsWith('demo:')) {
    const rec = getDemoResume(resumeId);
    const bytes = rec
      ? Uint8Array.from(atob(rec.contentBase64), (c) => c.charCodeAt(0))
      : new TextEncoder().encode('%PDF-1.4\n% Voltare Demo Resume\n%%EOF');
    const blob = new Blob([bytes], { type: rec?.mimeType || 'application/pdf' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = fileName;
    document.body.appendChild(a);
    a.click();
    a.remove();
    URL.revokeObjectURL(url);
    return;
  }

  const headers: Record<string, string> = {};
  if (memoryAuthToken) {
    headers.Authorization = `Bearer ${memoryAuthToken}`;
  }
  const res = await fetch(`/api/resumes/${encodeURIComponent(resumeId)}/download`, { headers });
  if (!res.ok) {
    throw new Error('Could not download resume.');
  }
  const blob = await res.blob();
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = fileName;
  document.body.appendChild(a);
  a.click();
  a.remove();
  URL.revokeObjectURL(url);
}
