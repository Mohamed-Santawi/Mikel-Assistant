import { api } from '@/lib/api';
import { Badge, Button, Card, ErrorNote, PageTitle } from '@/components/ui';
import { STATUS_AR, fmtDate } from '@/lib/labels';
import { moveAirJob } from '@/app/actions';

export const dynamic = 'force-dynamic';

export default async function Job({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ error?: string }>;
}) {
  const { id } = await params;
  const { error } = await searchParams;
  const j = await api(`/v1/m01/air-freight-jobs/${id}`);
  const rows: [string, React.ReactNode][] = [
    [
      'المسار',
      <span dir="ltr">
        {j.origin_airport} → {j.dest_airport}
      </span>,
    ],
    ['البضاعة', j.commodity_en],
    ['القطع', j.pieces],
    ['الوزن الإجمالي', `${j.gross_wt_kg} كجم`],
    ['الوزن الحجمي', `${j.vol_wt_kg} كجم`],
    ['الوزن المحتسب', `${j.chargeable_wt_kg} كجم`],
    ['المغادرة المتوقعة', fmtDate(j.etd)],
    ['المغادرة الفعلية', fmtDate(j.atd)],
    ['الوصول المتوقع', fmtDate(j.eta)],
    ['الوصول الفعلي', fmtDate(j.ata)],
    ['التسليم', fmtDate(j.delivered_at)],
    ['إيقاف ائتماني', j.credit_hold ? 'نعم' : 'لا'],
  ];
  return (
    <>
      <PageTitle back={{ href: '/shipments', label: 'الشحنات الجوية' }} title={j.job_no} sub="شحنة جوية" action={<Badge v={j.status} />} />
      <ErrorNote error={error} />
      <div className="grid gap-6 md:grid-cols-3">
        <Card className="md:col-span-2">
          <dl className="grid grid-cols-2 gap-3 text-sm">
            {rows.map(([k, v]) => (
              <div key={k}>
                <dt className="text-navy-700">{k}</dt>
                <dd className="font-medium">{v}</dd>
              </div>
            ))}
          </dl>
        </Card>
        <Card>
          <h2 className="mb-3 font-semibold">الخطوة التالية</h2>
          <div className="flex flex-col gap-2">
            {j.allowed_transitions.map((to: string) => (
              <form key={to} action={moveAirJob.bind(null, id)} className="flex gap-2">
                <input type="hidden" name="to" value={to} />
                <input type="hidden" name="row_version" value={j.row_version} />
                {to === 'CANCELLED' && (
                  <input
                    name="reason"
                    required
                    placeholder="سبب الإلغاء"
                    className="flex-1 rounded border px-2 text-sm"
                  />
                )}
                <Button tone={to === 'CANCELLED' ? 'danger' : 'primary'}>{STATUS_AR[to] ?? to}</Button>
              </form>
            ))}
            {!j.allowed_transitions.length && <p className="text-sm text-navy-700">لا توجد خطوات أخرى.</p>}
          </div>
          <p className="mt-4 text-xs text-navy-700">
            العميل يقدر يسأل عن الشحنة على الواتساب برقمها ويوصله الرد بالحالة الجديدة فوراً.
          </p>
        </Card>
      </div>
    </>
  );
}
