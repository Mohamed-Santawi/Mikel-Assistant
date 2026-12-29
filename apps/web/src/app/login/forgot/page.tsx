import Link from 'next/link';
import { forgotPassword } from '@/app/auth-actions';
import { AuthShell, buttonCls, inputCls } from '../shell';

export const dynamic = 'force-dynamic';

export default async function Forgot({ searchParams }: { searchParams: Promise<{ sent?: string }> }) {
  const { sent } = await searchParams;
  return (
    <AuthShell title="استعادة كلمة المرور">
      {sent ? (
        <p className="rounded-lg bg-sand p-3 text-sm">
          لو البريد مسجّل عندنا، بتوصلك رسالة فيها رابط لتعيين كلمة مرور جديدة.
        </p>
      ) : (
        <form action={forgotPassword} className="space-y-4">
          <label className="block text-sm">
            <span className="mb-1 block text-navy-700">البريد الإلكتروني</span>
            <input name="email" type="email" required dir="ltr" className={inputCls} />
          </label>
          <button className={buttonCls}>أرسل الرابط</button>
        </form>
      )}
      <Link href="/login" className="mt-4 block text-center text-sm text-orange">
        رجوع لتسجيل الدخول
      </Link>
    </AuthShell>
  );
}
