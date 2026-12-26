import { z } from 'zod';

/** Request body for POST /v1/m23/customers (fields the client may send; server fills the rest). */
export const CreateCustomer = z.object({
  legal_name_ar: z.string().min(1).max(200),
  legal_name_en: z.string().min(1).max(200),
  country_code: z.string().length(2),
  cr_number: z.string().max(20).optional(),
  vat_number: z.string().max(20).optional(),
  payment_type: z.enum(['CASH', 'CREDIT']),
  preferred_language: z.enum(['AR', 'EN']).default('AR'),
  account_owner_id: z.string().uuid(),
  party_id: z.string().uuid().optional(),
});
export type CreateCustomer = z.infer<typeof CreateCustomer>;

export const ListQuery = z.object({
  cursor: z.string().uuid().optional(),
  page_size: z.coerce.number().int().min(1).max(200).default(50),
  q: z.string().max(100).optional(),
});
