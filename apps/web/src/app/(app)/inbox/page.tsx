import Link from 'next/link';
import { api } from '@/lib/api';
import { Badge, PageTitle, Table } from '@/components/ui';
import { INTENT_AR, fmtDate } from '@/lib/labels';

export const dynamic = 'force-dynamic';
const PARTY: Record<string, string> = { CUSTOMER: 'عميل', SUPPLIER: 'مورد', UNKNOWN: 'غير مسجل' };

export default async function Inbox({ searchParams }: { searchParams: Promise<{ status?: string }> }) {
  const { status } = await searchParams;
  const data = await api(`/v1/m35/conversations${status ? `?status=${status}` : ''}`);
  const tabs: [string | undefined, string][] = [
    [undefined, 'المفتوحة'],
    ['WAITING_STAFF', 'بانتظار موظف'],
    ['WAITING_CUSTOMER', 'بانتظار العميل'],
    ['CLOSED', 'المغلقة'],
  ];
  return (
    <>
      <PageTitle title="صندوق الرسائل" sub="واتساب والإيميل في مكان واحد. الردود التلقائية تظهر بعلامة 🤖" />
      <div className="mb-4 flex gap-2 text-sm">
        {tabs.map(([v, l]) => (
          <Link
            key={l}
            href={v ? `/inbox?status=${v}` : '/inbox'}
            className={`rounded-full px-3 py-1 ${status === v ? 'bg-navy text-sand' : 'bg-white border border-mist/40'}`}
          >
            {l}
          </Link>
        ))}
      </div>
      <Table head={['القناة', 'الطرف', 'النوع', 'آخر رسالة', 'الموضوع', 'الحالة', 'الوقت']} empty="لا توجد محادثات">
        {data.items.map((c: any) => (
          <tr key={c.conversation_id} className="relative cursor-pointer hover:bg-sand/60">
            <td className="px-4 py-3">{c.channel === 'WHATSAPP' ? '🟢 واتساب' : '✉️ إيميل'}</td>
            <td className="px-4 py-3">
              {/* the link covers the whole row (after:inset-0), so a click anywhere on it opens the conversation */}
              <Link
                href={`/inbox/${c.conversation_id}`}
                className="font-medium after:absolute after:inset-0 after:content-[''] hover:text-orange"
              >
                <bdi>{c.display_name ?? c.external_party}</bdi>
              </Link>
              <div className="text-xs text-navy-700" dir="ltr">
                {c.external_party}
              </div>
            </td>
            <td className="px-4 py-3">{PARTY[c.party_type]}</td>
            <td className="max-w-xs truncate px-4 py-3 text-navy-700">{c.last_body}</td>
            <td className="px-4 py-3">{INTENT_AR[c.last_intent] ?? '—'}</td>
            <td className="px-4 py-3">
              <Badge v={c.status} />
            </td>
            <td className="px-4 py-3 text-xs">{fmtDate(c.last_message_at)}</td>
          </tr>
        ))}
      </Table>
    </>
  );
}
