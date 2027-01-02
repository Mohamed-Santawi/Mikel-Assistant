import { Settings2 } from 'lucide-react';
import { api, hasRole, me } from '@/lib/api';
import { Badge, Button, Card, ErrorNote, Field, PageTitle, Select, Table } from '@/components/ui';
import { APPROVAL_TYPE_AR, INTENT_AR, ROLE_AR } from '@/lib/labels';
import { addMatrix, addQueueMember, deactivateMatrix } from '@/app/actions';

export const dynamic = 'force-dynamic';

export default async function Settings({ searchParams }: { searchParams: Promise<{ error?: string }> }) {
  const { error } = await searchParams;
  const data = await api('/v1/m31/queues');
  const m = await me();
  const people: [string, string][] = (await api('/v1/core/people')).items.map((u: any) => [u.user_id, u.display_name]);
  const matrix = (await api('/v1/m31/wf-matrix')).items;
  const roles: { role_code: string; name_ar: string }[] = (await api('/v1/core/roles')).items;
  const canEditMatrix = hasRole(m, 'FMG', 'CFO');
  const roleOpts: [string, string][] = [
    ['', '—'],
    ...roles.map((r) => [r.role_code, `${r.name_ar} (${r.role_code})`] as [string, string]),
  ];
  return (
    <>
      <PageTitle
        icon={Settings2}
        title="فرق العمل والتنبيهات"
        sub="كل نوع طلب يروح لفريق؛ المهمة تُسند للأقل انشغالاً ويوصله تنبيه واتساب على رقمه"
      />
      <ErrorNote error={error} />
      <div className="grid gap-4 md:grid-cols-2">
        {data.items.map((q: any) => (
          <Card key={q.queue_id}>
            <div className="flex justify-between">
              <div className="font-semibold">{q.name_ar}</div>
              <span className="text-xs text-navy-700">أول رد خلال {q.first_response_minutes} دقيقة</span>
            </div>
            <div className="mt-2 flex flex-wrap gap-1">
              {q.intents.map((i: string) => (
                <span key={i} className="rounded-full bg-sand px-2 text-xs">
                  {INTENT_AR[i] ?? i}
                </span>
              ))}
            </div>
            <ul className="mt-3 space-y-1 text-sm">
              {q.members.map((m: any) => (
                <li key={m.member_id} className="flex justify-between">
                  <span>
                    {m.display_name}
                    {m.is_lead ? ' ⭐' : ''}
                  </span>
                  <span dir="ltr" className="text-xs">
                    {m.mobile ?? m.email} · {m.open_tasks} مفتوحة
                  </span>
                </li>
              ))}
            </ul>
            <details className="mt-3 text-sm">
              <summary className="cursor-pointer text-orange">+ عضو</summary>
              <form action={addQueueMember} className="mt-3 grid grid-cols-2 gap-3">
                <input type="hidden" name="queue_id" value={q.queue_id} />
                <Field label="المستخدم" name="user_id">
                  <Select name="user_id" options={people} />
                </Field>
                <Field label="الاسم في التنبيه" name="display_name" required />
                <Field label="موبايل للتنبيه" name="mobile" placeholder="+9665…" dir="ltr" />
                <Field label="إيميل" name="email" type="email" dir="ltr" />
                <label className="flex items-center gap-2">
                  <input type="checkbox" name="is_lead" /> مشرف الفريق
                </label>
                <div className="col-span-full">
                  <Button>حفظ</Button>
                </div>
              </form>
            </details>
          </Card>
        ))}
      </div>

      <h2 className="mb-2 mt-10 text-lg font-semibold">مصفوفة الموافقات</h2>
      <p className="mb-4 text-sm text-navy-700">
        مين لازم يوافق على إيه. كل سطر = نوع طلب ونطاق مبلغ (بعملة الشركة)، ومستويات الموافقة بالترتيب. أي تعديل بيعمل
        نسخة جديدة، والطلبات القديمة بتكمل على النسخة اللي بدأت بيها.
      </p>
      <Table head={['النوع', 'النطاق', 'المستويات', 'النسخة', 'الحالة', '']} empty="مفيش مسارات موافقة">
        {matrix.map((r: any) => (
          <tr key={r.matrix_id} className="border-t border-mist/20">
            <td className="px-4 py-3">
              <div className="font-medium">{r.name_ar ?? APPROVAL_TYPE_AR[r.approval_type]}</div>
              <div className="font-mono text-xs" dir="ltr">
                {r.approval_type}
              </div>
            </td>
            <td className="px-4 py-3 text-xs" dir="ltr">
              {Number(r.band_from).toLocaleString('en')} –{' '}
              {Number(r.band_to) >= 1e11 ? '∞' : Number(r.band_to).toLocaleString('en')}
            </td>
            <td className="px-4 py-3 text-xs" dir="ltr">
              {r.levels.map((l: any) => ROLE_AR[l.role] ?? l.role).join(' ثم ')}
            </td>
            <td className="px-4 py-3 text-xs">v{r.version}</td>
            <td className="px-4 py-3">
              <Badge v={r.active ? 'APPROVED' : 'CANCELLED'} label={r.active ? 'شغال' : 'متوقف'} />
            </td>
            <td className="px-4 py-3">
              {canEditMatrix && r.active && (
                <form action={deactivateMatrix.bind(null, r.matrix_id)}>
                  <Button tone="ghost">إيقاف</Button>
                </form>
              )}
            </td>
          </tr>
        ))}
      </Table>
      {canEditMatrix && (
        <Card className="mt-4">
          <details>
            <summary className="cursor-pointer font-semibold text-orange">+ مسار موافقة</summary>
            <form action={addMatrix} className="mt-4 grid gap-4 md:grid-cols-3">
              <Field label="كود النوع" name="approval_type" required placeholder="AF_JOB_CANCEL" dir="ltr" />
              <Field label="الاسم" name="name_ar" required placeholder="إلغاء شحنة جوية بعد الحجز" />
              <div />
              <Field label="من مبلغ" name="band_from" type="number" defaultValue="0" dir="ltr" />
              <Field label="إلى مبلغ (فاضي = بدون حد)" name="band_to" type="number" dir="ltr" />
              <div />
              <Field label="المستوى 1" name="role1">
                <Select name="role1" options={roleOpts.slice(1)} />
              </Field>
              <Field label="المستوى 2 (اختياري)" name="role2">
                <Select name="role2" options={roleOpts} />
              </Field>
              <Field label="المستوى 3 (اختياري)" name="role3">
                <Select name="role3" options={roleOpts} />
              </Field>
              <div className="col-span-full">
                <Button>حفظ</Button>
              </div>
            </form>
          </details>
        </Card>
      )}
    </>
  );
}
