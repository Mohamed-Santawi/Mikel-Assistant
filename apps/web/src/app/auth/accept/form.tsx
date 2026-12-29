'use client';
import { useEffect, useState } from 'react';
import { setPassword } from '@/app/auth-actions';
import { buttonCls, inputCls } from '@/app/login/shell';

export function AcceptForm({ error }: { error?: string }) {
  const [t, setT] = useState<{ access: string; refresh: string; type: string } | null>(null);
  const [linkError, setLinkError] = useState<string | null>(null);
  const [mismatch, setMismatch] = useState(false);

  useEffect(() => {
    const p = new URLSearchParams(window.location.hash.slice(1));
    if (p.get('error_description')) setLinkError(p.get('error_description'));
    else if (p.get('access_token') && p.get('refresh_token')) {
      setT({ access: p.get('access_token')!, refresh: p.get('refresh_token')!, type: p.get('type') ?? '' });
      // tokens should not stay in the address bar or history
      history.replaceState(null, '', window.location.pathname + window.location.search);
    } else if (!error) setLinkError('الرابط غير مكتمل. افتح الرابط من الرسالة مرة ثانية.');
  }, [error]);

  if (linkError) return <p className="rounded-lg bg-red-50 p-3 text-sm text-red-700">{linkError}</p>;
  return (
    <>
      {error && <p className="mb-4 rounded-lg bg-red-50 p-3 text-sm text-red-700">{error}</p>}
      {!t ? (
        error ? (
          <p className="text-sm">ارجع للرابط اللي في الإيميل وجرّب مرة ثانية.</p>
        ) : (
          <p className="text-sm">لحظة…</p>
        )
      ) : (
        <form
          action={setPassword}
          onSubmit={(e) => {
            const f = new FormData(e.currentTarget);
            if (f.get('password') !== f.get('confirm')) {
              e.preventDefault();
              setMismatch(true);
            }
          }}
          className="space-y-4"
        >
          {mismatch && <p className="rounded-lg bg-red-50 p-3 text-sm text-red-700">كلمتا المرور غير متطابقتين</p>}
          <p className="text-sm text-navy-700">
            {t.type === 'recovery' ? 'اكتب كلمة مرور جديدة.' : 'أهلاً بك! اختر كلمة مرور لحسابك.'}
          </p>
          <input type="hidden" name="access_token" value={t.access} />
          <input type="hidden" name="refresh_token" value={t.refresh} />
          <label className="block text-sm">
            <span className="mb-1 block text-navy-700">كلمة المرور (10 حروف أو أكثر)</span>
            <input
              name="password"
              type="password"
              minLength={10}
              required
              dir="ltr"
              autoComplete="new-password"
              className={inputCls}
            />
          </label>
          <label className="block text-sm">
            <span className="mb-1 block text-navy-700">أعد كتابتها</span>
            <input
              name="confirm"
              type="password"
              minLength={10}
              required
              dir="ltr"
              autoComplete="new-password"
              className={inputCls}
            />
          </label>
          <button className={buttonCls}>حفظ والدخول</button>
        </form>
      )}
    </>
  );
}
