import Link from 'next/link';
import { api } from '@/lib/api';
import { Badge, Button, Card, ErrorNote, PageTitle } from '@/components/ui';
import { APPROVAL_AR, DOC_CLASS_AR, STATUS_AR, fmtDate, fmtSize } from '@/lib/labels';
import { moveAirJob, requestAirJobCancel, uploadDocument } from '@/app/actions';

/** After booking, cancelling needs the Air Freight Manager's approval (FR-AF-016). */
const CANCEL_NEEDS_APPROVAL = ['BOOKED', 'RECEIVED'];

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
  const [j, docs, approvals] = await Promise.all([
    api(`/v1/m01/air-freight-jobs/${id}`),
    api(`/v1/m30/doc-documents?record_type=AIR_JOB&record_id=${id}`),
    api(`/v1/m31/wf-approvals?box=all&record_id=${id}`),
  ]);
  const pending = approvals.items.find((a: any) => a.status === 'PENDING' || a.status === 'RETURNED');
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
            {j.allowed_transitions.map((to: string) =>
              to === 'CANCELLED' && CANCEL_NEEDS_APPROVAL.includes(j.status) ? (
                pending ? (
                  <Link
                    key={to}
                    href={`/approvals/${pending.approval_id}`}
                    className="rounded-lg bg-orange/10 p-2 text-sm text-orange"
                  >
                    طلب الإلغاء {pending.approval_no}: {APPROVAL_AR[pending.status]} ←
                  </Link>
                ) : (
                  <form key={to} action={requestAirJobCancel.bind(null, id)} className="flex gap-2">
                    <input type="hidden" name="row_version" value={j.row_version} />
                    <input
                      name="reason"
                      required
                      minLength={3}
                      placeholder="سبب الإلغاء"
                      className="flex-1 rounded border px-2 text-sm"
                    />
                    <Button tone="danger">طلب إلغاء (يحتاج موافقة)</Button>
                  </form>
                )
              ) : (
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
              ),
            )}
            {!j.allowed_transitions.length && <p className="text-sm text-navy-700">لا توجد خطوات أخرى.</p>}
          </div>
          <p className="mt-4 text-xs text-navy-700">
            العميل يقدر يسأل عن الشحنة على الواتساب برقمها ويوصله الرد بالحالة الجديدة فوراً.
          </p>
        </Card>
      </div>

      <Card className="mt-6">
        <h2 className="mb-3 font-semibold">المستندات</h2>
        <form
          action={uploadDocument.bind(null, `/shipments/${id}`)}
          className="mb-4 flex flex-wrap items-end gap-3 text-sm"
        >
          <input type="hidden" name="record_type" value="AIR_JOB" />
          <input type="hidden" name="record_id" value={id} />
          <label className="block">
            <span className="mb-1 block text-navy-700">الملف (PDF، صور، Word، Excel — حتى 20 ميجا)</span>
            <input
              type="file"
              name="file"
              required
              accept=".pdf,.jpg,.jpeg,.png,.webp,.docx,.xlsx"
              className="text-sm"
            />
          </label>
          <label className="block">
            <span className="mb-1 block text-navy-700">الاسم</span>
            <input name="title" placeholder="مثلاً: بوليصة الشحن" className="rounded border px-2 py-1" />
          </label>
          <label className="block">
            <span className="mb-1 block text-navy-700">النوع</span>
            <select name="doc_class" defaultValue="SHIPMENT" className="rounded border px-2 py-1">
              {Object.entries(DOC_CLASS_AR).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
          </label>
          <Button>رفع</Button>
        </form>
        {docs.items.length === 0 ? (
          <p className="text-sm text-navy-700">مفيش مستندات لسه.</p>
        ) : (
          <ul className="divide-y divide-mist/20 text-sm">
            {docs.items.map((d: any) => (
              <li key={d.document_id} className="flex items-center gap-3 py-2">
                <a href={`/documents/${d.document_id}`} target="_blank" className="font-medium text-orange">
                  {d.title}
                </a>
                <span className="text-xs text-navy-700" dir="ltr">
                  {d.file_name} · {fmtSize(d.size_bytes)} · v{d.version_no}
                </span>
                <span className="text-xs">{DOC_CLASS_AR[d.doc_class]}</span>
                {d.status === 'SUPERSEDED' && <Badge v="SUPERSEDED" label="نسخة قديمة" />}
                <span className="mr-auto text-xs text-navy-700">
                  {d.created_by_name} · {fmtDate(d.created_at)}
                </span>
              </li>
            ))}
          </ul>
        )}
      </Card>
    </>
  );
}
