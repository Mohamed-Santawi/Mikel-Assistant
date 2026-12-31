# Roadmap — phases 0 and 1

Order follows dependencies: platform first, then masters (customers, suppliers, rates, credit), then operations, then money.
Each milestone ends with a demo to Early Arrive on staging.

| # | Milestone | Modules | Contents | Depends on |
| --- | --- | --- | --- | --- |
| 0 | Foundation ✅ | core | Repo, migrations 0001–0003, RLS tests, API skeleton, M23 customers reference, web shell | — |
| A | Automation ✅ (built first, at the client's request) | M35, M31, M27, M24, M25, M23 + n8n | WhatsApp/email intake, auto-answers from ERP data, routing to employees' phones, staff inbox, RFQs to suppliers with parsed offers, web app, simulator | 0 |
| 1 | Platform (mostly ✅: queues, tasks, relay, audit, sign-in, users and roles, **approvals, delegations, escalation, documents**) | core, M31, M30, M35 | ✅ Supabase Auth sign-in, users, roles per company (ADR 0006); core API (me, companies, branches, users, parties, locations — gap G-02); audit log writer; outbox relay; ✅ M31 tasks, approvals with matrix and delegation, escalation of overdue tasks; calendars (open); ✅ M30 documents in private storage with hash, versions, retention date and access log; M35 connector registry, API clients, message log | 0 |
| 2 | Commercial masters | M23, M24, M22, M25 | Customers, contacts and consent; leads, opportunities, RFQs, quotations with approval; rate entries, surcharges, spot requests; credit profiles and credit gate; suppliers, bank accounts with call-back check, requisitions, **purchase orders (gap G-01)** | 1 |
| 3 | Freight operations | M01, M02, M03 | Jobs and transitions, bookings, AWB stock and air waybills, containers and B/L, road stops and trips, POD, exceptions, D&D and free time, cost lines | 2 |
| 4 | Customs and compliance | M06, M07 | Entries, lines, duty calculation, checklists, tariff versions; SABER certificates, goods rules, sanctions screening | 3 |
| 5 | Money | M20, M19, M21 | Charges from jobs, proformas, invoices and notes, **ZATCA e-invoicing** (G-08); GL, periods, AR/AP, VAT; job and lane profitability | 3, 4 |
| 6 | Customer portal | M27 | Portal users, tracking, queries, payments (messaging already done in A) | 2, 3, 5 |
| 7 | Hardening | all | Load test, backup/restore drill, penetration test, data migration from the current system, training, go-live | 1–6 |

## Decisions needed from Early Arrive before milestone 2

1. Gaps G-01 … G-08 in `docs/FRD-REVIEW.md`.
2. Module owners confirm "Proposed" lists and `spec/fixed/events-to-confirm.csv`.
3. Hosting provider in Saudi Arabia, and whether to keep Supabase Auth or use the client's identity provider (ADR 0006).
4. Current systems and data to migrate (customers, suppliers, open jobs, opening balances).

## Next steps after milestone A

1. ✅ Sign-in, users and roles (Supabase Auth). 2. Task escalation scheduler. 3. M30 documents (S3) so
invoices and B/Ls can be sent on WhatsApp. 4. M01 bookings/AWB, M02 and M03 write side. 5. M20 invoicing and ZATCA.
