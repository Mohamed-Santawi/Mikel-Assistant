import { Plane } from 'lucide-react';
import Link from 'next/link';
import { api } from '@/lib/api';
import { Badge, Button, Card, ErrorNote, Field, PageTitle, Select, Table } from '@/components/ui';
import { fmtDate } from '@/lib/labels';
import { createAirJob } from '@/app/actions';

export const dynamic = 'force-dynamic';

export default async function Shipments({ searchParams }: { searchParams: Promise<{ error?: string }> }) {
  const { error } = await searchParams;
  const [jobs, customers] = await Promise.all([
    api('/v1/m01/air-freight-jobs'),
    api('/v1/m23/customers?page_size=200'),
  ]);
  const name = Object.fromEntries(customers.items.map((c: any) => [c.customer_id, c.legal_name_ar]));
  return (
    <>
      <PageTitle
        icon={Plane}
        title="الشحنات الجوية"
        sub="كل شحنة تمشي على مراحل واضحة من الحجز للتسليم، وكل تغيير يتسجّل باسم اللي عمله"
      />
      <ErrorNote error={error} />
      <Card className="mb-6">
        <h2 className="mb-4 font-semibold">شحنة جديدة</h2>
        <form action={createAirJob} className="grid grid-cols-2 gap-4 md:grid-cols-4">
          <Field label="العميل" name="customer_id" required>
            <Select name="customer_id" options={customers.items.map((c: any) => [c.customer_id, c.legal_name_ar])} />
          </Field>
          <Field label="الاتجاه" name="direction">
            <Select
              name="direction"
              options={[
                ['EXPORT', 'تصدير'],
                ['IMPORT', 'استيراد'],
                ['CROSS_TRADE', 'تجارة عابرة'],
              ]}
            />
          </Field>
          <Field label="من (IATA)" name="origin" required placeholder="RUH" dir="ltr" />
          <Field label="إلى (IATA)" name="destination" required placeholder="DXB" dir="ltr" />
          <Field label="نطاق الخدمة" name="service_scope">
            <Select
              name="service_scope"
              options={[
                ['A2A', 'مطار لمطار'],
                ['D2D', 'باب لباب'],
                ['D2A', 'باب لمطار'],
                ['A2D', 'مطار لباب'],
              ]}
            />
          </Field>
          <Field label="تاريخ الجاهزية" name="ready_date" type="date" required />
          <Field label="البضاعة (EN)" name="commodity" required />
          <Field label="عدد القطع" name="pieces" type="number" required />
          <Field label="الوزن الإجمالي (كجم)" name="gross_wt_kg" type="number" required />
          <Field label="الحجم (م³)" name="volume_m3" type="number" required />
          <Field label="الدفع" name="payment_condition">
            <Select
              name="payment_condition"
              options={[
                ['CREDIT', 'آجل'],
                ['PREPAY', 'مقدم'],
              ]}
            />
          </Field>
          <Field label="الوصول المتوقع" name="eta" type="datetime-local" />
          <label className="flex items-center gap-2 text-sm">
            <input type="checkbox" name="is_dg" /> بضاعة خطرة
          </label>
          <div className="col-span-full">
            <Button>إنشاء الشحنة</Button>
          </div>
        </form>
      </Card>
      <Table head={['رقم الشحنة', 'العميل', 'المسار', 'القطع', 'الوزن المحتسب', 'الوصول المتوقع', 'الحالة']}>
        {jobs.items.map((j: any) => (
          <tr key={j.job_id} className="relative cursor-pointer hover:bg-sand/60">
            <td className="px-4 py-3">
              <Link href={`/shipments/${j.job_id}`} className="font-medium hover:text-orange after:absolute after:inset-0 after:content-['']" dir="ltr">
                {j.job_no}
              </Link>
            </td>
            <td className="px-4 py-3">{name[j.customer_id] ?? '—'}</td>
            <td className="px-4 py-3" dir="ltr">
              {j.origin_airport} → {j.dest_airport}
            </td>
            <td className="px-4 py-3">{j.pieces}</td>
            <td className="px-4 py-3">{j.chargeable_wt_kg} كجم</td>
            <td className="px-4 py-3 text-xs">{fmtDate(j.eta)}</td>
            <td className="px-4 py-3">
              <Badge v={j.status} />
            </td>
          </tr>
        ))}
      </Table>
    </>
  );
}
