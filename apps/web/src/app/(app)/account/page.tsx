import { UserRound } from 'lucide-react';
import { me } from '@/lib/api';
import { AUTH_MODE } from '@/lib/auth-config';
import { Button, Card, ErrorNote, Field, PageTitle, Select } from '@/components/ui';
import { ROLE_AR } from '@/lib/labels';
import { saveProfile } from '@/app/actions';

export const dynamic = 'force-dynamic';

export default async function Account({ searchParams }: { searchParams: Promise<{ error?: string; saved?: string }> }) {
  const { error, saved } = await searchParams;
  const m = await me();
  const u = m.user;
  return (
    <>
      <PageTitle icon={UserRound} title="حسابي" sub="اسمك ورقم جوالك زي ما بيظهروا لزمايلك وفي تنبيهات المهام" />
      <ErrorNote error={error} />
      {saved && !error && (
        <p role="status" className="mb-4 rounded-lg border border-emerald-200 bg-emerald-50 p-3 text-sm text-emerald-700">
          اتحفظت البيانات.
        </p>
      )}
      <div className="grid gap-6 md:grid-cols-3">
        <Card className="md:col-span-2">
          {AUTH_MODE === 'demo' || !u ? (
            <p className="text-sm text-navy-700">تعديل البيانات متاح بعد تسجيل الدخول بحسابك.</p>
          ) : (
            <form action={saveProfile} className="grid gap-4 sm:grid-cols-2">
              <input type="hidden" name="user_id" value={m.user_id} />
              <Field label="الاسم" name="display_name" required defaultValue={u.display_name} />
              <Field
                label="الجوال (للتنبيهات على الواتساب)"
                name="mobile"
                dir="ltr"
                placeholder="+9665XXXXXXXX"
                defaultValue={u.mobile ?? ''}
              />
              <Field label="لغة الواجهة" name="language">
                <Select
                  name="language"
                  defaultValue={u.language}
                  options={[
                    ['AR', 'العربية'],
                    ['EN', 'English'],
                  ]}
                />
              </Field>
              <Field label="البريد الإلكتروني" name="email">
                <input
                  value={u.email ?? ''}
                  readOnly
                  dir="ltr"
                  className="w-full rounded-lg border border-sand-200 bg-sand/60 px-3 py-2 text-navy-700"
                />
              </Field>
              <div className="sm:col-span-2">
                <Button>حفظ</Button>
              </div>
            </form>
          )}
        </Card>
        <Card>
          <h2 className="mb-3 font-semibold">صلاحياتك</h2>
          <ul className="flex flex-wrap gap-2">
            {m.roles.map((r) => (
              <li key={r} className="rounded-full bg-navy/8 px-3 py-1 text-sm">
                {ROLE_AR[r] ?? r}
              </li>
            ))}
          </ul>
          <p className="mt-4 text-xs leading-5 text-navy-700">الصلاحيات بيغيّرها مدير النظام من صفحة المستخدمين.</p>
        </Card>
      </div>
    </>
  );
}
