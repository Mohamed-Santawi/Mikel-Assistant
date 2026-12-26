import type { ShipmentSummary } from '../shipment-summary';
import type { InvoiceSummary } from '../m20-billing/m20.module';

/** Customer-facing texts. Neutral Arabic that reads naturally for Saudi and Egyptian customers. */
export type Lang = 'AR' | 'EN';

const STATUS: Record<string, [string, string]> = {
  DRAFT: ['تم استلام طلب الشحن', 'Shipment request received'],
  CONFIRMED: ['تم تأكيد الطلب', 'Order confirmed'],
  PLANNED: ['تم جدولة الرحلة', 'Trip planned'],
  BOOKED: ['تم حجز الشحنة', 'Space booked'],
  RECEIVED: ['تم استلام البضاعة في المستودع', 'Cargo received at the warehouse'],
  LOADED: ['تم تحميل البضاعة', 'Cargo loaded'],
  DEPARTED: ['غادرت الشحنة', 'Departed'],
  IN_TRANSIT: ['الشحنة في الطريق', 'In transit'],
  ARRIVED: ['وصلت الشحنة', 'Arrived'],
  CLEARED: ['تم التخليص الجمركي', 'Customs cleared'],
  DELIVERED: ['تم التسليم', 'Delivered'],
  OPS_CLOSED: ['اكتملت العمليات', 'Operations completed'],
  INVOICED: ['تم إصدار الفاتورة', 'Invoiced'],
  CLOSED: ['مغلقة', 'Closed'],
  CANCELLED: ['ملغاة', 'Cancelled'],
};
const MODE: Record<string, [string, string]> = { AIR: ['جوي', 'Air'], OCEAN: ['بحري', 'Ocean'], ROAD: ['بري', 'Road'] };
const INV_STATUS: Record<string, [string, string]> = {
  ISSUED: ['صادرة', 'issued'],
  CLEARED: ['معتمدة من الزكاة', 'cleared'],
  POSTED: ['مرحّلة', 'posted'],
  PAID: ['مدفوعة', 'paid'],
  PENDING_APPROVAL: ['قيد الاعتماد', 'pending approval'],
};
const pick = (l: Lang, p: [string, string]) => (l === 'AR' ? p[0] : p[1]);
const d = (x: Date | string | null) => (x ? new Date(x).toISOString().slice(0, 10) : null);
const sign = (l: Lang) => (l === 'AR' ? '\n— إيرلي أرايف' : '\n— Early Arrive');

export function shipmentLine(l: Lang, s: ShipmentSummary): string {
  const st = STATUS[s.status] ? pick(l, STATUS[s.status]!) : s.status;
  const mode = MODE[s.mode] ? pick(l, MODE[s.mode]!) : s.mode;
  const when = s.delivered_at
    ? l === 'AR'
      ? `تاريخ التسليم ${d(s.delivered_at)}`
      : `delivered ${d(s.delivered_at)}`
    : s.ata
      ? l === 'AR'
        ? `وصلت ${d(s.ata)}`
        : `arrived ${d(s.ata)}`
      : s.eta
        ? l === 'AR'
          ? `الوصول المتوقع ${d(s.eta)}`
          : `ETA ${d(s.eta)}`
        : '';
  return l === 'AR'
    ? `• ${s.job_no} (${mode}) من ${s.origin} إلى ${s.destination}: ${st}${when ? '، ' + when : ''}`
    : `• ${s.job_no} (${mode}) ${s.origin} → ${s.destination}: ${st}${when ? ', ' + when : ''}`;
}

export const R = {
  menu: (l: Lang, name?: string) =>
    l === 'AR'
      ? `أهلاً ${name ?? ''} 👋 كيف نقدر نخدمك؟\n1) حالة شحنة: أرسل رقم الشحنة أو بوليصة الشحن أو رقم الحاوية\n2) فاتورة: أرسل رقم الفاتورة أو اكتب "فواتيري"\n3) عرض سعر جديد: اكتب "عرض سعر" مع التفاصيل\n4) التحدث مع موظف: اكتب "موظف"${sign(l)}`
      : `Hello ${name ?? ''} 👋 How can we help?\n1) Shipment status: send the job, AWB, B/L or container number\n2) Invoice: send the invoice number or write "my invoices"\n3) New quote: write "quote" with the details\n4) Talk to a person: write "agent"${sign(l)}`,

  shipments: (l: Lang, list: ShipmentSummary[]) =>
    (l === 'AR'
      ? list.length === 1
        ? 'حالة شحنتك:\n'
        : `حالة شحناتك (${list.length}):\n`
      : list.length === 1
        ? 'Your shipment:\n'
        : `Your shipments (${list.length}):\n`) +
    list.map((s) => shipmentLine(l, s)).join('\n') +
    (l === 'AR' ? '\nلأي استفسار إضافي رد على هذه الرسالة.' : '\nReply to this message for anything else.') +
    sign(l),

  noActiveShipments: (l: Lang) =>
    l === 'AR'
      ? `ما عندك شحنات نشطة حالياً. إذا تسأل عن شحنة معيّنة أرسل رقمها (رقم الشحنة أو البوليصة أو الحاوية).${sign(l)}`
      : `You have no active shipments. For a specific one, send its job, AWB, B/L or container number.${sign(l)}`,

  invoice: (l: Lang, i: InvoiceSummary) => {
    const st = INV_STATUS[i.status] ? pick(l, INV_STATUS[i.status]!) : i.status;
    return l === 'AR'
      ? `الفاتورة ${i.invoice_number} بتاريخ ${d(i.invoice_date)}\nالإجمالي: ${i.total_amount} ${i.currency_code}\nتاريخ الاستحقاق: ${d(i.due_date)}\nالحالة: ${st}${sign(l)}`
      : `Invoice ${i.invoice_number} dated ${d(i.invoice_date)}\nTotal: ${i.total_amount} ${i.currency_code}\nDue: ${d(i.due_date)}\nStatus: ${st}${sign(l)}`;
  },

  openInvoices: (l: Lang, list: InvoiceSummary[]) =>
    list.length === 0
      ? l === 'AR'
        ? `ما عليك فواتير مستحقة حالياً. شكراً لك!${sign(l)}`
        : `You have no open invoices. Thank you!${sign(l)}`
      : (l === 'AR' ? `فواتيرك المفتوحة (${list.length}):\n` : `Your open invoices (${list.length}):\n`) +
        list
          .map(
            (i) =>
              `• ${i.invoice_number}: ${i.total_amount} ${i.currency_code} — ${l === 'AR' ? 'الاستحقاق' : 'due'} ${d(i.due_date)}`,
          )
          .join('\n') +
        sign(l),

  quotation: (
    l: Lang,
    q: { quotation_no: string; status: string; valid_until: Date; total_excl_vat: string; currency_code: string },
  ) =>
    l === 'AR'
      ? `عرض السعر ${q.quotation_no}: الحالة ${q.status}، الإجمالي قبل الضريبة ${q.total_excl_vat} ${q.currency_code}، صالح حتى ${d(q.valid_until)}.${sign(l)}`
      : `Quotation ${q.quotation_no}: ${q.status}, total excl. VAT ${q.total_excl_vat} ${q.currency_code}, valid until ${d(q.valid_until)}.${sign(l)}`,

  refNotFound: (l: Lang, ref: string, queryNo: string, minutes: number) =>
    l === 'AR'
      ? `ما لقينا ${ref} على حسابك. حوّلنا طلبك للفريق المختص وبيتواصلون معك خلال ${minutes} دقيقة تقريباً.\nرقم الطلب: ${queryNo}${sign(l)}`
      : `We could not find ${ref} on your account. Your request went to the team and they will contact you within about ${minutes} minutes.\nRequest no.: ${queryNo}${sign(l)}`,

  routed: (l: Lang, intent: string, queryNo: string, minutes: number) => {
    const ar: Record<string, string> = {
      QUOTE_REQUEST: 'استلمنا طلب عرض السعر 👍 فريق المبيعات بيجهز لك العرض',
      BOOKING_REQUEST: 'استلمنا طلب الحجز 👍 فريق العمليات بيتواصل معك لتأكيد التفاصيل',
      COMPLAINT: 'نعتذر عن الإزعاج 🙏 تم تسجيل ملاحظتك وتحويلها لمشرف خدمة العملاء',
      DOCUMENTS: 'استلمنا طلب المستندات، الفريق بيرسلها لك',
      INVOICE: 'استلمنا استفسارك عن الفواتير، فريق المالية بيتواصل معك',
      SHIPMENT_STATUS: 'استلمنا استفسارك، فريق العمليات بيرد عليك',
      HUMAN: 'تم تحويلك لأحد موظفينا',
    };
    const en: Record<string, string> = {
      QUOTE_REQUEST: 'We received your quote request 👍 Our sales team is preparing it',
      BOOKING_REQUEST: 'We received your booking request 👍 Operations will contact you to confirm the details',
      COMPLAINT: 'We are sorry for the trouble 🙏 Your feedback went to a customer service supervisor',
      DOCUMENTS: 'We received your document request; the team will send it',
      INVOICE: 'We received your invoice question; finance will contact you',
      SHIPMENT_STATUS: 'We received your question; operations will reply',
      HUMAN: 'You are being connected to one of our team',
    };
    return l === 'AR'
      ? `${ar[intent] ?? 'استلمنا رسالتك وتم تحويلها للفريق المختص'}، والرد خلال ${minutes} دقيقة تقريباً.\nرقم الطلب: ${queryNo}${sign(l)}`
      : `${en[intent] ?? 'We received your message and passed it to the right team'}; expect a reply within about ${minutes} minutes.\nRequest no.: ${queryNo}${sign(l)}`;
  },

  alreadyWithTeam: (l: Lang, queryNo: string) =>
    l === 'AR'
      ? `طلبك رقم ${queryNo} عند الفريق وأضفنا رسالتك له، بيتواصلون معك قريباً.${sign(l)}`
      : `Your request ${queryNo} is with the team and we added your message to it; they will be in touch shortly.${sign(l)}`,

  unknownSender: (l: Lang, queryNo: string) =>
    l === 'AR'
      ? `أهلاً بك في إيرلي أرايف 👋 رقمك/بريدك غير مسجل لدينا، فريق المبيعات بيتواصل معك قريباً.\nرقم الطلب: ${queryNo}${sign(l)}`
      : `Welcome to Early Arrive 👋 This number/email is not registered with us; our sales team will contact you shortly.\nRequest no.: ${queryNo}${sign(l)}`,

  verifyFirst: (l: Lang, queryNo: string) =>
    l === 'AR'
      ? `حرصاً على خصوصية بياناتك، نعطي تفاصيل الشحنات والفواتير للأرقام المسجلة فقط. حوّلنا طلبك لخدمة العملاء للتحقق والتواصل معك.\nرقم الطلب: ${queryNo}${sign(l)}`
      : `To protect your data we share shipment and invoice details only with registered contacts. Customer service will verify you and get back to you.\nRequest no.: ${queryNo}${sign(l)}`,

  supplierThanks: (l: Lang, rfqNo: string) =>
    l === 'AR'
      ? `شكراً لك، استلمنا عرضك على ${rfqNo} وسيتم مراجعته.${sign(l)}`
      : `Thank you, we received your offer for ${rfqNo}; we will review it.${sign(l)}`,

  supplierNoRfq: (l: Lang) =>
    l === 'AR'
      ? `شكراً لرسالتك. ما لقينا طلب عرض سعر مفتوح مرتبط بها؛ فريق المشتريات بيتواصل معك.${sign(l)}`
      : `Thank you. We found no open RFQ for this message; our procurement team will contact you.${sign(l)}`,
};
