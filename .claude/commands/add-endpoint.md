---
description: Implement one endpoint from spec/fixed/openapi.json
argument-hint: <METHOD> <path>  e.g. POST /v1/m23/quotations/{quotation_id}/transitions
---
Implement $ARGUMENTS exactly as defined in `spec/fixed/openapi.json` (request, responses, `x-transitions` guards).
Follow the module pattern in CLAUDE.md: zod input, `withTenant`, idempotency for POST, `If-Match` for PATCH, audit log and
`writeEvent` for state changes, bilingual `AppError`. Add tests for each guard and each error code. Run `pnpm build && pnpm test`.
If the contract looks wrong, stop and explain the problem instead of coding around it.
