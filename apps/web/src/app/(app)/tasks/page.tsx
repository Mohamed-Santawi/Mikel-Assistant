import Link from 'next/link';
import { api } from '@/lib/api';
import { Badge, Button, ErrorNote, PageTitle, Table } from '@/components/ui';
import { PRIORITY_AR, fmtDate } from '@/lib/labels';
import { moveTask } from '@/app/actions';

export const dynamic = 'force-dynamic';
const NEXT: Record<string, [string, string][]> = {
  OPEN: [
    ['IN_PROGRESS', 'ابدأ'],
    ['DONE', 'تم'],
  ],
  IN_PROGRESS: [
    ['WAITING', 'بانتظار'],
    ['DONE', 'تم'],
  ],
  WAITING: [
    ['IN_PROGRESS', 'استئناف'],
    ['DONE', 'تم'],
  ],
};

export default async function Tasks({ searchParams }: { searchParams: Promise<{ mine?: string; error?: string }> }) {
  const { mine, error } = await searchParams;
  const data = await api(`/v1/m31/tasks${mine ? '?mine=true' : ''}`);
  return (
    <>
      <PageTitle
        title="المهام"
        sub="كل طلب يحتاج موظف يتحول لمهمة، وتُسند تلقائياً للأقل انشغالاً في الفريق مع تنبيه واتساب"
        action={
          <div className="flex gap-2 text-sm">
            <Link href="/tasks" className={`rounded-full px-3 py-1 ${!mine ? 'bg-navy text-sand' : 'border bg-white'}`}>
              الكل
            </Link>
            <Link
              href="/tasks?mine=true"
              className={`rounded-full px-3 py-1 ${mine ? 'bg-navy text-sand' : 'border bg-white'}`}
            >
              مهامي
            </Link>
          </div>
        }
      />
      <ErrorNote error={error} />
      <Table head={['المهمة', 'الفريق', 'الأولوية', 'الاستحقاق', 'الحالة', '']} empty="لا توجد مهام مفتوحة">
        {data.items.map((t: any) => (
          <tr key={t.task_id} className="align-top">
            <td className="px-4 py-3">
              <div className="font-medium">
                <bdi>{t.title}</bdi>
              </div>
              {t.details?.preview && <div className="mt-1 max-w-md text-xs text-navy-700">{t.details.preview}</div>}
              {t.details?.conversation_id && (
                <Link href={`/inbox/${t.details.conversation_id}`} className="text-xs text-orange">
                  فتح المحادثة ←
                </Link>
              )}
              {t.record_type === 'APPROVAL' && (
                <Link href={`/approvals/${t.record_id}`} className="text-xs text-orange">
                  فتح طلب الموافقة ←
                </Link>
              )}
              {t.record_type === 'spot_requests' && (
                <Link href={`/rfqs/${t.record_id}`} className="text-xs text-orange">
                  فتح طلب عرض السعر ←
                </Link>
              )}
            </td>
            <td className="px-4 py-3">{t.queue_name_ar}</td>
            <td className="px-4 py-3">
              <Badge v={t.priority} label={PRIORITY_AR[t.priority]} />
            </td>
            <td className={`px-4 py-3 text-xs ${new Date(t.due_at) < new Date() ? 'font-bold text-red-600' : ''}`}>
              {fmtDate(t.due_at)}
            </td>
            <td className="px-4 py-3">
              <Badge v={t.status} />
              {t.escalated && (
                <div className="mt-1">
                  <Badge v="ESCALATED" label="متأخرة — اتصعّدت" />
                </div>
              )}
            </td>
            <td className="px-4 py-3">
              <div className="flex gap-1">
                {(NEXT[t.status] ?? []).map(([to, l]) => (
                  <form key={to} action={moveTask}>
                    <input type="hidden" name="task_id" value={t.task_id} />
                    <input type="hidden" name="row_version" value={t.row_version} />
                    <input type="hidden" name="to" value={to} />
                    <Button tone={to === 'DONE' ? 'primary' : 'ghost'}>{l}</Button>
                  </form>
                ))}
              </div>
            </td>
          </tr>
        ))}
      </Table>
    </>
  );
}
