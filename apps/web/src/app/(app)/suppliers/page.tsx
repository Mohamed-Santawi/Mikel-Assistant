import { Handshake, Star } from 'lucide-react';
import { api } from '@/lib/api';
import { Button, Card, Channel, ErrorNote, Field, PageTitle, Select } from '@/components/ui';
import { MODE_AR } from '@/lib/labels';
import { addSupplierContact, createSupplier } from '@/app/actions';

export const dynamic = 'force-dynamic';

export default async function Suppliers({ searchParams }: { searchParams: Promise<{ error?: string }> }) {
  const { error } = await searchParams;
  const data = await api('/v1/m25/suppliers');
  return (
    <>
      <PageTitle
        icon={Handshake}
        title="الموردون والوكلاء"
        sub="كل جهة اتصال تختار أنواع الشحن اللي تستقبل لها طلبات عروض الأسعار وقناتها المفضلة"
      />
      <ErrorNote error={error} />
      <div className="grid gap-4 md:grid-cols-2">
        {data.items.map((s: any) => (
          <Card key={s.supplier_id}>
            <div className="flex items-start justify-between">
              <div>
                <div className="font-semibold">{s.legal_name_ar}</div>
                <div className="text-xs text-navy-700" dir="ltr">
                  {s.legal_name_en} · {s.country_code} · {s.currency}
                </div>
              </div>
              {s.is_preferred && <span className="inline-flex items-center gap-1 rounded-full bg-orange/12 px-2.5 py-0.5 text-xs font-medium text-orange-600"><Star size={12} className="fill-orange text-orange" />مفضّل</span>}
            </div>
            <ul className="mt-3 space-y-1 text-sm">
              {s.contacts.map((c: any) => (
                <li key={c.contact_id} className="flex justify-between">
                  <span>
                    {c.name} · {c.rfq_modes.map((m: string) => MODE_AR[m]).join('، ')}
                  </span>
                  <span dir="ltr" className="text-xs">
                    <Channel c={c.preferred_channel} text={c.preferred_channel === 'WHATSAPP' ? c.mobile : c.email} />
                  </span>
                </li>
              ))}
            </ul>
            <details className="mt-3 text-sm">
              <summary className="cursor-pointer text-orange">+ جهة اتصال</summary>
              <form action={addSupplierContact} className="mt-3 grid grid-cols-2 gap-3">
                <input type="hidden" name="supplier_id" value={s.supplier_id} />
                <Field label="الاسم" name="name" required />
                <Field label="اللغة" name="language">
                  <Select
                    name="language"
                    options={[
                      ['EN', 'English'],
                      ['AR', 'العربية'],
                    ]}
                  />
                </Field>
                <Field label="الإيميل" name="email" type="email" dir="ltr" />
                <Field label="الموبايل" name="mobile" placeholder="+9715…" dir="ltr" />
                <Field label="القناة" name="preferred_channel">
                  <Select
                    name="preferred_channel"
                    options={[
                      ['EMAIL', 'إيميل'],
                      ['WHATSAPP', 'واتساب'],
                    ]}
                  />
                </Field>
                <label className="flex items-center gap-2">
                  <input type="checkbox" name="whatsapp_consent" /> موافقة واتساب
                </label>
                <div className="col-span-full flex flex-wrap gap-3">
                  {Object.entries(MODE_AR).map(([v, l]) => (
                    <label key={v} className="flex items-center gap-1">
                      <input type="checkbox" name="rfq_modes" value={v} /> {l}
                    </label>
                  ))}
                </div>
                <div className="col-span-full">
                  <Button>حفظ</Button>
                </div>
              </form>
            </details>
          </Card>
        ))}
      </div>
      <Card className="mt-6">
        <h2 className="mb-4 font-semibold">مورد / وكيل جديد</h2>
        <form action={createSupplier} className="grid grid-cols-2 gap-4 md:grid-cols-3">
          <Field label="الاسم بالعربي" name="legal_name_ar" required />
          <Field label="Name in English" name="legal_name_en" required dir="ltr" />
          <Field label="الدولة (رمزين)" name="country_code" required placeholder="SA" dir="ltr" />
          <Field label="الفئة" name="category">
            <Select
              name="category"
              options={[
                ['CARRIER', 'ناقل / وكيل شحن'],
                ['BROKER', 'مخلّص'],
                ['WH_SUPP', 'مستودعات'],
                ['OTHER', 'أخرى'],
              ]}
            />
          </Field>
          <Field label="العملة" name="currency" defaultValue="SAR" dir="ltr" />
          <Field label="مدة السداد (يوم)" name="payment_terms_days" type="number" defaultValue="30" />
          <div className="col-span-full">
            <Button>إضافة</Button>
          </div>
        </form>
      </Card>
    </>
  );
}
