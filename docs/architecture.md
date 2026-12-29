# Architecture

## Shape: a modular monolith

One API process, one PostgreSQL database, **one schema per FRD module** (`m01` … `m35`) plus `core`. Modules talk through
services and events, never through each other's tables. This gives the separation of microservices (any module can be split
out later, because it already owns its schema, API and events) without their cost on day one. See ADR 0001.

```
             ┌──────────── apps/web (Next.js, RTL) ───────────┐   ┌── Customer portal (M27, same app, own routes) ──┐
             └───────────────────────┬────────────────────────┘   └───────────────────────┬────────────────────────┘
                                     │ HTTPS + token (Supabase Auth)                       │
                          ┌──────────▼───────────────────────────────────────────────────▼──────────┐
                          │ apps/api (NestJS + Fastify)                                             │
                          │  AuthGuard → TenantContext → module controllers → services              │
                          │  M01 M02 M03 M06 M07 M19 M20 M21 M22 M23 M24 M25 M27 M30 M31 M35        │
                          └───────┬─────────────────────────────┬───────────────────────────┬───────┘
                                  │ withTenant(): SET LOCAL     │ writeEvent() same tx       │ files
                          ┌───────▼─────────────┐       ┌───────▼────────┐          ┌────────▼───────┐
                          │ PostgreSQL 16       │       │ mNN.outbox     │          │ MinIO / S3     │
                          │ core + mNN schemas  │       │  → relay       │          │ (M30 documents)│
                          │ RLS forced          │       │  → Redis Stream│          └────────────────┘
                          └─────────────────────┘       └───────┬────────┘
                                                                │ events
                                    ┌───────────────────────────┼─────────────────────────────┐
                                    ▼                           ▼                             ▼
                             other modules' inbox        M35 connectors                 n8n workflows
                             (idempotent handlers)      (ZATCA, FASAH, NAFEZA,          (WhatsApp, email,
                                                         airlines, carriers, IoT)        supplier RFQs)
```

## Tenancy and security

- **Tenant** = a customer of the platform (Early Arrive group). **Company** = a legal entity (KSA, Egypt). **Branch** = a site.
- The token (Supabase Auth) proves only who the user is (`sub`). The API maps it to `core.users` and reads tenant, companies and roles from the database (ADR 0006). The request picks one company in `X-Company-Id` (default: the first).
- `withTenant()` opens a transaction and runs `set_config('app.tenant_id', …, true)` and `app.company_ids`; the settings end
  with the transaction, so pooled connections cannot leak context.
- Every table has `FORCE ROW LEVEL SECURITY` with `USING` and `WITH CHECK`. Reference tables shared by all companies of a
  tenant accept `company_id IS NULL`.
- Roles: `ea_owner` owns everything and runs migrations; `ea_app` is the API (SELECT/INSERT/UPDATE, no DELETE, no RLS bypass);
  `ea_relay` publishes the outbox across tenants through a policy that applies to it alone (no BYPASSRLS, so it works on Supabase and other managed Postgres); `ea_readonly` for reporting.
- Append-only logs (`core.audit_log`, access logs, decisions, screening events, status events) have no UPDATE grant.

## Events

- Envelope (from AsyncAPI): `event_name, event_id, idempotency_key, schema_version, tenant_id, company_id, occurred_at, actor,
  correlation_id, data`.
- Written to `mNN.outbox` in the same transaction as the change. The relay (`ea_relay`) reads unpublished rows in order,
  publishes to a Redis Stream per event prefix, sets `published_at`, and retries with `attempts`/`last_error`.
- Receivers insert the key into their `inbox` (`consumer`, `idempotency_key`) in the same transaction as their own change.
- Order is kept per `correlation_id` (job or document). See ADR 0003.

## Integrations (M35)

- Every external system is a versioned **connector** (`m35.api_connectors`), with a circuit breaker, retry and dead-letter
  (`api_messages`). Personal data abroad needs a transfer basis (`api_transfer_basis`).
- **n8n** handles message-heavy automation: inbound WhatsApp and email from customers, routing to staff, auto-replies from
  ERP data (shipment status, invoice, quotation), and RFQs to suppliers and agents with their replies parsed back. n8n calls
  the ERP API with a service client (`m35.api_clients`), and the ERP calls n8n webhooks from events. See ADR 0005.
- Government and carrier platforms (ZATCA e-invoicing, FASAH, SABER, NAFEZA, TGA, airlines, shipping lines) are connectors
  owned by the module that uses them (M19/M20, M06, M07, M03, M01, M02).

## Front end

- Next.js App Router; Arabic RTL by default with English switch; brand tokens in `apps/web/src/app/globals.css`.
- Types for API calls come from `@ea/contracts` (generated). Server components fetch with the user's token.
- Staff app and customer portal (M27) share components but have separate route groups and roles.

## Environments

| | Local | Staging | Production |
| --- | --- | --- | --- |
| Database | docker Postgres 16 | managed Postgres 16, KSA region | managed Postgres 16, KSA region, PITR |
| Auth | Supabase Auth (or mock: `pnpm auth:mock`) | Supabase Auth | Supabase Auth or client IdP (MFA for staff) |
| Files | MinIO | S3-compatible, KSA | S3-compatible, KSA |
| Secrets | `.env` | vault | vault |

Data residency: Saudi personal and tax data stay in a Saudi region (PDPL, ZATCA). Confirm the hosting provider with the client.
