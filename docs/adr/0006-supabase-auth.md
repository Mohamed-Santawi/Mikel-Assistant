# ADR 0006 — Sign-in with Supabase Auth; access managed in the ERP

Status: accepted (29 Dec 2026). Supersedes the Keycloak line of ADR 0002 for now.

## Context
The database runs on Supabase and the team works without Docker. Keycloak would need its own server.
The client has not named an identity provider yet (roadmap open point 3).

## Decision
- **Supabase Auth** proves who the person is (email + password; MFA can be switched on in Supabase).
  The API verifies its JWT (ES256 via `<SUPABASE_URL>/auth/v1/.well-known/jwks.json`, or HS256 with the legacy secret).
- **The ERP decides what they may do.** `core.users.oidc_subject` = the Supabase user id. Tenant, companies and roles
  come from `core.users` / `core.user_roles` through `core.resolve_identity(sub)` (SECURITY DEFINER, runs as `ea_auth`,
  which may read only those tables). Roles are per company, with validity dates; removing a role sets `valid_to`
  (no deletes), so access history stays for reviews.
- Route checks: `@Roles('X', …)`; `ADM` passes every check. Cached 30 s per user.
- Admins invite staff from the Users screen; the API calls the Supabase admin API with the secret key.
  Locking a user also bans the Supabase account.
- Web: server actions call Supabase Auth REST; tokens in httpOnly cookies; middleware refreshes them.
- Provider is one file: `apps/api/src/platform/auth/token-verifier.ts`. `AUTH_PROVIDER=oidc` switches to Keycloak
  or the client's SSO with no data change (only `oidc_subject` values to map).

## Consequences
- Production must use Supabase hosting that meets data-residency rules, or move to the client's IdP (oidc mode).
- Supabase's default e-mail sender is rate-limited: configure SMTP before inviting many users.
- Customer portal and partner users (M27) will use the same mechanism with `kind = CUSTOMER / PARTNER` (later).
