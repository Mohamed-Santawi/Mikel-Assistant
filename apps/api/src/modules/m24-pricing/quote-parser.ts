/**
 * Reads a supplier's free-text offer (WhatsApp or email, Arabic or English) into amount, currency, transit and validity.
 * Rule based on purpose: predictable, testable, no data leaves the system. Staff confirm before use.
 */
export interface ParsedQuote {
  amount: number | null;
  currency: string | null;
  transit_days: number | null;
  valid_until: string | null;
  confidence: number;
}

const CURRENCY_WORDS: [RegExp, string][] = [
  [/\b(sar|sr)\b|ر\.?\s?س|ريال/i, 'SAR'],
  [/\busd\b|\$|دولار/i, 'USD'],
  [/\beur\b|€|يورو/i, 'EUR'],
  [/\baed\b|درهم/i, 'AED'],
  [/\begp\b|جنيه/i, 'EGP'],
];

export function toWesternDigits(s: string): string {
  return s
    .replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x0660))
    .replace(/[۰-۹]/g, (d) => String(d.charCodeAt(0) - 0x06f0))
    .replace(/٫/g, '.')
    .replace(/٬/g, ',');
}

export function parseQuote(raw: string): ParsedQuote {
  const text = toWesternDigits(raw);
  let amount: number | null = null;
  let currency: string | null = null;
  const cur = '(SAR|SR|USD|EUR|AED|EGP|\\$|€|ر\\.?\\s?س|ريال|دولار|يورو|درهم|جنيه)';
  const num = '(\\d{1,3}(?:[,\\s]\\d{3})+(?:\\.\\d+)?|\\d+(?:\\.\\d+)?)';
  const m = new RegExp(`${cur}\\s*${num}`, 'i').exec(text) ?? new RegExp(`${num}\\s*${cur}`, 'i').exec(text);
  if (m) {
    const [a, b] = /\d/.test(m[1]!) ? [m[1]!, m[2]!] : [m[2]!, m[1]!];
    amount = Number(a.replace(/[,\s]/g, ''));
    currency = CURRENCY_WORDS.find(([re]) => re.test(b))?.[1] ?? null;
  } else {
    const lone = /(?:price|rate|total|السعر|الإجمالي|التكلفة)\D{0,15}(\d+(?:\.\d+)?)/i.exec(text);
    if (lone) amount = Number(lone[1]);
  }
  const t =
    /(\d{1,3})\s*(?:-\s*\d{1,3}\s*)?(?:days?|يوم|أيام|ايام)/i.exec(text) ??
    /(?:transit|ترانزيت|مدة)\D{0,12}(\d{1,3})/i.exec(text);
  const transit_days = t ? Number(t[1]) : null;
  let valid_until: string | null = null;
  const iso = /(?:valid|validity|صالح|صلاحية)[^\d]{0,25}(\d{4})-(\d{2})-(\d{2})/i.exec(text);
  const dmy = /(?:valid|validity|صالح|صلاحية)[^\d]{0,25}(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})/i.exec(text);
  if (iso) valid_until = `${iso[1]}-${iso[2]}-${iso[3]}`;
  else if (dmy) valid_until = `${dmy[3]}-${dmy[2]!.padStart(2, '0')}-${dmy[1]!.padStart(2, '0')}`;
  const confidence = (amount ? 50 : 0) + (currency ? 20 : 0) + (transit_days ? 15 : 0) + (valid_until ? 15 : 0);
  return {
    amount: amount && amount > 0 ? amount : null,
    currency: amount ? currency : null,
    transit_days,
    valid_until,
    confidence,
  };
}
