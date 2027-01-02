import { FlaskConical } from 'lucide-react';
import { Button, Card, Field, PageTitle, Select } from '@/components/ui';
import { simulate } from '@/app/actions';

export const dynamic = 'force-dynamic';
const SAMPLES: [string, string][] = [
  ['+966501110001', 'السلام عليكم'],
  ['+966501110001', 'وين وصلت شحناتي؟'],
  ['+966501110001', 'ابغى حالة الحاوية MSCU1234567'],
  ['+966501110001', 'فواتيري'],
  ['+966501110001', 'ابغى عرض سعر شحن جوي من الرياض لدبي 200 كيلو'],
  ['+966501110002', 'The cargo arrived damaged'],
  ['+966555000999', 'وين شحنتي؟'],
  ['+966501220001', 'السعر 3900 ريال، الترانزيت 2 أيام، صالح حتى 2027-01-15'],
];

export default async function Simulator({
  searchParams,
}: {
  searchParams: Promise<{ result?: string; from?: string; channel?: string }>;
}) {
  const { result, from, channel } = await searchParams;
  const r = result ? JSON.parse(result) : null;
  return (
    <>
      <PageTitle
        icon={FlaskConical}
        title="تجربة رسالة واتساب / إيميل"
        sub="يرسل للنظام نفس اللي يرسله n8n لما تصل رسالة حقيقية — مفيد للعرض على العميل قبل ربط واتساب"
      />
      <div className="grid gap-6 md:grid-cols-2">
        <Card>
          <form action={simulate} className="space-y-4">
            <Field label="القناة" name="channel">
              <Select
                name="channel"
                defaultValue={channel}
                options={[
                  ['WHATSAPP', 'واتساب'],
                  ['EMAIL', 'إيميل'],
                ]}
              />
            </Field>
            <Field label="من (رقم أو إيميل)" name="from" required defaultValue={from ?? '+966501110001'} dir="ltr" />
            <Field label="العنوان (للإيميل)" name="subject" />
            <Field label="الرسالة" name="text">
              <textarea name="text" required rows={4} className="w-full rounded-lg border border-sand-200 p-3 text-sm outline-none transition focus:border-orange focus:ring-3 focus:ring-orange/15" />
            </Field>
            <Button name="send" value="1">
              إرسال
            </Button>
          </form>
          <div className="mt-6 text-xs text-navy-700">
            <div className="mb-2 font-semibold">
              أمثلة جاهزة (أحمد عميل مسجل، +966555000999 غير مسجل، +966501220001 مورد):
            </div>
            <ul className="space-y-1">
              {SAMPLES.map(([f, t]) => (
                <li key={t} dir="auto">
                  <span dir="ltr">{f}</span>: {t}
                </li>
              ))}
            </ul>
          </div>
        </Card>
        <Card>
          <h2 className="mb-3 font-semibold">رد النظام</h2>
          {r ? (
            <>
              <div className="mb-3 flex flex-wrap gap-2 text-xs">
                <span className="rounded bg-navy px-2 py-0.5 text-sand">
                  {r.action === 'REPLY' ? 'رد تلقائي' : r.action === 'ROUTED' ? 'تحويل لموظف' : r.action}
                </span>
                {r.intent && <span className="rounded bg-sand px-2 py-0.5">{r.intent}</span>}
                {r.party_type && <span className="rounded bg-sand px-2 py-0.5">{r.party_type}</span>}
                {r.query_no && <span className="rounded bg-orange/15 px-2 py-0.5 text-orange">{r.query_no}</span>}
              </div>
              <div className="whitespace-pre-wrap rounded-2xl bg-[#dcf8c6] p-4 text-sm text-black shadow">
                {r.reply?.text ?? r.message_ar ?? JSON.stringify(r)}
              </div>
            </>
          ) : (
            <p className="text-sm text-navy-700">أرسل رسالة لتشوف الرد.</p>
          )}
        </Card>
      </div>
    </>
  );
}
