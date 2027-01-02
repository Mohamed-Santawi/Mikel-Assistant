import { FileQuestion } from 'lucide-react';
import Link from 'next/link';
import { api } from '@/lib/api';
import { Badge, Button, Card, ErrorNote, Field, PageTitle, Select, Table } from '@/components/ui';
import { MODE_AR, fmtDate } from '@/lib/labels';
import { createRfq } from '@/app/actions';

export const dynamic = 'force-dynamic';

export default async function Rfqs({ searchParams }: { searchParams: Promise<{ error?: string }> }) {
  const { error } = await searchParams;
  const data = await api('/v1/m24/spot-requests');
  return (
    <>
      <PageTitle
        icon={FileQuestion}
        title="طلبات عروض الأسعار"
        sub="تُرسل تلقائياً لكل مورد ووكيل مسجل لهذا النوع من الشحن، على الواتساب أو الإيميل، وتُقرأ ردودهم تلقائياً"
      />
      <ErrorNote error={error} />
      <Card className="mb-6">
        <h2 className="mb-4 font-semibold">طلب جديد</h2>
        <form action={createRfq} className="grid grid-cols-2 gap-4 md:grid-cols-4">
          <Field label="النوع" name="mode" required>
            <Select name="mode" options={Object.entries(MODE_AR)} />
          </Field>
          <Field label="من (رمز المطار/الميناء)" name="origin" required placeholder="RUH" dir="ltr" />
          <Field label="إلى" name="destination" required placeholder="CAI" dir="ltr" />
          <Field label="مهلة الرد (ساعات)" name="due_hours" type="number" defaultValue="24" />
          <Field label="البضاعة" name="commodity" required placeholder="Spare parts" />
          <Field label="عدد القطع" name="pieces" type="number" />
          <Field label="الوزن (كجم)" name="weight_kg" type="number" />
          <Field label="الحجم (م³)" name="volume_m3" type="number" />
          <Field label="الحاويات" name="containers" placeholder="1x40HC" dir="ltr" />
          <Field label="تاريخ الجاهزية" name="ready_date" type="date" />
          <Field label="Incoterm" name="incoterm" placeholder="FOB" dir="ltr" />
          <Field label="ملاحظات" name="notes" />
          <div className="col-span-full">
            <Button>إرسال الطلب للموردين</Button>
          </div>
        </form>
      </Card>
      <Table head={['الرقم', 'النوع', 'المسار', 'المستلمون', 'العروض', 'آخر موعد', 'الحالة']} empty="لا توجد طلبات بعد">
        {data.items.map((r: any) => (
          <tr key={r.spot_id} className="relative cursor-pointer hover:bg-sand/60">
            <td className="px-4 py-3">
              <Link href={`/rfqs/${r.spot_id}`} className="font-medium hover:text-orange after:absolute after:inset-0 after:content-['']" dir="ltr">
                {r.rfq_no}
              </Link>
            </td>
            <td className="px-4 py-3">{MODE_AR[r.mode]}</td>
            <td className="px-4 py-3" dir="ltr">
              {r.origin} → {r.destination}
            </td>
            <td className="px-4 py-3">{r.recipients}</td>
            <td className="px-4 py-3 font-bold">{r.responses}</td>
            <td className="px-4 py-3 text-xs">{fmtDate(r.due_at)}</td>
            <td className="px-4 py-3">
              <Badge v={r.status} />
            </td>
          </tr>
        ))}
      </Table>
    </>
  );
}
