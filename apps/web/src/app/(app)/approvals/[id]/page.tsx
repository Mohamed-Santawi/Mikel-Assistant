import Link from 'next/link';
import { api } from '@/lib/api';
import { Badge, Button, Card, ErrorNote, PageTitle } from '@/components/ui';
import { APPROVAL_AR, APPROVAL_TYPE_AR, DECISION_AR, ROLE_AR, fmtDate } from '@/lib/labels';
import { cancelApproval, decideApproval, resubmitApproval } from '@/app/actions';

export const dynamic = 'force-dynamic';

const RECORD_LINK: Record<string, (id: string) => string> = { AIR_JOB: (id) => `/shipments/${id}` };

export default async function Approval({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ error?: string }>;
}) {
  const { id } = await params;
  const { error } = await searchParams;
  const a = await api(`/v1/m31/wf-approvals/${id}`);
  const link = RECORD_LINK[a.record_type]?.(a.record_id);
  return (
    <>
      <PageTitle
        back={{ href: '/approvals', label: 'الموافقات' }}
        title={
          <span className="flex flex-wrap items-center gap-3">
            {a.approval_no}
            <Badge v={a.status === 'PENDING' ? 'PENDING_APPROVAL' : a.status} label={APPROVAL_AR[a.status]} />
          </span>
        }
        sub={APPROVAL_TYPE_AR[a.approval_type] ?? a.approval_type}
      />
      <ErrorNote error={error} />
      <div className="grid gap-6 md:grid-cols-3">
        <Card className="md:col-span-2">
          <h2 className="mb-3 font-semibold">
            <bdi>{a.title}</bdi>
          </h2>
          <dl className="grid grid-cols-2 gap-3 text-sm">
            <div>
              <dt className="text-navy-700">مقدم الطلب</dt>
              <dd className="font-medium">{a.requested_by_name}</dd>
            </div>
            <div>
              <dt className="text-navy-700">التاريخ</dt>
              <dd className="font-medium">{fmtDate(a.created_at)}</dd>
            </div>
            {a.details?.reason && (
              <div className="col-span-2">
                <dt className="text-navy-700">السبب</dt>
                <dd className="font-medium">{a.details.reason}</dd>
              </div>
            )}
            {Number(a.amount) > 0 && (
              <div>
                <dt className="text-navy-700">المبلغ</dt>
                <dd className="font-medium" dir="ltr">
                  {a.amount} {a.currency}
                </dd>
              </div>
            )}
          </dl>
          {link && (
            <Link href={link} className="mt-4 inline-block text-sm text-orange">
              فتح السجل ←
            </Link>
          )}

          <h3 className="mb-2 mt-6 font-semibold">مسار الموافقة</h3>
          <ol className="space-y-2 text-sm">
            {a.levels.map((l: any) => (
              <li key={l.level} className="flex items-center gap-3 rounded-lg border border-mist/30 p-3">
                <span className="flex h-7 w-7 items-center justify-center rounded-full bg-navy text-xs text-sand">
                  {l.level}
                </span>
                <span className="text-sm font-medium">
                  {ROLE_AR[l.role] ?? l.role}
                </span>
                <span className="flex-1">
                  {l.decision ? (
                    <>
                      <Badge v={l.decision} label={DECISION_AR[l.decision]} />{' '}
                      {a.decisions.find((d: any) => d.level === l.level && d.decision === l.decision)?.user_name}
                      {l.on_behalf_of && (
                        <span className="text-xs text-navy-700">
                          {' '}
                          (بالنيابة عن{' '}
                          {a.decisions.find((d: any) => d.on_behalf_of === l.on_behalf_of)?.on_behalf_of_name})
                        </span>
                      )}
                      {l.comment && <div className="mt-1 text-xs text-navy-700">«{l.comment}»</div>}
                    </>
                  ) : a.status === 'PENDING' && l.level === a.current_level ? (
                    <span className="text-orange">بانتظار القرار</span>
                  ) : (
                    <span className="text-navy-700">—</span>
                  )}
                </span>
              </li>
            ))}
          </ol>
        </Card>

        <Card>
          <h2 className="mb-3 font-semibold">القرار</h2>
          {a.can_decide ? (
            <form action={decideApproval.bind(null, id)} className="space-y-3">
              <input type="hidden" name="row_version" value={a.row_version} />
              <textarea
                name="comment"
                rows={3}
                placeholder="ملاحظة (مطلوبة لو هترفض أو ترجّع)"
                className="w-full rounded-lg border border-mist/50 p-2 text-sm"
              />
              <div className="flex flex-wrap gap-2">
                <Button name="decision" value="APPROVE">
                  موافقة
                </Button>
                <Button name="decision" value="RETURN" tone="ghost">
                  رجّعه للتعديل
                </Button>
                <Button name="decision" value="REJECT" tone="danger">
                  رفض
                </Button>
              </div>
            </form>
          ) : (
            <p className="text-sm text-navy-700">
              {a.status === 'PENDING' ? 'الطلب مستني قرار من صاحب الصلاحية.' : 'الطلب اتقفل.'}
            </p>
          )}
          {a.can_cancel && (
            <form action={cancelApproval.bind(null, id)} className="mt-6 space-y-2 border-t pt-4">
              <input type="hidden" name="row_version" value={a.row_version} />
              <input
                name="reason"
                required
                placeholder="سبب سحب الطلب"
                className="w-full rounded-lg border border-sand-200 px-2.5 py-1.5 outline-none focus:border-orange text-sm"
              />
              <Button tone="ghost">سحب الطلب</Button>
            </form>
          )}
          {a.can_resubmit && (
            <form action={resubmitApproval.bind(null, id)} className="mt-6 border-t pt-4">
              <input type="hidden" name="row_version" value={a.row_version} />
              <p className="mb-2 text-xs text-navy-700">عدّلت اللي المدير طلبه؟ ابعت الطلب تاني.</p>
              <Button>إعادة الإرسال</Button>
            </form>
          )}
        </Card>
      </div>
    </>
  );
}
