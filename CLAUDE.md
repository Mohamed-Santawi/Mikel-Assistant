# CLAUDE.md — Early Arrive ERP

Read this first in every session. Then read the doc for the area you are touching (links below).

## What this is

An ERP for **Early Arrive**, a Saudi logistics company (air, ocean and road freight, customs, trade compliance, billing,
finance) with operations in Saudi Arabia and Egypt. The client wrote 45 FRDs; the developer package generated from them is in
`spec/original/` (read-only). It was reviewed and corrected: see `docs/FRD-REVIEW.md` before changing any table or contract.

Scope now: **phases 0 and 1**, 16 modules (M01, M02, M03, M06, M07, M19, M20, M21, M22, M23, M24, M25, M27, M30, M31, M35),
plus the **WhatsApp / email automation** the client asked for first (`docs/automation.md`, n8n in `n8n/`).

Built so far (see `docs/roadmap.md`): core (me, branches), M31 queues and tasks, M23 customers and contacts, M25 suppliers
and contacts, M24 RFQs and offers, M27 queries, M01 air jobs with the FRD state machine, read models for M02/M03/M20,
M35 conversations and the automation engine, dashboard, outbox relay, sign-in with users and roles, M31 approvals
(matrix, delegation, separation of duties) and escalation, M30 documents in private storage, web app (15 screens).

## Talking to the user

- The user (Santawi) is the developer leading this project. Reply in **Egyptian colloquial Arabic**; keep code, identifiers,
  commit messages and docs in **English**. Client-facing proposals: colloquial Arabic, not formal.
- Be direct and practical: working code over long explanations.
- Ask before: changing a migration that is already applied, deleting files, renaming API paths or event names, adding a
  new external service.

## Repository map

```
apps/api            NestJS 11 + Fastify. One Nest module per FRD module: src/modules/mNN-<name>/
apps/web            Next.js 15 (App Router), Arabic RTL first, Tailwind 4 with brand tokens
packages/db         Kysely client, withTenant(), migrate and SQL test runner; src/schema.ts is GENERATED
packages/contracts  Types generated from spec/fixed/openapi.json; src/openapi.ts is GENERATED
apps/api/src/worker Outbox relay (ea_relay) → signed webhooks to n8n
apps/api/src/generated  State machines generated from the FRD (x-transitions); do not edit
n8n/workflows       Five importable n8n workflows; built by tools/n8n/build_workflows.py
db/migrations       Plain SQL, applied in order, never edited after being applied
db/tests            SQL tests (each runs in a transaction and rolls back)
spec/original       Client's FRD package v0.1, untouched
spec/fixed          Corrected OpenAPI/AsyncAPI + worksheets for module owners
tools/spec-review   Scripts that analyse the package and generate fixes (Python 3)
docs/               FRD-REVIEW, architecture, conventions, roadmap, ADRs, module notes, brand
infra/              docker-compose for local Postgres, Redis, Keycloak, MinIO, n8n, Mailpit
```

## Commands

```bash
pnpm install
pnpm infra:up                 # or: pnpm db:up for Postgres only
cp .env.example .env
pnpm db:migrate               # applies db/migrations as owner, sets dev passwords for ea_app / ea_relay
pnpm db:test                  # RLS, keys and security invariants — run after every migration
pnpm db:seed                  # demo company, staff, queues, customers, suppliers, shipments, invoices
pnpm relay                    # outbox relay → n8n webhooks (EVENT_WEBHOOKS)
node tools/demo/simulate.mjs  # 10 scripted WhatsApp/email conversations against the running API
node tools/n8n/test_workflows.mjs   # runs the n8n Code nodes against the API (24 checks)
pnpm db:types                 # regenerate packages/db/src/schema.ts from the live database
pnpm contracts:types          # regenerate packages/contracts/src/openapi.ts
pnpm build && pnpm test
pnpm --filter @ea/api dev     # API on :3000
pnpm --filter @ea/web dev     # Web on :3001
```

Sign-in: Supabase Auth token → `core.resolve_identity` → roles per company; guard routes with `@Roles(...)` (ADR 0006).
Dev requests without a token (only when `AUTH_DEV_BYPASS=true`; roles are read from core.user_roles for X-Dev-User, or X-Dev-Roles):
`-H 'x-dev-tenant: <uuid>' -H 'x-dev-companies: <uuid>' -H 'x-company-id: <uuid>'`.

## Rules that must never be broken

1. **Tenant isolation.** Every query runs inside `withTenant(db, ctx, tx => …)` from `@ea/db`. The API connects as `ea_app`
   (never the owner). Tenant and company come from the verified token, never from the request body.
2. **Module boundaries.** A module writes only its own schema (`mNN`). No joins and no foreign keys across schemas. Another
   module's record is referenced by id and checked through that module's service or events.
3. **State changes only through transitions** (`POST …/{id}/transitions`), never by patching `status`. Guards from the FRD
   state table run in the service; every transition writes `core.audit_log` and an outbox event.
4. **Events** go to the module's `outbox` in the **same transaction** as the change (`writeEvent()`). Receivers record the
   `idempotency_key` in their `inbox` and ignore repeats. Event names: `prefix.object.action`.
5. **Migrations are append-only.** New change = new file `db/migrations/NNNN_<what>.sql`. Never edit an applied file
   (the runner refuses: it checks sha256). After a migration: `pnpm db:test`, `pnpm db:types`, update `spec/fixed` if the API
   changes.
6. **Money** is `numeric` + a currency code (ISO 4217). Base-currency amounts end in `_base`, never `_sar`. Times are
   `timestamptz` in UTC; show them in the branch's time zone.
7. **Bilingual.** Every user-facing message has `message_en` and `message_ar` (`AppError`). Arabic is the default UI language.
8. **No secrets in the repo.** Passwords, API keys and customer platform credentials live in the vault; tables hold
   `secret_ref` only.
9. **Separation of duties** from the FRDs is enforced in code (e.g. `approved_by <> prepared_by`); never skip it for convenience.

## How to add a feature (module pattern)

Reference implementation: `apps/api/src/modules/m23-sales/customers/`.

1. Read the module's FRD notes in `docs/modules/` and its tables in `db/migrations` (use `pnpm db:types` output for columns).
2. Request schema with zod (`*.schema.ts`): only fields the client may send. Server fills ids, numbers, tenant, status, audit.
3. Service: `withTenant` → idempotency check (`inbox`, consumer `api`) → write → `writeEvent` → return.
4. Controller: thin; maps headers (`Idempotency-Key`, `If-Match`) and validation errors to `AppError` codes `<PREFIX>-E<nnn>`.
5. Register the module in `apps/api/src/app.module.ts`.
6. Tests: unit (vitest) for rules and guards; SQL test in `db/tests/` if you touched the schema.
7. Update `spec/fixed/openapi.json` only through `tools/spec-review/fix_contracts.py` or a reviewed hand edit, then
   `pnpm contracts:types`.

Platform helpers to use (never re-implement): `withTenant` (`@ea/db`), `writeEvent` (outbox), `audit`, `nextNumber` and
`claimIdempotencyKey` (`platform/db/numbering.ts`), `assertTransition` + generated machines, `parse` (zod → bilingual 422),
`TasksService.createTx` (task + assignee + staff alert), `ApprovalsService.requestTx` + `onApproved` (approvals),
`DocumentsService.upload` (files), `core.secure_table()` in SQL for every new table.

Slash commands in `.claude/commands/`: `/new-module`, `/new-migration`, `/add-endpoint`, `/review-frd`, `/check-rls`.

## Before you say "done"

- `pnpm build` and `pnpm test` pass; `pnpm db:test` passes if the database changed.
- No query outside `withTenant`; no cross-schema join; no `status` written outside a transition.
- New user-facing strings exist in Arabic and English.
- `docs/FRD-REVIEW.md` updated if you found or fixed a spec problem; module notes go in `docs/modules/MNN.md` (create it when you start the module).

## Key docs

- `docs/FRD-REVIEW.md` — what was wrong in the FRD package and how it was fixed (FX-xx IDs), open gaps (G-xx).
- `docs/architecture.md` — system design, tenancy, events, integrations.
- `docs/conventions.md` — naming, errors, API style, numbering.
- `docs/roadmap.md` — build order and milestones.
- `docs/setup-windows-supabase.md` — the developer setup in use (Windows, Supabase, n8n Cloud, no Docker).
- `docs/automation.md` — WhatsApp/email flow, decisions, routing, events; `n8n/README.md` — n8n setup and Meta templates.
- `docs/adr/` — decisions and why.
- `docs/brand/README.md` — colours and UI rules.
