import { describe, expect, it } from 'vitest';
import { classify, extractRefs } from '../src/modules/m35-automation/classifier';
import { normalizeAddress } from '../src/modules/m35-automation/address';

describe('extractRefs', () => {
  it('finds job, AWB, container, invoice, quotation and RFQ numbers', () => {
    const r = extractRefs(
      'شحنتي EA-AF-2027-00012 بوليصة 065-12345678 حاوية MSCU1234567 فاتورة EA-INV-2027-00031 عرض QT-SA-2027-00214 RFQ-2027-00003',
    );
    expect(r.jobNos).toEqual(['EA-AF-2027-00012']);
    expect(r.awbs).toEqual(['06512345678']);
    expect(r.containers).toEqual(['MSCU1234567']);
    expect(r.invoiceNos).toEqual(['EA-INV-2027-00031']);
    expect(r.quotationNos).toEqual(['QT-SA-2027-00214']);
    expect(r.rfqNos).toEqual(['RFQ-2027-00003']);
  });
  it('reads Arabic-Indic digits', () => {
    expect(extractRefs('رقم الشحنة EA-AF-٢٠٢٧-٠٠٠١٢').jobNos).toEqual(['EA-AF-2027-00012']);
  });
});

describe('classify', () => {
  const cases: [string, string][] = [
    ['السلام عليكم', 'GREETING'],
    ['hello', 'GREETING'],
    ['وين وصلت شحنتي؟', 'SHIPMENT_STATUS'],
    ['فين الشحنة بتاعتي EA-AF-2027-00012', 'SHIPMENT_STATUS'],
    ['where is my shipment MSCU1234567', 'SHIPMENT_STATUS'],
    ['ابغى كشف حساب والفواتير المستحقة', 'INVOICE'],
    ['EA-INV-2027-00031', 'INVOICE'],
    ['ابغى عرض سعر شحن جوي من الرياض لدبي 500 كيلو', 'QUOTE_REQUEST'],
    ['how much to ship a 40ft container to Jeddah', 'QUOTE_REQUEST'],
    ['عايز احجز شحنة جديدة الأسبوع الجاي', 'BOOKING_REQUEST'],
    ['الشحنة وصلت تالفة وعندي شكوى', 'COMPLAINT'],
    ['ابي اكلم موظف', 'HUMAN'],
    ['ابغى نسخة من البوليصة', 'DOCUMENTS'],
    ['شكراً', 'OTHER'],
  ];
  for (const [text, intent] of cases) it(`${text} → ${intent}`, () => expect(classify(text).intent).toBe(intent));

  it('treats any message from a supplier as an offer', () => {
    expect(classify('our rate is USD 1,250', { isSupplier: true }).intent).toBe('SUPPLIER_QUOTE');
  });
  it('detects the language', () => {
    expect(classify('وين شحنتي').language).toBe('AR');
    expect(classify('where is it').language).toBe('EN');
  });
});

describe('normalizeAddress', () => {
  it('turns WhatsApp digits into E.164', () =>
    expect(normalizeAddress('WHATSAPP', '966501234567')).toBe('+966501234567'));
  it('handles 00 prefix', () => expect(normalizeAddress('WHATSAPP', '00966 50 123 4567')).toBe('+966501234567'));
  it('extracts the address from a From header', () =>
    expect(normalizeAddress('EMAIL', 'Ahmed <Ahmed@Client.SA>')).toBe('ahmed@client.sa'));
});

describe('Saudi dialect phrases', () => {
  it.each([
    ['وش صار على شحنتي؟', 'SHIPMENT_STATUS'],
    ['متى توصل الشحنة', 'SHIPMENT_STATUS'],
    ['كم السعر لشحن ٣٠٠ كيلو من الرياض لدبي', 'QUOTE_REQUEST'],
    ['ودي اشحن بضاعة لجدة', 'BOOKING_REQUEST'],
    ['ابي احد يكلمني', 'HUMAN'],
  ])('%s → %s', (text, intent) => {
    expect(classify(text).intent).toBe(intent);
  });
});
