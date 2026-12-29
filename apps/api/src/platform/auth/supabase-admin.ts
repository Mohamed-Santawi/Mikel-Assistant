import { env } from '../config/env';
import { AppError } from '../errors/app-error';

/**
 * Supabase Auth admin calls (server side, with the secret key). Used to invite staff, create them with a
 * first password, and block or unblock sign-in when a user is locked or removed in the ERP.
 */
export class SupabaseAdmin {
  static configured() {
    return env.AUTH_PROVIDER === 'supabase' && !!env.SUPABASE_URL && !!env.SUPABASE_SERVICE_KEY;
  }

  private static async call<T>(method: string, path: string, body?: unknown): Promise<T> {
    if (!SupabaseAdmin.configured()) {
      throw new AppError(
        503,
        'AUTH-E020',
        'SUPABASE_SERVICE_KEY is not set on the API, so users cannot be invited from here.',
        'مفتاح Supabase السري غير مضبوط في الـ API، لذلك لا يمكن دعوة المستخدمين من هنا.',
      );
    }
    const key = env.SUPABASE_SERVICE_KEY!;
    const res = await fetch(`${env.SUPABASE_URL!.replace(/\/$/, '')}/auth/v1${path}`, {
      method,
      headers: { apikey: key, authorization: `Bearer ${key}`, 'content-type': 'application/json' },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
    if (!res.ok) {
      const msg = String(json.msg ?? json.message ?? json.error_description ?? json.error ?? res.statusText);
      if (res.status === 422 && /already|registered|exists/i.test(msg)) {
        throw new AppError(
          409,
          'AUTH-E021',
          'This e-mail already has a sign-in account.',
          'هذا البريد له حساب دخول من قبل.',
          'email',
        );
      }
      throw new AppError(502, 'AUTH-E022', `Supabase Auth: ${msg}`, `خطأ من خدمة تسجيل الدخول: ${msg}`);
    }
    return json as T;
  }

  /** Sends Supabase's invitation e-mail; the link brings the person to the web app to set a password. */
  static invite(email: string, data: Record<string, unknown>) {
    const redirect = encodeURIComponent(`${env.APP_URL}/auth/accept`);
    return SupabaseAdmin.call<{ id: string }>('POST', `/invite?redirect_to=${redirect}`, { email, data });
  }

  /** Creates the account with a first password (no e-mail sent). */
  static create(email: string, password: string, data: Record<string, unknown>) {
    return SupabaseAdmin.call<{ id: string }>('POST', '/admin/users', {
      email,
      password,
      email_confirm: true,
      user_metadata: data,
    });
  }

  /** Blocks (or unblocks) sign-in and token refresh for the account. */
  static setBlocked(id: string, blocked: boolean) {
    return SupabaseAdmin.call('PUT', `/admin/users/${id}`, { ban_duration: blocked ? '876000h' : 'none' });
  }
}
