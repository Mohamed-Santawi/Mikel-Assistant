---
description: Audit tenant isolation in the database and the API code
---
1. In the database (`psql $DATABASE_URL_OWNER`): list tables in `core` and `m%` schemas without `relforcerowsecurity`, policies
   without `WITH CHECK`, and grants of DELETE to `ea_app`. All three lists must be empty except shared reference tables
   (`core.currencies`, `core.tax_codes`, `core.roles`, `core.tenants`, `core.user_roles`).
2. In `apps/api/src`: find database calls not inside `withTenant(` and any SQL that names a schema other than the module's own.
3. Run `pnpm db:test`. Report findings with file and line.
