import { ShieldCheck } from 'lucide-react';
import { api, ApiError, hasRole, me } from '@/lib/api';
import { Badge, Button, Card, ErrorNote, Field, PageTitle, Select, Table } from '@/components/ui';
import { inviteUser, setUserRoles, setUserStatus } from '@/app/actions';

export const dynamic = 'force-dynamic';

const STATUS_AR: Record<string, string> = {
  INVITED: 'مدعو — لم يدخل بعد',
  ACTIVE: 'نشط',
  LOCKED: 'موقوف',
  REMOVED: 'محذوف',
};

export default async function Users({ searchParams }: { searchParams: Promise<{ error?: string; ok?: string }> }) {
  const { error, ok } = await searchParams;
  const m = await me();
  if (!hasRole(m, 'ADM')) {
    return (
      <>
        <PageTitle title="المستخدمين والصلاحيات" />
        <ErrorNote error="هذه الصفحة لمدير النظام فقط." />
      </>
    );
  }
  let users: any[] = [];
  let loadError: string | undefined;
  try {
    users = (await api('/v1/core/users')).items;
  } catch (e) {
    loadError = e instanceof ApiError ? e.message : 'تعذر تحميل المستخدمين';
  }
  const roles: { role_code: string; module: string; name_ar: string }[] = (await api('/v1/core/roles')).items;
  const roleName = (c: string) => roles.find((r) => r.role_code === c)?.name_ar ?? c;

  return (
    <>
      <PageTitle
        icon={ShieldCheck}
        title="المستخدمين والصلاحيات"
        sub="كل موظف يدخل بإيميله؛ الصلاحيات هنا تحدد وش يقدر يشوف ويعمل في هذه الشركة"
      />
      <ErrorNote error={error ?? loadError} />
      {ok && <p className="mb-4 rounded-lg bg-green-50 p-3 text-sm text-green-800">{ok}</p>}

      <Card className="mb-6">
        <details>
          <summary className="cursor-pointer font-semibold text-orange">+ إضافة موظف</summary>
          <form action={inviteUser} className="mt-4 grid gap-4 md:grid-cols-2">
            <Field label="الاسم" name="display_name" required />
            <Field label="البريد الإلكتروني" name="email" type="email" required dir="ltr" />
            <Field label="الجوال (اختياري)" name="mobile" placeholder="+9665…" dir="ltr" />
            <Field label="اللغة" name="language">
              <Select
                name="language"
                options={[
                  ['AR', 'عربي'],
                  ['EN', 'English'],
                ]}
              />
            </Field>
            <RolePicker roles={roles} />
            <Field
              label="كلمة مرور أولى (اختياري — لو تركتها فاضية توصله دعوة على الإيميل)"
              name="password"
              type="password"
              dir="ltr"
            />
            <div className="col-span-full">
              <Button>إضافة</Button>
            </div>
          </form>
        </details>
      </Card>

      <Table head={['الموظف', 'الحالة', 'الصلاحيات', 'آخر نشاط', '']} empty="لا يوجد مستخدمين">
        {users.map((u) => (
          <tr key={u.user_id} className="border-t border-sand-200 align-top">
            <td className="p-3">
              <div className="font-medium">{u.display_name}</div>
              <div className="text-xs text-navy-700" dir="ltr">
                {u.email ?? '—'}
              </div>
            </td>
            <td className="p-3">
              <Badge v={u.status} label={STATUS_AR[u.status] ?? u.status} />
            </td>
            <td className="p-3">
              <div className="flex flex-wrap gap-1">
                {u.roles.length === 0 && <span className="text-xs text-navy-700">بدون صلاحيات</span>}
                {u.roles.map((r: string) => (
                  <span key={r} className="rounded-full bg-sand px-2 text-xs" title={r}>
                    {roleName(r)}
                  </span>
                ))}
              </div>
              <details className="mt-2 text-sm">
                <summary className="cursor-pointer text-orange">تعديل الصلاحيات</summary>
                <form action={setUserRoles} className="mt-2 space-y-2">
                  <input type="hidden" name="user_id" value={u.user_id} />
                  <RolePicker roles={roles} selected={u.roles} />
                  <Button>حفظ</Button>
                </form>
              </details>
            </td>
            <td className="p-3 text-xs" dir="ltr">
              {u.last_sign_in_at ? new Date(u.last_sign_in_at).toLocaleString('en-GB') : '—'}
            </td>
            <td className="p-3">
              {u.user_id !== m.user_id && (
                <form action={setUserStatus}>
                  <input type="hidden" name="user_id" value={u.user_id} />
                  {u.status === 'LOCKED' ? (
                    <Button tone="ghost" name="status" value="ACTIVE">
                      تفعيل
                    </Button>
                  ) : u.status !== 'REMOVED' ? (
                    <Button tone="danger" name="status" value="LOCKED">
                      إيقاف
                    </Button>
                  ) : null}
                </form>
              )}
            </td>
          </tr>
        ))}
      </Table>
    </>
  );
}

function RolePicker({
  roles,
  selected = [],
}: {
  roles: { role_code: string; module: string; name_ar: string }[];
  selected?: string[];
}) {
  return (
    <fieldset className="col-span-full text-sm">
      <legend className="mb-1 text-navy-700">الصلاحيات</legend>
      <div className="grid grid-cols-2 gap-1 md:grid-cols-4">
        {roles.map((r) => (
          <label key={r.role_code} className="flex items-center gap-2">
            <input type="checkbox" name="roles" value={r.role_code} defaultChecked={selected.includes(r.role_code)} />
            <span>
              {r.name_ar} <span className="text-xs text-navy-700">({r.role_code})</span>
            </span>
          </label>
        ))}
      </div>
    </fieldset>
  );
}
