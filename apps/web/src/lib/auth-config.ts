/**
 * Shared by the middleware (edge) and server code. No secrets here: the publishable (anon) key is safe to use
 * on the server and in the browser; the secret key stays in the API only.
 */
export const AUTH_MODE: 'supabase' | 'demo' =
  (process.env.WEB_AUTH_MODE as 'supabase' | 'demo' | undefined) ??
  // same .env as the API: demo headers only work while the API has AUTH_DEV_BYPASS=true
  (process.env.AUTH_DEV_BYPASS === 'true' ? 'demo' : 'supabase');

export const SUPABASE_URL = (process.env.SUPABASE_URL ?? '').replace(/\/$/, '');
export const SUPABASE_KEY = process.env.SUPABASE_PUBLISHABLE_KEY ?? process.env.SUPABASE_ANON_KEY ?? '';

export const COOKIE = { access: 'ea_at', refresh: 'ea_rt', company: 'ea_company' } as const;

export const cookieOptions = (maxAge: number) => ({
  httpOnly: true,
  // https sites get Secure cookies; plain http (local testing) cannot keep them
  secure: (process.env.APP_URL ?? '').startsWith('https://'),
  sameSite: 'lax' as const,
  path: '/',
  maxAge,
});

export interface Session {
  access_token: string;
  refresh_token: string;
  expires_in: number;
}

/** Calls Supabase Auth (GoTrue) REST. */
export async function gotrue<T = any>(path: string, init: { method?: string; body?: unknown; token?: string } = {}) {
  const res = await fetch(`${SUPABASE_URL}/auth/v1${path}`, {
    method: init.method ?? 'POST',
    cache: 'no-store',
    headers: {
      apikey: SUPABASE_KEY,
      'content-type': 'application/json',
      ...(init.token ? { authorization: `Bearer ${init.token}` } : {}),
    },
    body: init.body === undefined ? undefined : JSON.stringify(init.body),
  });
  const json = (await res.json().catch(() => ({}))) as any;
  return {
    ok: res.ok,
    status: res.status,
    json: json as T & { msg?: string; error_description?: string; error_code?: string },
  };
}

/** Seconds until the token expires (no signature check; only to decide when to refresh). */
export function secondsLeft(token: string | undefined): number {
  if (!token) return -1;
  try {
    const p = JSON.parse(atob(token.split('.')[1]!.replace(/-/g, '+').replace(/_/g, '/')));
    return (p.exp ?? 0) - Math.floor(Date.now() / 1000);
  } catch {
    return -1;
  }
}

export const REFRESH_MAX_AGE = 60 * 60 * 24 * 30;
