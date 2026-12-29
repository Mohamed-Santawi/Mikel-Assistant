import Link from 'next/link';
import { api } from '@/lib/api';
import { Card, PageTitle, Stat, Badge } from '@/components/ui';
import { INTENT_AR, PRIORITY_AR, fmtDate } from '@/lib/labels';

export const dynamic = 'force-dynamic';

export default async function Home() {
  const [sum, tasks, conv] = await Promise.all([
    api('/v1/dashboard/summary'),
    api('/v1/m31/tasks?mine=true'),
    api('/v1/m35/conversations?status=WAITING_STAFF'),
  ]);
  const c = sum.conversations;
  return (
    <>
      <PageTitle title="الرئيسية" sub="نظرة سريعة على العمل اليوم" />
      <div className="grid grid-cols-2 gap-4 md:grid-cols-4">
        <Stat label="محادثات بانتظار موظف" value={c.by_status.WAITING_STAFF ?? 0} href="/inbox" accent />
        <Stat label="مهام مفتوحة" value={sum.open_tasks} href="/tasks" />
        <Stat label="طلبات عروض أسعار مفتوحة" value={sum.open_rfqs} href="/rfqs" />
        <Stat label="شحنات جوية نشطة" value={sum.active_air_jobs} href="/shipments" />
      </div>
      <div className="mt-4 grid grid-cols-2 gap-4">
        <Stat label="رسائل واردة آخر 24 ساعة" value={c.inbound_24h} />
        <Stat label="ردود تلقائية آخر 24 ساعة" value={c.auto_replies_24h} />
      </div>
      <div className="mt-8 grid gap-6 md:grid-cols-2">
        <Card>
          <h2 className="mb-3 font-semibold">مهامي</h2>
          <ul className="divide-y divide-mist/20 text-sm">
            {tasks.items.slice(0, 8).map((t: any) => (
              <li key={t.task_id} className="flex items-center justify-between py-2">
                <Link href="/tasks" className="hover:text-orange">
                  {t.title}
                </Link>
                <Badge v={t.priority} label={PRIORITY_AR[t.priority]} />
              </li>
            ))}
            {!tasks.items.length && <li className="py-2 text-navy-700">لا توجد مهام لك 🎉</li>}
          </ul>
        </Card>
        <Card>
          <h2 className="mb-3 font-semibold">محادثات تنتظر الرد</h2>
          <ul className="divide-y divide-mist/20 text-sm">
            {conv.items.slice(0, 8).map((x: any) => (
              <li key={x.conversation_id} className="flex items-center justify-between py-2">
                <Link href={`/inbox/${x.conversation_id}`} className="hover:text-orange">
                  <bdi dir="ltr">{x.display_name ?? x.external_party}</bdi>
                </Link>
                <span className="text-xs text-navy-700">
                  {INTENT_AR[x.last_intent] ?? ''} · {fmtDate(x.last_message_at)}
                </span>
              </li>
            ))}
            {!conv.items.length && <li className="py-2 text-navy-700">لا يوجد</li>}
          </ul>
        </Card>
      </div>
    </>
  );
}
