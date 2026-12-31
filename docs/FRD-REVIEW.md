# FRD developer package v0.1 — technical review

**Reviewed:** `spec/original/` (Draft V0.1, 26 Dec 2026): PostgreSQL DDL, `model.json`, OpenAPI 3.1, AsyncAPI 2.6, `events.csv`.
**Result:** the package is a strong base (clear module boundaries, outbox/inbox, state machines, bilingual errors), but it was
generated from the FRD tables by a script, and the script introduced errors that would block go-live. Every fix below is in a
migration or a generated contract, so the change is visible and repeatable.

| Fixed file | Built by |
| --- | --- |
| `db/migrations/0002_frd_review_fixes.sql` | `tools/spec-review/build_fixes.py` |
| `db/migrations/0003_security_rls.sql` | hand-written |
| `spec/fixed/openapi.json`, `spec/fixed/asyncapi.json` | `tools/spec-review/fix_contracts.py` |
| `spec/fixed/events-to-confirm.csv` | worksheet for module owners |

Checked on PostgreSQL 16: baseline + fixes apply in one pass, `db/tests/rls_test.sql` passes, and `spec/fixed/openapi.json`
passes `openapi-spec-validator` (the original does not).

---

## ملخص بالعربي

الملفات اللي العميل بعتها **أساس كويس جداً**: الموديولات متقسمة صح، وفيه outbox وinbox للأحداث، وstate machines للحالات، ورسايل الأخطاء بالعربي والإنجليزي.
المشكلة إنها **اتولّدت أوتوماتيك من جداول الـ FRD بسكريبت**، والسكريبت عمل أخطاء كتير. لو اتبنى عليها من غير تصحيح، السيستم هيقع أول ما البيانات الحقيقية تدخل:

- **حرج: قيود unique متكسّرة.** جدول فواتير الموردين مكانش هيقبل غير **فاتورتين بس في الشركة كلها**، ولا أكتر من فاتورة واحدة لكل مورد. وجدول قراءات الأجهزة (GPS والحرارة) نفس الكلام. اتأكدنا من ده بتجربة فعلية على قاعدة البيانات.
- **حرج: primary keys غلط في 11 جدول.** مثلاً الفترات المحاسبية كانت متاحة **فترة واحدة بس لكل شركة طول عمرها**، وفاتورة AP واحدة لكل مورد، وبند ذمم واحد لكل عميل. ومعاها 11 foreign key متوصلين على الجداول الغلط.
- **حرج: الأمان.** مكانش فيه roles، والـ RLS مش forced، وجداول الأحداث (outbox وinbox) وجداول core (الشركات والمستخدمين والأطراف) من غير عزل بين العملاء. معنى كده إن بيانات أي tenant ممكن تظهر لغيره. الـ README نفسه بيقول إن ده ما اتجربش.
- **عالي: NOT NULL على كل الأعمدة في 120 جدول من 181.** مثلاً تاريخ الإفراج وتاريخ الاعتماد إلزاميين من أول ما السجل يتعمل، فمستحيل تسجّل طلب قبل ما يتعتمد.
- **عالي: أعمدة نوعها غلط** (وقت متخزن كـ uuid، وأكواد متخزنة كـ uuid)، **وقوائم قيم متنسخة على العمود الغلط**. مثلاً لغة مستخدم البوابة لازم تكون "ADMIN" أو "VIEWER"!
- **عالي: العملة.** فيه 24 جدول فيهم مبالغ من غير عمود عملة، والريال مكتوب في أسماء الأعمدة، مع إن الشركة شغالة في مصر كمان.
- **عالي: ملف الـ OpenAPI مش valid أصلاً.** فيه 13 schema دامجين جدول الهيدر مع جدول البنود، وفيه مسارات بمفاتيح غلط، والـ PATCH يقدر يغيّر الحالة، وده بيكسر قاعدة الـ state machine.
- **فجوات محتاجة قرار من العميل:** 27 جدول ملهمش API (منهم أوامر الشراء)، ومفيش API للمستخدمين والشركات، والمرحلة 1 معتمدة على موديولات مش موجودة فيها زي العقود M26 والرحلات M12 والميزانية M38، ومفيش موديول للتواصل مع العملاء على الواتساب والإيميل.

**الحالة:** كل الأخطاء التقنية اتصلحت في migrations قابلة للمراجعة. القيم "المقترحة" عليها علامة ومحتاجة تأكيد من أصحاب الموديولات، والفجوات في الجدول الأخير محتاجة قرار من العميل.

---

## Findings

Severity: **Critical** = data loss, data leak or a system that cannot store normal business; **High** = a feature cannot work
as specified; **Medium** = correctness or maintainability risk.

### Critical

| ID | Finding | Impact | Fix |
| --- | --- | --- | --- |
| FX-01 | Composite UNIQUE keys were split into one constraint per column. `m25.supplier_invoices` had 8 (incl. `UNIQUE(tenant_id, tax_fields_ok)`), `m35.api_device_readings` had 9 (incl. `UNIQUE(tenant_id, late)`). | Max **two supplier invoices per tenant**, one per supplier, one per date; max two device readings. Reproduced on the original DDL. | Replaced by `(tenant_id, supplier_id, supplier_invoice_no)` and `(tenant_id, device_id, seq)` as the FRD notes state. |
| FX-03 | 11 tables use a parent id as their own primary key: `m19.gl_periods` (company_id), `m19.ar_items` (customer_id), `m19.ap_invoices` (supplier_id), `m20.billing_schedules`, `m24.surcharge_exemptions`, `m07.customer_documents`, `m06.hs_rulings`, `m06.drawback_claims`, `m07.agent_authorisations`, `m19.cod_liabilities`, `m19.bank_recs`. 11 foreign keys point at them (e.g. every journal "references" `gl_periods.company_id`). Cost and charge lines in M01/M03 reference cargo lines through their own key. | One accounting period per company ever; one receivable per customer; one payable per supplier; one document per customer; charges and invoices can only be created for customers that have a billing schedule. | Surrogate keys added; natural keys kept as UNIQUE; wrong FKs dropped; correct ones added (`gl_journals.period_id → gl_periods.period_id`, `ar_items.invoice_id → einvoices`, `*_cost_lines.cargo_line_id → *_cargo_lines`). |
| FX-12 | No database roles. The README warns that RLS "was not yet exercised with a non-owner role". | If the API connects as the table owner, row-level security is bypassed and all tenants see each other's data. | Roles `ea_owner` (owns objects), `ea_app` (API, no bypass), `ea_relay` (outbox relay), `ea_readonly`; grants; no DELETE for the API; append-only logs have no UPDATE. |
| FX-14 | The 16 `outbox` and 16 `inbox` tables have no `tenant_id` and no RLS. | Events contain customer data; any API session could read every tenant's events. | `tenant_id` added, RLS forced, inbox key becomes `(consumer, idempotency_key)`, relay retries tracked. |
| FX-15 | RLS not forced on module tables; core tables `companies`, `users`, `parties`, `branches`, `number_series`, `audit_log`, `locations` have no RLS. Shared reference tables (tariffs, sanctions lists, calendars) force a `company_id`. | Owner connections leak; core data not isolated; tariffs would have to be loaded once per company. | `FORCE ROW LEVEL SECURITY` on all 220 tenant tables; explicit `WITH CHECK`; 17 reference tables allow `company_id IS NULL` (tenant-wide). Tested in `db/tests/rls_test.sql`: read isolation, write isolation, no context = no rows, audit log append-only. |

### High

| ID | Finding | Impact | Fix |
| --- | --- | --- | --- |
| FX-02 | Readable numbers not unique: `job_no` in M02/M03, `entry_number`, `invoice_number`, `quotation_no`, `po_number`, `journal_number`, `customer_code`, `awb_number`, `do_number` and others (only M01 `job_no` had a key). | Duplicate job or invoice numbers; e-invoicing (ZATCA) rejects duplicates. | 14 UNIQUE keys per tenant; `core.next_number()` allocates numbers safely under concurrency. |
| FX-04 | Wrong types: `doc_access_log.at` and `doc_stamp_log.at` are **uuid** (timestamps), `action`/`channel` uuid, `api_messages.connector_code` uuid (is varchar(40) in its own table), `job_id` stored as text in 3 tables, `verified_on` text, `m21.job_profitability.service_type` uuid and `branch_id` text (swapped). | Logs cannot record a time; joins between connector tables fail; profitability by service impossible. | 17 columns retyped; swapped columns corrected; `free_time_terms.starts_at` renamed `start_rule` (it is ATA or NFD). |
| FX-05 | CHECK lists pasted onto the wrong column: `doc_documents.storage_region` must be a document status, `cp_users.language` and `mfa_method` must be a role name, `doc_retention_rules.doc_class` must be a start event, `api_devices.owner_type/asset_type` must be a device type, `api_code_lists.list` parsed "UN/LOCODE" into `UN`, `LOCODE`. 10 tables. | Valid data cannot be saved. | Wrong checks dropped; correct lists added; values not in the FRD marked "Proposed list" in column comments. |
| FX-06 | 21 status columns have no allowed values (incl. `air_freight_jobs`, `ocean_freight_jobs`, `invoices`, `einvoices`, `quotations`, `wf_approvals`). `m25.requisitions` has a transitions endpoint but **no status column**. | Any text accepted as a status; state machine not enforced in the database. | Lists taken from the FRD state tables (`x-transitions`); 9 proposed lists marked for owners; `requisitions.status` added. |
| FX-08 | 120 of 181 tables have every column NOT NULL, including values that only exist later (`approved_by`, `released_at`, `resolved_at`, `valid_to`, `cleared_at`, `booking_ref` …). | A record cannot be created before it is approved, released or closed. | 129 columns relaxed (rule + named list). The remaining NOT NULL columns are left for module owners to confirm. |
| FX-09 | 24 tables hold amounts with no currency column; 6 columns have SAR in their names (`credit_limit_sar`, `amount_sar` …) while the FRDs cover Egypt (NAFEZA, EG waybill). | Wrong totals across currencies; Egypt company cannot use credit and approvals. | `currency char(3)` added; `*_sar` renamed `*_base` (= `core.companies.base_currency`). |
| FX-17 | OpenAPI: no field is `readOnly`; `required` on create includes `job_id`, `tenant_id`, `status`, `created_at`, `row_version`; PATCH body is an untyped object, so `status` can be patched. | Clients must invent server values; the rule "state changes only through /transitions" is not enforced by the contract. | Server-owned fields `readOnly`; PATCH body typed and documented; `412` on stale `If-Match`. |
| FX-18 | OpenAPI: wrong path keys (`/m35/api-connectors/{owner_id}`, `/m19/gl-periods/{company_id}`); transitions have no request body; no `401/403/409/422/429` responses; placeholder server; no way to choose the company. | Generated clients are wrong; errors undocumented. | Paths re-keyed; transition body `{to, reason, row_version}` + `Idempotency-Key`; standard error responses; `X-Company-Id` header. |
| FX-20 | **The original OpenAPI file is invalid** (fails `openapi-spec-validator`): 13 schemas merge a header table with its line table (e.g. journal + journal lines), giving duplicate `required` entries. | Code generators and API gateways reject the file. | Schemas split; lines exposed as arrays (`gl_journals.gl_journal_lines[]`, `quotations.quotation_lines[]` …). Fixed file validates. |

### Medium

| ID | Finding | Fix |
| --- | --- | --- |
| FX-07 | Reserved words as columns: `from`, `to`, `start`, `end`, `references`, `by`, `trigger`. Every query needs quoting. | Renamed (`valid_from/valid_to`, `period_start/period_end`, `trade_references`, `overridden_by`, `trigger_spec`). |
| FX-10 | Audit columns without defaults in M01/M02 jobs and M20 charges; no basic sanity checks. | Defaults and checks added (pieces ≥ 1, chargeable ≥ gross, reefer set-point range). |
| FX-11 | Column notes from the FRD were spread over neighbouring columns in 130 tables (e.g. every column of `doc_letters` says "IN \| OUT"). | 949 misleading comments removed; the correct ones kept. |
| FX-19 | 71 event names are not `module.object.action` (`af.departed`, `wf.decision` …); 286 event fields have a type guessed from their name. | 25 phase 0–1 events renamed (map in `spec/fixed/event-renames.json`); 46 later-phase names listed; guessed fields in `events-to-confirm.csv` for owners. |

---

## Gaps that need a decision from Early Arrive

| ID | Gap | Recommendation |
| --- | --- | --- |
| G-01 | 27 tables have no API resource, including `m25.purchase_orders`, `m01/m02.delivery_orders`, `m22.write_offs`, `m22.payment_plans`, `m19.ar_receipts`, `m19.ap_batches`. | Add resources module by module during the build (listed in `docs/roadmap.md`). |
| G-02 | No API for the core: sign-in profile, companies, branches, users and roles, parties, locations. | Build `core` endpoints in phase 0 (needed by every screen). |
| G-03 | Transitions are defined for one entity per module (16), but about 60 tables have a status. | Owners to give state tables for the others; until then status changes go through dedicated commands. |
| G-04 | Phase 1 depends on modules outside its scope: M26 contracts (7 references), M08/M12 carrier and trips, M09/M11 fleet and drivers, M38 budgets. | Decide: build thin versions in phase 1, or keep the fields optional until those modules exist. |
| G-05 | No module handles inbound customer messages (WhatsApp, email) and supplier RFQ replies, although `contact_consents` already has a WHATSAPP channel. | **Built** (migration 0004, `docs/automation.md`): M35 conversations, M31 queues, M24 RFQ recipients/offers, M25 supplier contacts, n8n workflows. Client to confirm. |
| G-06 | Values marked "proposed" in the FRDs (legal periods, VAT dates, retention years, D&D slabs) and the proposed lists added here. | Owners confirm; then a migration removes the "Proposed" comments. |
| G-07 | `m22` transitions move a credit **band** (GREEN/AMBER/RED), which is computed, not a lifecycle. | Remove that transitions endpoint; publish `credit.band.changed` instead. |
| G-09 | M30: FR-DOC-004 asks for a malware check before CAPTURED. The build checks the real file type by content (magic bytes) and size; no antivirus scan yet. `storage_region` had no value for the development store (EU): `EU` added in 0006. `m31.wf_matrix.company` duplicates `company_id` (left NULL). The generated M31 approval machine has a stray `(new) → REQUESTED` edge from the package. | Choose an antivirus service (or the hosting provider's) before go-live; confirm retention years per class (defaults in `documents.service.ts`). |
| G-08 | ZATCA e-invoicing (phase 2 integration) and Saudi data residency need onboarding outside the code. | Start ZATCA sandbox onboarding with M19/M20 in phase 1. |
