# Roadmap — phases 0 and 1

Order follows dependencies: platform first, then masters (customers, suppliers, rates, credit), then operations, then money.
Each milestone ends with a demo to Early Arrive on staging.

| # | Milestone | Modules | Contents | Depends on |
| --- | --- | --- | --- | --- |
| 0 | Foundation ✅ | core | Repo, migrations 0001–0003, RLS tests, API skeleton, M23 customers reference, web shell | — |
| 1 | Platform | core, M31, M30, M35 | Keycloak realm and roles; core API (me, companies, branches, users, parties, locations — gap G-02); audit log writer; outbox relay → Redis; M31 tasks, approvals, delegations, calendars; M30 documents on S3 with hash and retention; M35 connector registry, API clients, message log | 0 |
| 2 | Commercial masters | M23, M24, M22, M25 | Customers, contacts and consent; leads, opportunities, RFQs, quotations with approval; rate entries, surcharges, spot requests; credit profiles and credit gate; suppliers, bank accounts with call-back check, requisitions, **purchase orders (gap G-01)** | 1 |
| 3 | Freight operations | M01, M02, M03 | Jobs and transitions, bookings, AWB stock and air waybills, containers and B/L, road stops and trips, POD, exceptions, D&D and free time, cost lines | 2 |
| 4 | Customs and compliance | M06, M07 | Entries, lines, duty calculation, checklists, tariff versions; SABER certificates, goods rules, sanctions screening | 3 |
| 5 | Money | M20, M19, M21 | Charges from jobs, proformas, invoices and notes, **ZATCA e-invoicing** (G-08); GL, periods, AR/AP, VAT; job and lane profitability | 3, 4 |
| 6 | Customer portal and messaging | M27 + n8n | Portal users, tracking, queries, payments; WhatsApp/email intake, routing, auto-replies, supplier RFQ flow (G-05) | 2, 3, 5 |
| 7 | Hardening | all | Load test, backup/restore drill, penetration test, data migration from the current system, training, go-live | 1–6 |

## Decisions needed from Early Arrive before milestone 2

1. Gaps G-01 … G-08 in `docs/FRD-REVIEW.md`.
2. Module owners confirm "Proposed" lists and `spec/fixed/events-to-confirm.csv`.
3. Hosting provider in Saudi Arabia and the identity provider (Keycloak self-hosted or an existing one).
4. Current systems and data to migrate (customers, suppliers, open jobs, opening balances).
