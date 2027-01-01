import Link from 'next/link';
import { api, hasRole, me } from '@/lib/api';
import { Badge, Button, Card, ErrorNote, Field, PageTitle, Select, Table } from '@/components/ui';
import { APPROVAL_AR, APPROVAL_TYPE_AR, fmtDate } from '@/lib/labels';
import { createDelegation, revokeDelegation } from '@/app/actions';

export const dynamic = 'force-dynamic';

const TABS: [string, string][] = [
  ['inbox', 'بانتظار قراري'],
  ['mine', 'طلباتي'],
  ['delegations', 'التفويض'],
];

export default async function Approvals({ searchParams }: { searchParams: Promise<{ box?: string; error?: string }> }) {
  const { box = 'inbox', error } = await searchParams;
  const m = await me();
  const tabs = hasRole(m, 'ADM') ? [...TABS, ['all', 'كل الطلبات'] as [string, string]] : TABS;
  return (
    <>
      <PageTitle
        title="الموافقات"
        sub="أي عملية محتاجة موافقة مدير بتيجي هنا؛ صاحب الطلب ما يقدرش يوافق على طلبه، وكل قرار متسجل"
        action={
          <div className="flex gap-2 text-sm">
            {tabs.map(([k, l]) => (
              <Link
                key={k}
                href={`/approvals?box=${k}`}
                className={`rounded-full px-3 py-1 ${box === k ? 'bg-navy text-sand' : 'border bg-white'}`}
              >
                {l}
              </Link>
            ))}
          </div>
        }
      />
      <ErrorNote error={error} />
      {box === 'delegations' ? <Delegations meId={m.user_id} admin={hasRole(m, 'ADM')} /> : <List box={box} />}
    </>
  );
}

async function List({ box }: { box: string }) {
  const data = await api(`/v1/m31/wf-approvals?box=${box}`);
  return (
    <Table head={['الطلب', 'النوع', 'مقدم الطلب', 'المستوى', 'الحالة', 'التاريخ']} empty="مفيش طلبات هنا">
      {data.items.map((a: any) => (
        <tr key={a.approval_id} className="relative cursor-pointer border-t border-mist/20 hover:bg-sand/60">
          <td className="px-4 py-3">
            <Link href={`/approvals/${a.approval_id}`} className="font-medium text-orange after:absolute after:inset-0 after:content-['']">
              {a.approval_no}
            </Link>
            <div className="text-xs">
              <bdi>{a.title}</bdi>
            </div>
          </td>
          <td className="px-4 py-3 text-xs">{APPROVAL_TYPE_AR[a.approval_type] ?? a.approval_type}</td>
          <td className="px-4 py-3">{a.requested_by_name}</td>
          <td className="px-4 py-3 text-xs">
            {a.current_level} / {a.levels.length} <span dir="ltr">({a.levels[a.current_level - 1]?.role})</span>
          </td>
          <td className="px-4 py-3">
            <Badge v={a.status === 'PENDING' ? 'PENDING_APPROVAL' : a.status} label={APPROVAL_AR[a.status]} />
          </td>
          <td className="px-4 py-3 text-xs">{fmtDate(a.created_at)}</td>
        </tr>
      ))}
    </Table>
  );
}

async function Delegations({ meId, admin }: { meId: string; admin: boolean }) {
  const [d, people] = await Promise.all([
    api(`/v1/m31/wf-delegations${admin ? '?all=true' : ''}`),
    api('/v1/core/people'),
  ]);
  const today = new Date().toISOString().slice(0, 10);
  return (
    <>
      <Card className="mb-6">
        <h2 className="mb-1 font-semibold">فوّض حد مكانك</h2>
        <p className="mb-4 text-xs text-navy-700">
          وانت في إجازة: الشخص ده يقدر يوافق على الطلبات اللي محتاجة صلاحياتك، ويتسجل إنه وافق بالنيابة عنك. أقصى مدة 90
          يوم.
        </p>
        <form action={createDelegation} className="grid gap-4 md:grid-cols-4">
          <Field label="المفوَّض" name="delegate">
            <Select
              name="delegate"
              options={people.items.filter((p: any) => p.user_id !== meId).map((p: any) => [p.user_id, p.display_name])}
            />
          </Field>
          <Field label="من" name="valid_from" type="date" defaultValue={today} required />
          <Field label="إلى" name="valid_to" type="date" required />
          <Field label="السبب" name="reason" placeholder="إجازة سنوية" />
          <div className="col-span-full">
            <Button>تفويض</Button>
          </div>
        </form>
      </Card>
      <Table head={['من', 'إلى', 'الفترة', 'السبب', 'الحالة', '']} empty="مفيش تفويضات">
        {d.items.map((x: any) => (
          <tr key={x.delegation_id} className="border-t border-mist/20">
            <td className="px-4 py-3">{x.delegator_name}</td>
            <td className="px-4 py-3">{x.delegate_name}</td>
            <td className="px-4 py-3 text-xs">
              {fmtDate(x.valid_from)} ← {fmtDate(x.valid_to)}
            </td>
            <td className="px-4 py-3 text-xs">{x.reason}</td>
            <td className="px-4 py-3">
              <Badge
                v={x.active ? 'APPROVED' : 'CANCELLED'}
                label={x.revoked_at ? 'ملغي' : x.active ? 'ساري' : 'غير ساري'}
              />
            </td>
            <td className="px-4 py-3">
              {!x.revoked_at && (x.delegator === meId || admin) && (
                <form action={revokeDelegation.bind(null, x.delegation_id)}>
                  <Button tone="ghost">إنهاء</Button>
                </form>
              )}
            </td>
          </tr>
        ))}
      </Table>
    </>
  );
}
