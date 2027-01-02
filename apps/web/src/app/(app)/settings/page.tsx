import { Settings2 } from 'lucide-react';
import { api, DEMO_USERS, hasRole, me } from '@/lib/api';
import { Button, Card, ErrorNote, Field, PageTitle, Select } from '@/components/ui';
import { INTENT_AR } from '@/lib/labels';
import { addQueueMember } from '@/app/actions';

export const dynamic = 'force-dynamic';

export default async function Settings({ searchParams }: { searchParams: Promise<{ error?: string }> }) {
  const { error } = await searchParams;
  const data = await api('/v1/m31/queues');
  const m = await me();
  // the Users list needs ADM; others see the demo list in demo mode, or only themselves
  const people: [string, string][] = hasRole(m, 'ADM')
    ? (await api('/v1/core/users')).items.map((u: any) => [u.user_id, u.display_name])
    : DEMO_USERS.map((u) => [u.id, u.name]);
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
    </>
  );
}
