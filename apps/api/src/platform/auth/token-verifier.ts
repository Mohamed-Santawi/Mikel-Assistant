import { createRemoteJWKSet, decodeProtectedHeader, jwtVerify, type JWTPayload } from 'jose';
import type { Env } from '../config/env';

export interface VerifiedToken {
  sub: string;
  email?: string;
  /** Authenticator assurance level from Supabase: aal1 = password, aal2 = MFA passed. */
  aal?: string;
}

export type TokenVerifier = (token: string) => Promise<VerifiedToken>;

/**
 * The only provider-specific part of sign-in. Swapping Supabase Auth for Keycloak or the client's SSO
 * means AUTH_PROVIDER=oidc plus OIDC_ISSUER; nothing else changes.
 */
export function createTokenVerifier(e: Env): TokenVerifier | null {
  if (e.AUTH_PROVIDER === 'supabase') {
    if (!e.SUPABASE_URL) return null;
    const base = e.SUPABASE_URL.replace(/\/$/, '');
    const issuer = `${base}/auth/v1`;
    const jwks = createRemoteJWKSet(new URL(`${issuer}/.well-known/jwks.json`));
    const secret = e.SUPABASE_JWT_SECRET ? new TextEncoder().encode(e.SUPABASE_JWT_SECRET) : null;
    return async (token) => {
      const { alg } = decodeProtectedHeader(token);
      const opts = { issuer, audience: 'authenticated' };
      if (alg === 'HS256') {
        if (!secret) throw new Error('HS256 token but SUPABASE_JWT_SECRET is not set');
        return toVerified((await jwtVerify(token, secret, { ...opts, algorithms: ['HS256'] })).payload);
      }
      const { payload } = await jwtVerify(token, jwks, { ...opts, algorithms: ['ES256', 'RS256', 'EdDSA'] });
      return toVerified(payload);
    };
  }
  if (!e.OIDC_ISSUER) return null;
  const jwks = createRemoteJWKSet(
    new URL(e.OIDC_JWKS_URL ?? `${e.OIDC_ISSUER.replace(/\/$/, '')}/protocol/openid-connect/certs`),
  );
  return async (token) => {
    const { payload } = await jwtVerify(token, jwks, { issuer: e.OIDC_ISSUER, audience: e.OIDC_AUDIENCE });
    return toVerified(payload);
  };
}

function toVerified(p: JWTPayload & { email?: unknown; aal?: unknown; role?: unknown }): VerifiedToken {
  if (!p.sub || p.role === 'anon') throw new Error('token has no user');
  return {
    sub: p.sub,
    email: typeof p.email === 'string' ? p.email : undefined,
    aal: typeof p.aal === 'string' ? p.aal : undefined,
  };
}
