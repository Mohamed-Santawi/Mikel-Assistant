import { toWesternDigits } from '../m24-pricing/quote-parser';

/**
 * Message understanding for WhatsApp and email (Arabic — Gulf and Egyptian — and English).
 * Rule based: references found by pattern, intent by weighted keywords. Deterministic and unit tested;
 * an LLM step can be added in n8n later for the OTHER bucket without changing this contract.
 */
export type Intent =
  | 'SHIPMENT_STATUS'
  | 'INVOICE'
  | 'QUOTE_REQUEST'
  | 'QUOTE_STATUS'
  | 'BOOKING_REQUEST'
  | 'COMPLAINT'
  | 'DOCUMENTS'
  | 'HUMAN'
  | 'GREETING'
  | 'SUPPLIER_QUOTE'
  | 'OTHER';

export interface Refs {
  jobNos: string[];
  awbs: string[];
  containers: string[];
  bls: string[];
  invoiceNos: string[];
  quotationNos: string[];
  rfqNos: string[];
}
export interface Classification {
  intent: Intent;
  language: 'AR' | 'EN';
  refs: Refs;
  score: number;
}

export function normalizeArabic(s: string): string {
  return toWesternDigits(s)
    .replace(/[\u064B-\u0652\u0640]/g, '') // harakat and tatweel
    .replace(/[إأآ]/g, 'ا')
    .replace(/ى/g, 'ي')
    .replace(/ة/g, 'ه')
    .replace(/ؤ/g, 'و')
    .replace(/ئ/g, 'ي');
}

const uniq = (a: string[]) => [...new Set(a)];

export function extractRefs(text: string): Refs {
  const t = toWesternDigits(text).toUpperCase();
  const jobNos = uniq(t.match(/\bEA-(?:AF|OF|RF)-\d{4}-\d{5}\b/g) ?? []);
  const invoiceNos = uniq(t.match(/\bEA-INV-\d{4}-\d{5}\b/g) ?? []);
  const quotationNos = uniq(t.match(/\bQT-[A-Z]{2}-\d{4}-\d{5}\b/g) ?? []);
  const rfqNos = uniq(t.match(/\bRFQ-\d{4}-\d{5}\b/g) ?? []);
  const containers = uniq((t.match(/\b[A-Z]{3}U\s?\d{7}\b/g) ?? []).map((c) => c.replace(/\s/g, '')));
  const awbs = uniq((t.match(/\b\d{3}[-\s]?\d{8}\b/g) ?? []).map((a) => a.replace(/\D/g, '')));
  const bls = uniq(
    (t.match(/\b(?:B\/?L|BL|بوليصه|بوليصة)\s*(?:NO\.?|#|رقم)?\s*([A-Z]{4}\d{6,10})\b/g) ?? []).map((m) =>
      m.replace(/.*?([A-Z]{4}\d{6,10})$/, '$1'),
    ),
  );
  return { jobNos, awbs, containers, bls, invoiceNos, quotationNos, rfqNos };
}

const KEYWORDS: Record<Exclude<Intent, 'OTHER' | 'SUPPLIER_QUOTE'>, (string | RegExp)[]> = {
  SHIPMENT_STATUS: [
    'وش صار علي',
    'وش وضع',
    'وين وصلت',
    'متي توصل',
    'وصلت ولا لا',
    'وين الشحنه',
    'شحنه',
    'الشحنه',
    'شحنتي',
    'حاله',
    'تتبع',
    'وين',
    'فين',
    'وصلت',
    'متي توصل',
    'امتي',
    'موعد الوصول',
    'وصول',
    'track',
    'tracking',
    'status',
    'where is',
    'eta',
    'arrived',
    'delivered',
    'shipment',
    'container',
    'awb',
  ],
  INVOICE: [
    'فاتوره',
    'الفاتوره',
    'فواتير',
    'كشف حساب',
    'مستحقات',
    'المبلغ المستحق',
    'دفع',
    'سداد',
    'invoice',
    'invoices',
    'statement',
    'payment',
    'balance',
    'due amount',
  ],
  QUOTE_REQUEST: [
    'كم السعر',
    'كم تكلف',
    'كم بيكلف',
    'وش السعر',
    'بكم الشحن',
    'عرض سعر',
    'تسعيره',
    'سعر',
    'اسعار',
    'بكم',
    'كم التكلفه',
    'كم سعر',
    'تكلفه',
    'quote',
    'quotation',
    'price',
    'rate',
    'rates',
    'cost',
    'how much',
  ],
  QUOTE_STATUS: ['حاله العرض', 'عرض السعر حقي', 'العرض اللي', 'quotation status', 'my quote'],
  BOOKING_REQUEST: [
    'ودي اشحن',
    'ابي اشحن',
    'ابي احجز',
    'ابغي احجز',
    'نبي نشحن',
    'حجز',
    'احجز',
    'ابغي اشحن',
    'ابي اشحن',
    'عايز اشحن',
    'عاوز اشحن',
    'نبغي نشحن',
    'شحن جديد',
    'book',
    'booking',
    'new shipment',
    'want to ship',
    'pickup',
  ],
  COMPLAINT: [
    'شكوي',
    'مشكله',
    'تاخير',
    'متاخر',
    'تالف',
    'تلف',
    'ناقص',
    'خربان',
    'زعلان',
    'سيء',
    'complaint',
    'problem',
    'issue',
    'delay',
    'delayed',
    'damaged',
    'missing',
    'broken',
    'bad service',
  ],
  DOCUMENTS: [
    'مستند',
    'مستندات',
    'بوليصه',
    'شهاده',
    'اذن تسليم',
    'نسخه',
    'document',
    'documents',
    'copy',
    'delivery order',
    'certificate',
    'pod',
  ],
  HUMAN: [
    'ابي احد يكلمني',
    'كلموني',
    'اتصلوا علي',
    'ابي اكلم احد',
    'موظف',
    'شخص',
    'احد يكلمني',
    'حد يكلمني',
    'اكلم حد',
    'ابي اكلم',
    'عايز اكلم',
    'خدمه العملاء',
    'agent',
    'human',
    'representative',
    'call me',
    'speak to',
  ],
  GREETING: [
    /^(السلام عليكم|سلام|مرحبا|مرحبه|اهلا|هلا|صباح الخير|مساء الخير|hi|hello|hey|good (morning|evening))[\s!.،,]*$/i,
  ],
};

export function classify(text: string, opts: { isSupplier?: boolean } = {}): Classification {
  const refs = extractRefs(text);
  const language: 'AR' | 'EN' = /[\u0600-\u06FF]/.test(text) ? 'AR' : 'EN';
  const n = normalizeArabic(text).toLowerCase().trim();
  if (opts.isSupplier || refs.rfqNos.length) return { intent: 'SUPPLIER_QUOTE', language, refs, score: 100 };

  const scores: Partial<Record<Intent, number>> = {};
  for (const [intent, words] of Object.entries(KEYWORDS) as [Intent, (string | RegExp)[]][]) {
    for (const w of words) {
      const hit = typeof w === 'string' ? n.includes(normalizeArabic(w).toLowerCase()) : w.test(n);
      if (hit) scores[intent] = (scores[intent] ?? 0) + (typeof w === 'string' && w.includes(' ') ? 3 : 2);
    }
  }
  if (refs.jobNos.length || refs.awbs.length || refs.containers.length || refs.bls.length)
    scores.SHIPMENT_STATUS = (scores.SHIPMENT_STATUS ?? 0) + 5;
  if (refs.invoiceNos.length) scores.INVOICE = (scores.INVOICE ?? 0) + 6;
  if (refs.quotationNos.length) scores.QUOTE_STATUS = (scores.QUOTE_STATUS ?? 0) + 6;
  // A complaint or a request for a person wins over a status question in the same message.
  if (scores.COMPLAINT) scores.COMPLAINT += 3;
  if (scores.HUMAN) scores.HUMAN += 4;
  // "price of my shipment" is a quote; "status of my quotation" is not a new quote request
  if (scores.QUOTE_STATUS && scores.QUOTE_REQUEST) scores.QUOTE_REQUEST -= 2;

  const best = (Object.entries(scores) as [Intent, number][]).sort((a, b) => b[1] - a[1])[0];
  if (!best || best[1] <= 0) return { intent: 'OTHER', language, refs, score: 0 };
  return { intent: best[0], language, refs, score: best[1] };
}
