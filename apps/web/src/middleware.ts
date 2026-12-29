import { NextResponse, type NextRequest } from 'next/server';
import {
  AUTH_MODE,
  COOKIE,
  cookieOptions,
  gotrue,
  REFRESH_MAX_AGE,
  secondsLeft,
  type Session,
} from '@/lib/auth-config';

const OPEN = ['/login', '/auth/'];

/**
 * Keeps the Supabase session fresh and sends signed-out visitors to /login.
 * The access token lives about an hour; shortly before it expires the refresh token gets a new pair.
 */
export async function middleware(req: NextRequest) {
  if (AUTH_MODE !== 'supabase') return NextResponse.next();
  const path = req.nextUrl.pathname;
  const open = OPEN.some((p) => path === p || path.startsWith(p));

  const access = req.cookies.get(COOKIE.access)?.value;
  const refresh = req.cookies.get(COOKIE.refresh)?.value;

  let fresh: Session | null = null;
  if (secondsLeft(access) < 60 && refresh) {
    const r = await gotrue<Session>('/token?grant_type=refresh_token', { body: { refresh_token: refresh } });
    if (r.ok) fresh = r.json;
  }
  const signedIn = !!fresh || secondsLeft(access) > 0;

  if (!signedIn && !open) {
    const url = req.nextUrl.clone();
    url.pathname = '/login';
    url.search = path === '/' ? '' : `?next=${encodeURIComponent(path)}`;
    const res = NextResponse.redirect(url);
    res.cookies.delete(COOKIE.access);
    res.cookies.delete(COOKIE.refresh);
    return res;
  }
  if (!fresh) return NextResponse.next();

  // hand the new token to this request's server components, and save it in the browser
  req.cookies.set(COOKIE.access, fresh.access_token);
  req.cookies.set(COOKIE.refresh, fresh.refresh_token);
  const res = NextResponse.next({ request: { headers: req.headers } });
  res.cookies.set(COOKIE.access, fresh.access_token, cookieOptions(fresh.expires_in));
  res.cookies.set(COOKIE.refresh, fresh.refresh_token, cookieOptions(REFRESH_MAX_AGE));
  return res;
}

export const config = { matcher: ['/((?!_next/|favicon.ico|.*\\.(?:png|jpg|svg|ico|css|js)$).*)'] };
