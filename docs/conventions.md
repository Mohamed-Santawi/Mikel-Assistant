# Conventions

## Names

| Thing | Rule | Example |
| --- | --- | --- |
| Schema | `mNN` per module, `core` for platform | `m23` |
| Table | plural snake_case, module prefix only where the FRD has one | `m01.air_freight_jobs`, `m30.doc_letters` |
| Primary key | `<singular>_id uuid DEFAULT gen_random_uuid()` | `customer_id` |
| Readable number | `<thing>_no` or `<thing>_number`, unique per tenant, from `core.next_number()` | `EA-AF-2027-00042` |
| Money | `numeric(16,2)` + `currency char(3)`; base currency `_base` | `total_amount`, `credit_limit_base` |
| Time | `timestamptz` UTC, name ends `_at`; dates end `_date` or are `valid_from/valid_to` | `cleared_at` |
| Status | `status text` + CHECK list from the FRD state table | |
| Nest module | `apps/api/src/modules/mNN-<name>/` | `m23-sales` |
| Route | `/v1/mNN/<kebab-plural>` | `/v1/m23/customers` |
| Event | `<prefix>.<object>.<action>` past tense | `crm.customer.changed`, `af.job.departed` |
| Error code | `<PREFIX>-E<nnn>`; prefixes below | `CRM-E001` |

Module prefixes, as used by the events in `spec/fixed/asyncapi.json` (errors use the same prefix in capitals):
M01 `af`, M02 `of`, M03 `rf`, M06 `cc`, M07 `tc`, M19 `fin`, M20 `bil`, M21 `prf`, M22 `crd`, M23 `crm`, M24 `prc`,
M25 `pro`, M27 `cp`, M30 `doc`, M31 `wf`, M35 `api`; generic `GEN`, auth `AUTH`.

## API

- JSON, snake_case fields, as in the OpenAPI contract.
- List: cursor pagination `?cursor=&page_size=` (max 200) → `{ items, next_cursor }`; `updated_since` for sync.
- Create: `POST`, header `Idempotency-Key` required, returns `201` with the record.
- Update: `PATCH` with `application/merge-patch+json` and `If-Match: <row_version>`; `412` when stale. Never `status`.
- State change: `POST /{id}/transitions` body `{ to, reason?, row_version }` + `Idempotency-Key`; `409` when a guard fails.
- No physical delete. Records are cancelled, voided, superseded or disposed by a transition.
- Errors: `{ code, severity, message_en, message_ar, field?, trace_id }`. Validation `422`, duplicate `409`, no token `401`,
  not allowed `403`.

## Code

- TypeScript strict; no `any` in services. Zod for every input at the boundary.
- Services return plain objects; controllers stay thin.
- One transaction per command (`withTenant`). Never call another module's tables; call its service or wait for its event.
- Arabic strings live next to English ones (no machine translation at runtime).
- Tests: vitest. Name `*.spec.ts`. Database rules get SQL tests in `db/tests/`.

## Git

- Branch per feature: `feat/m23-quotations`, `fix/fx-21-…`.
- Commit messages in English, imperative: `m23: add quotation transitions`.
- A PR that changes the database includes the migration, regenerated `schema.ts`, and passing `pnpm db:test`.
