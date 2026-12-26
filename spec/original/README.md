# Early Arrive platform: developer package (Draft V0.1, 26 Dec 2026)

Generated from the 45 detailed FRDs. Scope: phases 0 and 1 (16 modules: M01, M02, M03, M06, M07, M19, M20, M21, M22, M23, M24, M25, M27, M30, M31, M35). Draft for review: module owners have not approved it yet.

## Contents

| File | What it is |
| --- | --- |
| `database/early-arrive-phase1.sql` | PostgreSQL 16 DDL: `core` schema plus one schema per module (`m01` … `m35`), 181 module tables + 12 core tables, CHECK constraints, keys, indexes, row-level security policies, column comments, and an `outbox` / `inbox` table per schema. Runs in one pass; tested on PostgreSQL 16.4 with no errors. |
| `database/model.json` | The same model as data: tables, columns, types, keys and cross-module references. |
| `api/openapi.json` | OpenAPI 3.1: 144 REST resources, 592 operations for phases 0 and 1, state transitions and bilingual error codes. |
| `api/asyncapi.json` | AsyncAPI 2.6: all 363 platform events with the common envelope and typed payloads. |
| `api/events.csv` | One row per event field, for review in a spreadsheet. |

## How to run the database script

```
createdb early_arrive
psql -d early_arrive -v ON_ERROR_STOP=1 -f database/early-arrive-phase1.sql
```

The API layer must set the session context from the login token on every connection:

```
SET app.tenant_id = '<tenant uuid>';
SET app.company_ids = '{<company uuid>,<company uuid>}';
```

Connect the application with a role that is not the table owner, or row-level security is bypassed.

## Rules to keep

- Each module writes only its own schema. Never join or add foreign keys across schemas; another module's record is referenced by its id and checked through that module's API or events.
- State changes only through `POST …/transitions`, never by patching `status`.
- Events are written to the module's `outbox` in the same transaction as the change; receivers record the `idempotency_key` in `inbox` and ignore repeats.
- Money is `numeric` with a currency code; times are `timestamptz` in UTC.
- Fields typed from naming rules (flag `x-type-from-naming-rule` in `asyncapi.json`) need confirmation by the module owner.

## Known open points

- Add `party_id` to `m23.customers` and `m25.suppliers` (party registry in `core.parties`).
- Row-level security was created but not yet exercised with a non-owner role.
- Legal values marked "proposed" in the FRDs still need confirmation.

## Reference pages

- Phase 1 scope and architecture: https://claude.ai/artifact/VZnj5buWhXeqykhM2uyvZD
- Event catalogue and API contracts: https://claude.ai/artifact/5yzCEW7xUcqADSgMLB17m4
- Phase 1 data model: https://claude.ai/artifact/WQWzx3FPz2ArcGKA96PXHa
- Spec index (all FRDs): https://claude.ai/artifact/GX5TqkzC5Qk8qCKoETcEvq

These pages are private until their owner shares them.
