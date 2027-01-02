import { api } from '@/lib/api';
import { Badge, Button, Card, Channel, ErrorNote, PageTitle, Table } from '@/components/ui';
import { MODE_AR, fmtDate, fmtDay } from '@/lib/labels';
import { selectOffer } from '@/app/actions';

export const dynamic = 'force-dynamic';

export default async function Rfq({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ error?: string }>;
}) {
  const { id } = await params;
  const { error } = await searchParams;
  const r = await api(`/v1/m24/spot-requests/${id}`);
  const sh = r.shipment ?? {};
  return (
    <>
      <PageTitle
        back={{ href: '/rfqs', label: 'طلبات عروض الأسعار' }}
        title={
          <span className="flex flex-wrap items-center gap-3">
            {r.rfq_no}
            <Badge v={r.status} />
          </span>
        }
        sub={`${MODE_AR[r.mode]} · ${r.origin} → ${r.destination} · آخر موعد ${fmtDate(r.due_at)}`}
      />
      <ErrorNote error={error} />
      <Card className="mb-6 text-sm">
        <div className="grid grid-cols-2 gap-2 md:grid-cols-4">
          <div>
            <span className="text-navy-700">البضاعة: </span>
            {sh.commodity}
          </div>
          <div>
            <span className="text-navy-700">الوزن: </span>
            {sh.weight_kg ?? '—'} كجم
          </div>
          <div>
            <span className="text-navy-700">الحجم: </span>
            {sh.volume_m3 ?? '—'} م³
          </div>
          <div>
            <span className="text-navy-700">الجاهزية: </span>
            {sh.ready_date ?? '—'}
          </div>
        </div>
      </Card>
      <h2 className="mb-2 font-semibold">العروض المستلمة</h2>
      <Table
        head={['المورد', 'السعر', 'الترانزيت', 'صالح حتى', 'دقة القراءة', 'النص الأصلي', '']}
        empty="لم تصل عروض بعد"
      >
        {r.responses.map((p: any) => {
          const rec = r.recipients.find((x: any) => x.recipient_id === p.recipient_id);
          const chosen = r.selected_response_id === p.response_id;
          return (
            <tr key={p.response_id} className={chosen ? 'bg-emerald-50' : ''}>
              <td className="px-4 py-3 font-medium">{rec?.supplier_name}</td>
              <td className="px-4 py-3 font-bold" dir="ltr">
                {p.amount ? `${p.amount} ${p.currency}` : '—'}
              </td>
              <td className="px-4 py-3">{p.transit_days ? `${p.transit_days} يوم` : '—'}</td>
              <td className="px-4 py-3">{fmtDay(p.valid_until)}</td>
              <td className="px-4 py-3">{Number(p.parse_confidence ?? 0)}٪</td>
              <td className="max-w-xs px-4 py-3 text-xs text-navy-700">{p.raw_text}</td>
              <td className="px-4 py-3">
                {chosen ? (
                  <Badge v="ANSWERED" label="العرض المختار" />
                ) : (
                  r.status === 'REQUESTED' && (
                    <form action={selectOffer.bind(null, id)} className="flex items-center gap-1">
                      <input type="hidden" name="response_id" value={p.response_id} />
                      {!p.amount && (
                        <>
                          <input name="amount" placeholder="السعر" className="w-20 rounded-lg border border-sand-200 px-2.5 py-1.5 outline-none focus:border-orange" />
                          <input name="currency" placeholder="SAR" className="w-14 rounded-lg border border-sand-200 px-2.5 py-1.5 outline-none focus:border-orange" />
                        </>
                      )}
                      <Button>اختيار</Button>
                    </form>
                  )
                )}
              </td>
            </tr>
          );
        })}
      </Table>
      <h2 className="mb-2 mt-8 font-semibold">المستلمون</h2>
      <Table head={['المورد', 'القناة', 'العنوان', 'الحالة', 'وقت الإرسال']}>
        {r.recipients.map((x: any) => (
          <tr key={x.recipient_id}>
            <td className="px-4 py-3">{x.supplier_name}</td>
            <td className="px-4 py-3">
              <Channel c={x.channel} />
            </td>
            <td className="px-4 py-3" dir="ltr">
              {x.address}
            </td>
            <td className="px-4 py-3">
              <Badge v={x.status} />
            </td>
            <td className="px-4 py-3 text-xs">{fmtDate(x.sent_at)}</td>
          </tr>
        ))}
      </Table>
    </>
  );
}
