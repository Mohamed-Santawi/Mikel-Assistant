# Early Arrive ERP

Logistics ERP for Early Arrive (Saudi Arabia, Egypt): freight operations, customs, compliance, billing, finance, customer
portal. Built from the client's FRDs (phase 0 and 1). **Start with `CLAUDE.md`.**

## Quick start

Needs Node 22+ and pnpm 10. **Windows + Supabase + n8n Cloud (no Docker): follow `docs/setup-windows-supabase.md`.** Docker is optional (local Postgres, Keycloak, MinIO, self-hosted n8n). Python 3 only for the spec tools.

```bash
pnpm install
cp .env.example .env
pnpm infra:up            # Postgres, Redis, Keycloak, MinIO, n8n, Mailpit
pnpm db:migrate          # baseline + review fixes + security
pnpm db:test             # must print "passed" twice
pnpm db:seed             # demo data
pnpm build && pnpm test
pnpm --filter @ea/api dev    # http://localhost:3000/health
pnpm relay                   # second terminal: events → n8n
pnpm --filter @ea/web dev    # http://localhost:3001  (Arabic UI, demo mode)
node tools/demo/simulate.mjs # WhatsApp/email conversations end to end
```

Try the reference endpoint (dev bypass, no Keycloak needed). First create a tenant and company (as owner):

```bash
psql "$DATABASE_URL_OWNER" -c "insert into core.tenants(tenant_id,name) values('11111111-1111-1111-1111-111111111111','Early Arrive')"
psql "$DATABASE_URL_OWNER" -c "insert into core.companies(company_id,tenant_id,legal_name_en,legal_name_ar,country,base_currency) values('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','Early Arrive KSA','إيرلي أرايف السعودية','SA','SAR')"

H='-H x-dev-tenant:11111111-1111-1111-1111-111111111111 -H x-dev-companies:22222222-2222-2222-2222-222222222222 -H x-company-id:22222222-2222-2222-2222-222222222222'
curl -X POST localhost:3000/v1/m23/customers $H -H 'content-type: application/json' -H 'idempotency-key: demo-1' \
  -d '{"legal_name_ar":"شركة النخبة","legal_name_en":"Elite Co","country_code":"SA","payment_type":"CREDIT","account_owner_id":"33333333-3333-3333-3333-333333333333"}'
curl "localhost:3000/v1/m23/customers" $H
```

## Where things are

| | |
| --- | --- |
| `CLAUDE.md` | Rules, commands and patterns for working in this repo (with Claude Code or by hand) |
| `docs/FRD-REVIEW.md` | What was wrong in the FRD package v0.1 and how it was fixed |
| `docs/architecture.md`, `docs/roadmap.md`, `docs/adr/` | Design, build order, decisions |
| `spec/original/` | Client's package, untouched · `spec/fixed/` corrected contracts |
| `db/migrations/` | `0001` = client's DDL as delivered, `0002` = review fixes, `0003` = security |

## WhatsApp and email automation

Built first, as the client asked: see `docs/automation.md` and `n8n/README.md`. Without connecting WhatsApp, use the web
app's simulator page (تجربة رسالة واتساب) to show the client how messages are answered and routed.

## Status

Milestones 0 (foundation) and A (automation) done: schema fixed and tested, API skeleton with tenant isolation, outbox and idempotency, M23
customers as the reference module, web shell with brand. Next: milestone 1 (platform) in `docs/roadmap.md`.
