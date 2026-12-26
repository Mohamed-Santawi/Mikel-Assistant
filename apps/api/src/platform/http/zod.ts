import type { ZodTypeAny, output } from 'zod';
import { AppError } from '../errors/app-error';

/** Parses a request body or query; a failure becomes 422 with the field name in both languages. */
export function parse<S extends ZodTypeAny>(schema: S, input: unknown, code = 'GEN-E422'): output<S> {
  const r = schema.safeParse(input);
  if (r.success) return r.data;
  const issue = r.error.issues[0]!;
  const field = issue.path.join('.');
  throw new AppError(
    422,
    code,
    `${field || 'body'}: ${issue.message}`,
    `قيمة غير صحيحة في الحقل ${field || 'المرسل'}`,
    field,
  );
}

export function requireKey(key: string | undefined): string {
  if (!key)
    throw new AppError(
      422,
      'GEN-E011',
      'Idempotency-Key header is required.',
      'ترويسة Idempotency-Key مطلوبة.',
      'Idempotency-Key',
    );
  return key;
}
