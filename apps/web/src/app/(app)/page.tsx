import Link from 'next/link';
import {
  Bot,
  ClipboardList,
  FileQuestion,
  Mail,
  MessageCircle,
  MessagesSquare,
  Plane,
  type LucideIcon,
} from 'lucide-react';
import { api, me } from '@/lib/api';
import { Badge, Empty, Panel } from '@/components/ui';
import { RouteLine } from '@/components/brand';
import { CountUp } from '@/components/count-up';
import { INTENT_AR, PRIORITY_AR, fmtDate } from '@/lib/labels';

export const dynamic = 'force-dynamic';

const TZ = 'Asia/Riyadh';

function greeting() {
  const h = Number(new Intl.DateTimeFormat('en-US', { hour: 'numeric', hourCycle: 'h23', timeZone: TZ }).format(new Date()));
  return h < 12 ? 'صباح الخير' : 'مساء الخير';
}

function today() {
  const d = new Date();
  const greg = new Intl.DateTimeFormat('ar-SA-u-ca-gregory-nu-latn', {
    weekday: 'long',
    day: 'numeric',
    month: 'long',
    year: 'numeric',
    timeZone: TZ,
  }).format(d);
  const hijri = new Intl.DateTimeFormat('ar-SA-u-ca-islamic-umalqura-nu-latn', {
    day: 'numeric',
    month: 'long',
    year: 'numeric',
    timeZone: TZ,
  }).format(d);
  return { greg, hijri };
}

export default async function Home() {
  const [m, sum, mine, conv] = await Promise.all([
    me(),
    api('/v1/dashboard/summary'),
    api('/v1/m31/tasks?mine=true'),
    api('/v1/m35/conversations?status=WAITING_STAFF'),
  ]);
  // Nothing assigned to me: a manager still wants to see what the team has open
  const team = !mine.items.length && sum.open_tasks > 0;
  const tasks = team ? await api('/v1/m31/tasks') : mine;
  const c = sum.conversations;
  const waiting: number = c.by_status.WAITING_STAFF ?? 0;
  const first = (m.user?.display_name ?? '').split(/\s+/)[0];
  const d = today();
  const autoShare = c.inbound_24h ? Math.round((100 * c.auto_replies_24h) / c.inbound_24h) : 0;

  return (
    <>
      {/* Hero: greeting, date, the brand route line, and the one thing that needs doing now */}
      <section className="sky relative overflow-hidden rounded-2xl border border-sand-200 bg-white">
        <div className="grid gap-6 p-6 md:grid-cols-[1fr_auto] md:items-end md:p-8">
          <div>
            <p className="text-sm text-navy-700">
              {d.greg}
              <span className="mx-2 text-mist">|</span>
              {d.hijri}
            </p>
            <h1 className="mt-2 text-3xl font-bold md:text-[34px]">
              {greeting()}
              {first ? `، ${first}` : ''}
            </h1>
            <RouteLine className="mt-5 max-w-xl" />
          </div>

          <Link
            href="/inbox"
            className={`group flex items-center gap-4 rounded-xl border p-4 pe-5 transition ${
              waiting
                ? 'border-orange/40 bg-orange/8 hover:border-orange hover:bg-orange/12'
                : 'border-sand-200 bg-sand/60 hover:border-navy/30'
            }`}
          >
            <span
              className={`grid size-12 place-items-center rounded-full ${
                waiting ? 'animate-pulse-dot bg-orange text-white' : 'bg-white text-navy'
              }`}
            >
              <MessagesSquare size={22} />
            </span>
            <span>
              <span className="block text-3xl font-bold leading-none">
                <CountUp to={waiting} />
              </span>
              <span className="mt-1 block text-sm text-navy-700">
                {waiting ? 'محادثات تنتظر رد موظف' : 'ما فيه محادثات تنتظر'}
              </span>
            </span>
            <span className="ms-2 text-sm font-medium text-orange-600 transition-transform group-hover:-translate-x-1">
              افتح الصندوق
            </span>
          </Link>
        </div>

        {/* Departures board */}
        <div className="sadu-band h-7" aria-hidden />
        <div className="grid grid-cols-2 bg-navy text-sand md:grid-cols-4">
          <Board href="/tasks" icon={ClipboardList} label="مهام مفتوحة" value={sum.open_tasks} />
          <Board href="/rfqs" icon={FileQuestion} label="طلبات عروض أسعار مفتوحة" value={sum.open_rfqs} />
          <Board href="/shipments" icon={Plane} label="شحنات جوية نشطة" value={sum.active_air_jobs} />
          <Board href="/inbox" icon={MessageCircle} label="رسائل واردة آخر 24 ساعة" value={c.inbound_24h} />
        </div>
      </section>

      <div className="mt-6 grid gap-6 lg:grid-cols-5">
        <Panel
          className="lg:col-span-3"
          title="محادثات تنتظر الرد"
          icon={MessagesSquare}
          action={
            <Link href="/inbox" className="text-sm text-orange-600 hover:underline">
              الكل
            </Link>
          }
        >
          {conv.items.length ? (
            <ul className="-my-2 divide-y divide-sand-200">
              {conv.items.slice(0, 7).map((x: any) => (
                <li key={x.conversation_id}>
                  <Link
                    href={`/inbox/${x.conversation_id}`}
                    className="-mx-3 flex items-center gap-3 rounded-lg px-3 py-2.5 transition-colors hover:bg-sand/70"
                  >
                    <span className="grid size-9 shrink-0 place-items-center rounded-full bg-sand text-navy">
                      {x.channel === 'EMAIL' ? <Mail size={16} /> : <MessageCircle size={16} />}
                    </span>
                    <span className="min-w-0 flex-1">
                      <bdi dir="ltr" className="block truncate text-right font-medium">
                        {x.display_name ?? x.external_party}
                      </bdi>
                      <span className="text-xs text-navy-700">{INTENT_AR[x.last_intent] ?? 'رسالة'}</span>
                    </span>
                    <span className="shrink-0 text-xs text-mist">{fmtDate(x.last_message_at)}</span>
                  </Link>
                </li>
              ))}
            </ul>
          ) : (
            <Empty icon={MessagesSquare} text="كل المحادثات مردود عليها." />
          )}
        </Panel>

        <div className="flex flex-col gap-6 lg:col-span-2">
          <Panel
            title={team ? 'مهام الفريق المفتوحة' : 'مهامي'}
            icon={ClipboardList}
            action={
              <Link href={team ? '/tasks' : '/tasks?mine=true'} className="text-sm text-orange-600 hover:underline">
                الكل
              </Link>
            }
          >
            {tasks.items.length ? (
              <ul className="-my-2 divide-y divide-sand-200">
                {tasks.items.slice(0, 6).map((t: any) => (
                  <li key={t.task_id}>
                    <Link
                      href="/tasks"
                      className="-mx-3 flex items-center justify-between gap-3 rounded-lg px-3 py-2.5 text-sm transition-colors hover:bg-sand/70"
                    >
                      <span className="min-w-0">
                        <span className="block truncate">{t.title}</span>
                        {team && t.queue_name_ar && (
                          <span className="block text-xs text-navy-700">فريق {t.queue_name_ar}</span>
                        )}
                      </span>
                      <Badge v={t.priority} label={PRIORITY_AR[t.priority]} />
                    </Link>
                  </li>
                ))}
              </ul>
            ) : (
              <Empty icon={ClipboardList} text="ما عندك مهام مفتوحة." />
            )}
          </Panel>

          <Panel title="الرد التلقائي" icon={Bot}>
            <div className="flex items-baseline justify-between">
              <span className="text-sm text-navy-700">ردود تلقائية آخر 24 ساعة</span>
              <span className="text-2xl font-bold">
                <CountUp to={c.auto_replies_24h} />
              </span>
            </div>
            <div className="mt-3 h-2 overflow-hidden rounded-full bg-sand" role="img" aria-label={`${autoShare}%`} title={`${autoShare}%`}>
              <div
                className="h-full rounded-full bg-orange transition-[width] duration-1000"
                style={{ width: `${Math.min(100, autoShare)}%` }}
              />
            </div>
            <p className="mt-2 text-xs text-navy-700">
              {c.auto_replies_24h} رد من البوت على {c.inbound_24h} رسالة واردة، من غير ما موظف يتدخل
            </p>
          </Panel>
        </div>
      </div>
    </>
  );
}

function Board({ href, icon: Icon, label, value }: { href: string; icon: LucideIcon; label: string; value: number }) {
  return (
    <Link
      href={href}
      className="group relative border-white/10 px-5 py-5 transition-colors hover:bg-white/6 [&:not(:last-child)]:border-l max-md:[&:nth-child(2)]:border-l-0 max-md:[&:nth-child(-n+2)]:border-b"
    >
      <div className="flex items-center gap-2 text-xs text-sand/65">
        <Icon size={15} className="text-orange" />
        {label}
      </div>
      <div className="mt-2 text-4xl font-bold tracking-tight">
        <CountUp to={value ?? 0} />
      </div>
      <span className="absolute inset-x-5 bottom-0 h-0.5 origin-right scale-x-0 bg-orange transition-transform duration-300 group-hover:scale-x-100" />
    </Link>
  );
}
