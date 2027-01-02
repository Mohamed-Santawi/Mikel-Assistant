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
      <PageTitle back={{ href: '/shipments', label: 'الشحنات الجوية' }} title={
          <span className="flex flex-wrap items-center gap-3">
            {j.job_no}
            <Badge v={j.status} />
          </span>
        }
        sub="شحنة جوية"
      />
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
          {(() => {
            const next = j.allowed_transitions.filter((t: string) => t !== 'CANCELLED');
            const canCancel = j.allowed_transitions.includes('CANCELLED');
            const needsApproval = CANCEL_NEEDS_APPROVAL.includes(j.status);
            return (
              <>
                <div className="flex flex-col gap-2">
                  {next.map((to: string) => (
                    <form key={to} action={moveAirJob.bind(null, id)}>
                      <input type="hidden" name="to" value={to} />
                      <input type="hidden" name="row_version" value={j.row_version} />
                      <button className="flex w-full items-center justify-between rounded-lg bg-navy px-4 py-2.5 text-sm font-medium text-sand shadow-[inset_0_-2px_0_rgb(0_0_0/0.25)] transition hover:bg-navy-700 active:scale-[0.98]">
                        <span>نقل إلى: {STATUS_AR[to] ?? to}</span>
                        <span aria-hidden>‹</span>
                      </button>
                    </form>
                  ))}
                  {!next.length && !canCancel && <p className="text-sm text-navy-700">لا توجد خطوات أخرى.</p>}
                </div>

                {canCancel && (
                  <div className="mt-5 border-t border-sand-200 pt-4">
                    {needsApproval && pending ? (
                      <Link
                        href={`/approvals/${pending.approval_id}`}
                        className="block rounded-lg border border-orange/40 bg-orange/8 p-3 text-sm text-orange-600 hover:border-orange"
                      >
                        طلب الإلغاء {pending.approval_no}: {APPROVAL_AR[pending.status]}
                        <span className="mt-0.5 block text-xs text-navy-700">اضغط عشان تتابع الطلب</span>
                      </Link>
                    ) : (
                      <details className="group">
                        <summary className="flex list-none items-center justify-between text-sm font-medium text-red-700 [&::-webkit-details-marker]:hidden">
                          {needsApproval ? 'طلب إلغاء الشحنة' : 'إلغاء الشحنة'}
                          <span className="text-xs text-navy-700 group-open:hidden">اضغط للفتح</span>
                        </summary>
                        <form
                          action={needsApproval ? requestAirJobCancel.bind(null, id) : moveAirJob.bind(null, id)}
                          className="mt-3 space-y-2"
                        >
                          <input type="hidden" name="to" value="CANCELLED" />
                          <input type="hidden" name="row_version" value={j.row_version} />
                          <textarea
                            name="reason"
                            required
                            minLength={3}
                            rows={2}
                            placeholder="سبب الإلغاء"
                            className="w-full rounded-lg border border-sand-200 px-3 py-2 text-sm outline-none transition focus:border-red-400 focus:ring-3 focus:ring-red-100"
                          />
                          <button className="w-full rounded-lg border border-red-200 bg-red-50 px-4 py-2 text-sm font-medium text-red-700 transition hover:bg-red-100 active:scale-[0.98]">
                            {needsApproval ? 'إرسال طلب الإلغاء للموافقة' : 'تأكيد الإلغاء'}
                          </button>
                          {needsApproval && (
                            <p className="text-xs leading-5 text-navy-700">
                              الشحنة محجوزة، فالإلغاء محتاج موافقة مدير الشحن الجوي. الطلب هيظهر في صفحة الموافقات.
                            </p>
                          )}
                        </form>
                      </details>
                    )}
                  </div>
                )}
              </>
            );
          })()}
          <p className="mt-4 text-xs leading-5 text-navy-700">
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
              className="text-sm file:me-3 file:rounded-lg file:border-0 file:bg-navy file:px-3 file:py-2 file:text-sand hover:file:bg-navy-700"
            />
          </label>
          <label className="block">
            <span className="mb-1 block text-navy-700">الاسم</span>
            <input name="title" placeholder="مثلاً: بوليصة الشحن" className="rounded-lg border border-sand-200 bg-white px-3 py-2 outline-none transition focus:border-orange" />
          </label>
          <label className="block">
            <span className="mb-1 block text-navy-700">النوع</span>
            <select name="doc_class" defaultValue="SHIPMENT" className="rounded-lg border border-sand-200 bg-white px-3 py-2 outline-none transition focus:border-orange">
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
