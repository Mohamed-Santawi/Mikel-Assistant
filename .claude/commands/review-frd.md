---
description: Review a new or changed FRD / spec file against the current model
argument-hint: <path to FRD or spec file>
---
Review $ARGUMENTS as in `docs/FRD-REVIEW.md`:
1. Run `python3 tools/spec-review/analyze_model.py <model.json>` if a model file is given.
2. Compare tables, keys, types, status lists, NOT NULL rules, currencies, cross-module references and events with
   `db/migrations` and `spec/fixed`.
3. Classify each finding Critical / High / Medium with impact and a concrete fix (migration or contract change).
4. Write new findings into `docs/FRD-REVIEW.md` (next FX / G number). Summarise for the user in Egyptian Arabic.
