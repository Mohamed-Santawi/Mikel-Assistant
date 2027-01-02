import { api } from '@/lib/api';
import { Badge, Button, Card, ErrorNote, PageTitle } from '@/components/ui';
import { INTENT_AR, fmtDate } from '@/lib/labels';
import { closeConversation, replyToConversation } from '@/app/actions';

export const dynamic = 'force-dynamic';
const TICK: Record<string, string> = { QUEUED: '🕓', SENT: '✓', DELIVERED: '✓✓', READ: '✓✓ قُرئت', FAILED: '⚠️ فشل' };

export default async function Conversation({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ error?: string }>;
}) {
  const { id } = await params;
  const { error } = await searchParams;
  const c = await api(`/v1/m35/conversations/${id}`);
  return (
    <>
      <PageTitle
        back={{ href: '/inbox', label: 'صندوق الرسائل' }}
        title={<bdi>{c.display_name ?? c.external_party}</bdi>}
        sub={
          <>
            {c.channel === 'WHATSAPP' ? 'واتساب' : 'إيميل'} · <bdi dir="ltr">{c.external_party}</bdi>
          </>
        }
        action={
          <div className="flex items-center gap-2">
            <Badge v={c.status} />
            <form action={closeConversation.bind(null, id)}>
              <Button tone="ghost">إغلاق المحادثة</Button>
            </form>
          </div>
        }
      />
      <ErrorNote error={error} />
      <Card className="space-y-3">
        {c.messages.map((m: any) => (
          <div key={m.message_id} className={`flex ${m.direction === 'IN' ? 'justify-start' : 'justify-end'}`}>
            <div
              className={`max-w-[75%] rounded-2xl px-4 py-2 text-sm animate-rise ${m.direction === 'IN' ? 'rounded-tr-sm bg-sand' : m.is_auto ? 'rounded-tl-sm bg-navy text-sand' : 'rounded-tl-sm bg-orange text-white'}`}
            >
              {m.subject && <div className="mb-1 text-xs font-semibold opacity-80">{m.subject}</div>}
              <div className="whitespace-pre-wrap">{m.body}</div>
              <div className="mt-1 flex justify-between gap-4 text-[11px] opacity-70">
                <span>{m.direction === 'IN' ? (INTENT_AR[m.intent] ?? '') : m.is_auto ? 'رد تلقائي من البوت' : 'موظف'}</span>
                <span>
                  {fmtDate(m.created_at)} {m.direction === 'OUT' ? (TICK[m.delivery_status] ?? '') : ''}
                </span>
              </div>
            </div>
          </div>
        ))}
      </Card>
      <Card className="mt-4">
        {!c.window_open && (
          <p className="mb-3 rounded bg-orange/10 p-2 text-xs text-orange">
            مرّت 24 ساعة على آخر رسالة من العميل: الرد سيُرسل كقالب واتساب معتمد (ea_followup_v1).
          </p>
        )}
        <form action={replyToConversation.bind(null, id)} className="flex gap-3">
          <textarea
            name="text"
            required
            rows={3}
            placeholder="اكتب ردك…"
            className="flex-1 rounded-lg border border-sand-200 p-3 text-sm outline-none transition focus:border-orange focus:ring-3 focus:ring-orange/15"
          />
          <div className="self-end">
            <Button>إرسال</Button>
          </div>
        </form>
      </Card>
    </>
  );
}
