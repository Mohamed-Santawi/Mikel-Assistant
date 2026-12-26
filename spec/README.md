# Specs

- `original/` — FRD developer package Draft V0.1 (26 Dec 2026) as received. Do not edit; compare new versions against it.
- `fixed/openapi.json` — corrected API contract (valid OpenAPI 3.1). Source for `@ea/contracts` types.
- `fixed/asyncapi.json` — events with corrected names; `event-renames.json` maps old → new.
- `fixed/events-to-confirm.csv` — 286 event fields whose type was guessed from their name; send to module owners.

Regenerate fixed files: `pnpm contracts:fix` (also rebuilds `db/migrations/0002_frd_review_fixes.sql` — only do that while 0002
is not yet applied anywhere shared).
