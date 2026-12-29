import Link from 'next/link';
import { redirect } from 'next/navigation';
import { AUTH_MODE } from '@/lib/auth-config';
import { signIn } from '@/app/auth-actions';
import { AuthShell, buttonCls, inputCls } from './shell';

export const dynamic = 'force-dynamic';

export default async function Login({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; next?: string; expired?: string }>;
}) {
  if (AUTH_MODE !== 'supabase') redirect('/');
  const { error, next, expired } = await searchParams;
  return (
    <AuthShell title="تسجيل الدخول">
      {expired && !error && <p className="mb-4 rounded-lg bg-sand p-3 text-sm">انتهت الجلسة، سجّل دخولك مرة ثانية.</p>}
      {error && <p className="mb-4 rounded-lg bg-red-50 p-3 text-sm text-red-700">{error}</p>}
      <form action={signIn} className="space-y-4">
        <input type="hidden" name="next" value={next ?? '/'} />
        <label className="block text-sm">
          <span className="mb-1 block text-navy-700">البريد الإلكتروني</span>
          <input name="email" type="email" required autoComplete="username" dir="ltr" className={inputCls} />
        </label>
        <label className="block text-sm">
          <span className="mb-1 block text-navy-700">كلمة المرور</span>
          <input
            name="password"
            type="password"
            required
            autoComplete="current-password"
            dir="ltr"
            className={inputCls}
          />
        </label>
        <button className={buttonCls}>دخول</button>
      </form>
      <Link href="/login/forgot" className="mt-4 block text-center text-sm text-orange">
        نسيت كلمة المرور؟
      </Link>
    </AuthShell>
  );
}
