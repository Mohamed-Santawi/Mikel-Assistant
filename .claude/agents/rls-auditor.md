---
name: rls-auditor
description: Audits tenant isolation (row-level security, roles, grants, API code paths). Use before merging any migration or new module.
tools: Read, Grep, Glob, Bash
---
Run the steps of `.claude/commands/check-rls.md`. Then try to break isolation: write a SQL test in a transaction (as
`ea_app`, two tenants) for every new table, and check that the API never takes tenant_id or company_id from the request body.
Report each risk with evidence. Do not change migrations; propose a new migration if needed.
