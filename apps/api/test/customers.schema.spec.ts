import { describe, expect, it } from 'vitest';
import { CreateCustomer } from '../src/modules/m23-sales/customers/customers.schema';

describe('CreateCustomer', () => {
  const base = {
    legal_name_ar: 'شركة',
    legal_name_en: 'Co',
    country_code: 'SA',
    payment_type: 'CASH',
    account_owner_id: '33333333-3333-3333-3333-333333333333',
  };
  it('defaults the language to Arabic', () => {
    expect(CreateCustomer.parse(base).preferred_language).toBe('AR');
  });
  it('rejects fields the server owns', () => {
    const parsed = CreateCustomer.strict().safeParse({ ...base, tenant_id: 'x' });
    expect(parsed.success).toBe(false);
  });
  it('rejects a three-letter country', () => {
    expect(CreateCustomer.safeParse({ ...base, country_code: 'SAU' }).success).toBe(false);
  });
});
