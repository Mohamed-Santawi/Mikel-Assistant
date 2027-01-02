import { Building2 } from 'lucide-react';
import Link from 'next/link';
import { api } from '@/lib/api';
import { Badge, Button, Card, ErrorNote, Field, PageTitle, Select, Table } from '@/components/ui';
import { createCustomer } from '@/app/actions';

export const dynamic = 'force-dynamic';

export default async function Customers({ searchParams }: { searchParams: Promise<{ q?: string; error?: string }> }) {
  const { q, error } = await searchParams;
  const data = await api(`/v1/m23/customers?page_size=200${q ? `&q=${encodeURIComponent(q)}` : ''}`);
  return (
    <>
      <PageTitle
        icon={Building2}
        title="العملاء"
        sub="أرقام جهات الاتصال هنا هي اللي يتعرف عليها النظام في الواتساب والإيميل"
        action={
          <form className="flex gap-2">
            <input
              name="q"
              defaultValue={q}
              placeholder="بحث بالاسم أو الكود"
              className="rounded-lg border px-3 py-2 text-sm"
            />
            <Button tone="ghost">بحث</Button>
          </form>
        }
      />
      <ErrorNote error={error} />
      <Card className="mb-6">
        <h2 className="mb-4 font-semibold">عميل جديد</h2>
        <form action={createCustomer} className="grid grid-cols-2 gap-4 md:grid-cols-3">
          <Field label="الاسم بالعربي" name="legal_name_ar" required />
          <Field label="Name in English" name="legal_name_en" required dir="ltr" />
          <Field label="الدولة" name="country_code">
            <Select
              name="country_code"
              options={[
                ['SA', 'السعودية'],
                ['EG', 'مصر'],
                ['AE', 'الإمارات'],
                ['JO', 'الأردن'],
              ]}
            />
          </Field>
          <Field label="الرقم الضريبي" name="vat_number" dir="ltr" />
          <Field label="طريقة الدفع" name="payment_type">
            <Select
              name="payment_type"
              options={[
                ['CREDIT', 'آجل'],
                ['CASH', 'نقدي'],
              ]}
            />
          </Field>
          <Field label="لغة التواصل" name="preferred_language">
            <Select
              name="preferred_language"
              options={[
                ['AR', 'العربية'],
                ['EN', 'English'],
              ]}
            />
          </Field>
          <div className="col-span-full">
            <Button>إضافة</Button>
          </div>
        </form>
      </Card>
      <Table head={['الكود', 'الاسم', 'الدولة', 'الدفع', 'الحالة']}>
        {data.items.map((c: any) => (
          <tr key={c.customer_id} className="relative cursor-pointer hover:bg-sand/60">
            <td className="px-4 py-3" dir="ltr">
              {c.customer_code}
            </td>
            <td className="px-4 py-3">
              <Link href={`/customers/${c.customer_id}`} className="font-medium hover:text-orange after:absolute after:inset-0 after:content-['']">
                {c.legal_name_ar}
              </Link>
              <div className="text-xs text-navy-700" dir="ltr">
                {c.legal_name_en}
              </div>
            </td>
            <td className="px-4 py-3">{c.country_code}</td>
            <td className="px-4 py-3">{c.payment_type === 'CREDIT' ? 'آجل' : 'نقدي'}</td>
            <td className="px-4 py-3">
              <Badge v={c.lifecycle_status} />
            </td>
          </tr>
        ))}
      </Table>
    </>
  );
}
