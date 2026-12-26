---
description: Scaffold a Nest module for an FRD module (e.g. /new-module M24 pricing)
argument-hint: <MNN> <short-name>
---
Create the API module for FRD module $ARGUMENTS following CLAUDE.md "How to add a feature".

1. Read `docs/modules/README.md` (row and tables for this module), `docs/FRD-REVIEW.md` (findings that touch it) and the
   module's tables in `packages/db/src/schema.ts`.
2. Create `apps/api/src/modules/<mNN>-<short-name>/` with `<mNN>.module.ts` and one folder per main entity
   (`*.schema.ts`, `*.service.ts`, `*.controller.ts`), copying the pattern of `m23-sales/customers`.
3. Start with list/get/create for the module's main entity; add the transitions endpoint if the module has one in
   `spec/fixed/openapi.json` (`x-transitions` gives states, guards and who may do it).
4. Register it in `apps/api/src/app.module.ts`.
5. Add vitest specs for validation and every transition guard.
6. Run `pnpm build && pnpm test`. Report in Arabic what you built and what is left.
