import { z } from 'zod';

const bool = z
  .enum(['true', 'false'])
  .default('false')
  .transform((v) => v === 'true');

const Env = z
  .object({
    NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
    PORT: z.coerce.number().default(3000),
    DATABASE_URL: z.string().url(),

    /**
     * Who signs people in. supabase = Supabase Auth (default); oidc = any OpenID Connect provider (Keycloak,
     * Azure AD, the client's SSO). Either way the token only proves `sub`; tenant, companies and roles come
     * from core.users / core.user_roles.
     */
    AUTH_PROVIDER: z.enum(['supabase', 'oidc']).default('supabase'),
    SUPABASE_URL: z.string().url().optional(),
    /** Only for projects still on the legacy shared JWT secret (HS256). New projects use signing keys (JWKS). */
    SUPABASE_JWT_SECRET: z.string().min(16).optional(),
    /** Server-side secret key; used only to invite or create users. Never send it to the browser. */
    SUPABASE_SERVICE_KEY: z.string().min(20).optional(),
    OIDC_ISSUER: z.string().url().optional(),
    OIDC_AUDIENCE: z.string().default('ea-api'),
    OIDC_JWKS_URL: z.string().url().optional(),
    /** Where invitation and password-reset e-mails send people back to (the web app). */
    APP_URL: z.string().url().default('http://localhost:3001'),

    AUTH_DEV_BYPASS: bool,
  })
  .refine((e) => !(e.NODE_ENV === 'production' && e.AUTH_DEV_BYPASS), {
    message: 'AUTH_DEV_BYPASS must be false in production',
  })
  .refine((e) => e.AUTH_DEV_BYPASS || (e.AUTH_PROVIDER === 'supabase' ? e.SUPABASE_URL : e.OIDC_ISSUER), {
    message: 'Set SUPABASE_URL (AUTH_PROVIDER=supabase) or OIDC_ISSUER (AUTH_PROVIDER=oidc), or AUTH_DEV_BYPASS=true',
  });

export type Env = z.infer<typeof Env>;
export const env: Env = Env.parse(process.env);
