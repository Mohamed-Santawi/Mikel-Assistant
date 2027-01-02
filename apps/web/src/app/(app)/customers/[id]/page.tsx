import { api } from '@/lib/api';
import { Button, Card, ErrorNote, Field, PageTitle, Select, Table } from '@/components/ui';
import { addCustomerContact } from '@/app/actions';

export const dynamic = 'force-dynamic';

export default async function Customer({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ error?: string }>;
}) {
  const { id } = await params;
  const { error } = await searchParams;
  const [c, contacts] = await Promise.all([api(`/v1/m23/customers/${id}`), api(`/v1/m23/customers/${id}/contacts`)]);
  return (
    <>
      <PageTitle back={{ href: '/customers', label: 'العملاء' }} title={c.legal_name_ar} sub={`${c.customer_code} · ${c.legal_name_en}`} />
      <ErrorNote error={error} />
      <h2 className="mb-2 font-semibold">جهات الاتصال</h2>
      <Table
        head={['الاسم', 'الدور', 'الموبايل', 'الإيميل', 'اللغة', 'موافقة واتساب']}
        empty="أضف جهة اتصال عشان العميل يقدر يتابع شحناته على الواتساب"
      >
        {contacts.items.map((x: any) => (
          <tr key={x.contact_id}>
            <td className="px-4 py-3">{x.name}</td>
            <td className="px-4 py-3">{x.role ?? '—'}</td>
            <td className="px-4 py-3" dir="ltr">
              {x.mobile ?? '—'}
            </td>
            <td className="px-4 py-3" dir="ltr">
              {x.email ?? '—'}
            </td>
            <td className="px-4 py-3">{x.language}</td>
            <td className="px-4 py-3">{x.whatsapp_consent === 'GRANTED' ? '✅' : '—'}</td>
          </tr>
        ))}
      </Table>
      <Card className="mt-6">
        <h2 className="mb-4 font-semibold">إضافة جهة اتصال</h2>
        <form action={addCustomerContact.bind(null, id)} className="grid grid-cols-2 gap-4 md:grid-cols-3">
          <Field label="الاسم" name="name" required />
          <Field label="الدور" name="role" />
          <Field label="الموبايل (+9665…)" name="mobile" placeholder="+966501234567" dir="ltr" />
          <Field label="الإيميل" name="email" type="email" dir="ltr" />
          <Field label="اللغة" name="language">
            <Select
              name="language"
              options={[
                ['AR', 'العربية'],
                ['EN', 'English'],
              ]}
            />
          </Field>
          <label className="flex items-center gap-2 text-sm">
            <input type="checkbox" name="whatsapp_consent" /> وافق على التواصل بالواتساب
          </label>
          <div className="col-span-full">
            <Button>حفظ</Button>
          </div>
        </form>
      </Card>
    </>
  );
}
