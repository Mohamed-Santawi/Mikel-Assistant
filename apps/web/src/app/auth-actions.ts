'use server';
import { cookies } from 'next/headers';
import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { COOKIE, cookieOptions, gotrue, REFRESH_MAX_AGE, type Session } from '@/lib/auth-config';

const API = process.env.EA_API_URL ?? 'http://localhost:3000';
const APP_URL = (process.env.APP_URL ?? 'http://localhost:3001').replace(/\/$/, '');
const str = (f: FormData, k: string) => {
  const v = f.get(k);
  return typeof v === 'string' ? v.trim() : '';
};
const back = (path: string, error: string): never => redirect(`${path}?error=${encodeURIComponent(error)}`);
const safeNext = (n: string) => (n.startsWith('/') && !n.startsWith('//') ? n : '/');

/** Signs in and checks the account is registered in the ERP before keeping the session. */
async function keepSession(s: Session, onError: string): Promise<void> {
  const res = await fetch(`${API}/v1/core/me`, {
    headers: { authorization: `Bearer ${s.access_token}` },
    cache: 'no-store',
  });
  const me = await res.json().catch(() => ({}));
  if (!res.ok)
    redirect(
      `${onError}${onError.includes('?') ? '&' : '?'}error=${encodeURIComponent(me.message_ar ?? 'تعذر الدخول للنظام')}`,
    );
  const jar = await cookies();
  jar.set(COOKIE.access, s.access_token, cookieOptions(s.expires_in));
  jar.set(COOKIE.refresh, s.refresh_token, cookieOptions(REFRESH_MAX_AGE));
  jar.set(COOKIE.company, me.company_id, cookieOptions(REFRESH_MAX_AGE));
}

export async function signIn(f: FormData) {
  const next = safeNext(str(f, 'next'));
  const login = next === '/' ? '/login' : `/login?next=${encodeURIComponent(next)}`;
  const back = (error: string): never =>
    redirect(`${login}${login.includes('?') ? '&' : '?'}error=${encodeURIComponent(error)}`);
  const email = str(f, 'email').toLowerCase();
  const password = str(f, 'password');
  if (!email || !password) back('اكتب البريد وكلمة المرور');
  const r = await gotrue<Session>('/token?grant_type=password', { body: { email, password } });
  if (!r.ok) {
    back(
      r.json.error_code === 'email_not_confirmed'
        ? 'البريد لم يتم تأكيده بعد. افتح رسالة الدعوة أولاً.'
        : r.status === 400
          ? 'البريد أو كلمة المرور غير صحيحة'
          : 'خدمة الدخول غير متاحة الآن، حاول بعد قليل',
    );
  }
  await keepSession(r.json, login);
  redirect(next);
}

export async function signOut() {
  const jar = await cookies();
  const token = jar.get(COOKIE.access)?.value;
  if (token) await gotrue('/logout', { token }).catch(() => undefined);
  jar.delete(COOKIE.access);
  jar.delete(COOKIE.refresh);
  redirect('/login');
}

export async function switchCompany(f: FormData) {
  (await cookies()).set(COOKIE.company, str(f, 'company'), cookieOptions(REFRESH_MAX_AGE));
  revalidatePath('/', 'layout');
}

/** Always says "sent", so the page does not reveal which e-mails have accounts. */
export async function forgotPassword(f: FormData) {
  const email = str(f, 'email').toLowerCase();
  if (email) {
    await gotrue(`/recover?redirect_to=${encodeURIComponent(`${APP_URL}/auth/accept`)}`, { body: { email } }).catch(
      () => undefined,
    );
  }
  redirect('/login/forgot?sent=1');
}

/** From the invitation or password-reset link: set the password, then keep the session. */
export async function setPassword(f: FormData) {
  const access = str(f, 'access_token');
  const refresh = str(f, 'refresh_token');
  const password = str(f, 'password');
  if (password.length < 10) back('/auth/accept', 'كلمة المرور لازم تكون 10 حروف أو أكثر');
  if (password !== str(f, 'confirm')) back('/auth/accept', 'كلمتا المرور غير متطابقتين');
  const r = await gotrue('/user', { method: 'PUT', token: access, body: { password } });
  if (!r.ok) back('/auth/accept', r.json.msg ?? 'الرابط منتهي أو مستخدم من قبل. اطلب دعوة جديدة.');
  // a fresh pair after the password change
  const s = await gotrue<Session>('/token?grant_type=refresh_token', { body: { refresh_token: refresh } });
  await keepSession(s.ok ? s.json : { access_token: access, refresh_token: refresh, expires_in: 3600 }, '/login');
  redirect('/');
}
