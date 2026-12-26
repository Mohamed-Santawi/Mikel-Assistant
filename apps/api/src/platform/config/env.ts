import { z } from 'zod';

const Env = z
  .object({
    NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
    PORT: z.coerce.number().default(3000),
    DATABASE_URL: z.string().url(),
    OIDC_ISSUER: z.string().url().optional(),
    OIDC_AUDIENCE: z.string().default('ea-api'),
    AUTH_DEV_BYPASS: z
      .enum(['true', 'false'])
      .default('false')
      .transform((v) => v === 'true'),
  })
  .refine((e) => !(e.NODE_ENV === 'production' && e.AUTH_DEV_BYPASS), {
    message: 'AUTH_DEV_BYPASS must be false in production',
  })
  .refine((e) => e.AUTH_DEV_BYPASS || e.OIDC_ISSUER, {
    message: 'OIDC_ISSUER is required unless AUTH_DEV_BYPASS=true',
  });

export type Env = z.infer<typeof Env>;
export const env: Env = Env.parse(process.env);
