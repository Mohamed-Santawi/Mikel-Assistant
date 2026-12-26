import { describe, expect, it } from 'vitest';
import { parseQuote } from '../src/modules/m24-pricing/quote-parser';

describe('parseQuote', () => {
  it('English email offer', () => {
    expect(
      parseQuote('RFQ-2027-00003: our all-in rate is USD 1,250.00, transit 5 days, valid until 2027-01-20'),
    ).toEqual({
      amount: 1250,
      currency: 'USD',
      transit_days: 5,
      valid_until: '2027-01-20',
      confidence: 100,
    });
  });
  it('Arabic WhatsApp offer with Arabic digits', () => {
    const p = parseQuote('السعر ٤٥٠٠ ريال شامل، مدة الترانزيت ٣ أيام، العرض صالح حتى 25/01/2027');
    expect(p).toMatchObject({ amount: 4500, currency: 'SAR', transit_days: 3, valid_until: '2027-01-25' });
  });
  it('currency after the amount', () => {
    expect(parseQuote('3200 SAR per truck')).toMatchObject({ amount: 3200, currency: 'SAR' });
  });
  it('no price', () => {
    expect(parseQuote('we will revert tomorrow')).toMatchObject({ amount: null, currency: null, confidence: 0 });
  });
});
