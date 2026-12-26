---
description: Add a database migration safely
argument-hint: <what-it-does>
---
Add a migration for: $ARGUMENTS

1. Never edit an existing file in `db/migrations/`. Create the next number: `db/migrations/NNNN_<snake_name>.sql`,
   wrapped in `BEGIN; … COMMIT;`.
2. New tables: `tenant_id uuid NOT NULL`, `company_id uuid NOT NULL` (or nullable for tenant-wide reference data),
   audit columns (`created_by`, `created_at DEFAULT now()`, `updated_at DEFAULT now()`, `row_version DEFAULT 1`),
   `ENABLE` + `FORCE ROW LEVEL SECURITY`, policy with `USING` and `WITH CHECK`, grants to `ea_app` (no DELETE),
   status CHECK lists, money + currency, no foreign key to another schema.
3. Run `pnpm db:migrate && pnpm db:test && pnpm db:types && pnpm build`.
4. If the API changes, update `spec/fixed/openapi.json` and run `pnpm contracts:types`.
5. If the migration fixes a spec problem, add it to `docs/FRD-REVIEW.md` with the next FX number.
