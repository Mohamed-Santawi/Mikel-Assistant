# Automation: WhatsApp, email and RFQs

Implements the client's automation brief (receive requests on WhatsApp and email, route them to the right employee's phone,
answer shipment / quotation / invoice questions automatically from ERP data, hand over to a person when needed, send RFQs to
suppliers and agents and collect their offers). ADR 0005; gap G-05 in `FRD-REVIEW.md`.

## Flow

```
Customer / supplier ──WhatsApp──► Meta ──► n8n 01 ─┐
                    ──email─────► IMAP ──► n8n 02 ─┤  POST /v1/automation/inbound  (X-Api-Key, scope automation)
                                                   ▼
                                     ERP M35 InboundService (one transaction)
              1. dedupe on external_message_id      5. decide:
              2. who is it? M23 contact → customer      • answer from data (M01/M02/M03 shipments, M20 invoices, M23 quotations)
                            M25 contact → supplier      • supplier offer → M24 response + PRICING task
                            else UNKNOWN                • needs a person → M27 query (Q-YYYY-NNNNNN) + M31 task
              3. conversation (M35) + message IN        6. reply text (AR/EN) stored as OUT (QUEUED)
              4. classify: intent + references           7. outbox events
                                                   │
                      reply in the HTTP response ◄─┘  n8n sends it, then POST /v1/automation/messages/{id}/status
                                                   
  ERP outbox ──relay (signed)──► n8n 03  staff reply from the inbox      (api.message.outbound_requested)
                               ► n8n 04  WhatsApp alert to the employee  (wf.task.created)
                               ► n8n 05  RFQ to suppliers and agents     (prc.spot.requested)
```

## Decisions

| Sender | Intent | Answer |
| --- | --- | --- |
| Customer contact | GREETING | Menu |
| | SHIPMENT_STATUS with job / AWB / container / B/L number | Status, route, ETA/ATA of that shipment — only if it belongs to this customer |
| | SHIPMENT_STATUS without a number | All active shipments of the customer |
| | INVOICE with number | Invoice date, total, due date, status |
| | INVOICE without number | Open invoices |
| | QUOTE_STATUS with number | Quotation status, total, validity |
| | QUOTE_REQUEST, BOOKING_REQUEST, COMPLAINT, DOCUMENTS, HUMAN, OTHER, or a number not found | M27 query + M31 task to the queue for that intent, acknowledgement with the request number and expected response time |
| Supplier / agent contact | any (RFQ number in text or subject, or latest open RFQ sent to them) | Offer parsed (price, currency, transit days, validity) into M24, PRICING task, thank-you reply |
| Unknown number / email | shipment, invoice, quotation, documents | No data disclosed; routed to customer service for verification |
| | anything else | Routed to sales as a new lead |

While a conversation already has an open request, new messages are added to it instead of opening another (complaints
always open a new one). Complaints get priority HIGH.

## Routing (M31)

`m31.wf_queues.intents` decides the team; the task goes to the active member with the fewest open tasks (`open_tasks`,
row-locked); `first_response_minutes` sets the due time and the promise in the reply. Configure in the web app → فرق العمل.
Default queues (seed): SALES, OPERATIONS, FINANCE, CUSTOMER_SERVICE, PRICING.

## Classification

`apps/api/src/modules/m35-automation/classifier.ts`: references by pattern (`EA-AF-YYYY-NNNNN`, AWB 11 digits, ISO 6346
container, `EA-INV-…`, `QT-SA-…`, `RFQ-…`), Arabic normalisation (alef forms, ة/ه, ى/ي, Arabic-Indic digits), weighted
Gulf/Egyptian/English keywords. Unit-tested (`apps/api/test/classifier.spec.ts`). An LLM step can be added in n8n for the
`OTHER` bucket without changing the ERP contract.

## Reply language

Customer and supplier texts (`replies.ts`, the RFQ message in `m24-pricing/rfq.service.ts`, WhatsApp templates in
`n8n/README.md`) are in **Saudi dialect** for Arabic contacts (هلا والله، وش نقدر نخدمك فيه، يعطيك العافية) and plain
English for EN contacts. The classifier also understands Saudi phrasing (وش صار على شحنتي، ودي اشحن، كم السعر).

## API

| Method | Path | Caller |
| --- | --- | --- |
| POST | `/v1/automation/inbound` | n8n |
| POST | `/v1/automation/messages/{message_id}/status` | n8n (SENT / DELIVERED / READ / FAILED) |
| POST | `/v1/automation/messages/by-external/{wamid}/status` | n8n (WhatsApp receipts) |
| POST | `/v1/m24/spot-recipients/{id}/status` | n8n (RFQ sent / failed) |
| GET | `/v1/m35/conversations`, `/{id}` · POST `/{id}/reply`, `/{id}/close` | staff (web inbox) |
| GET | `/v1/m31/tasks` · POST `/v1/m31/tasks/{id}/transitions` | staff |
| GET/POST | `/v1/m31/queues`, `/v1/m31/queues/{id}/members` | admin |
| GET/POST | `/v1/m24/spot-requests`, `/{id}`, `/{id}/responses/{rid}/select` | pricing / procurement |
| GET/POST | `/v1/m25/suppliers`, `/{id}/contacts` | procurement |
| GET/POST | `/v1/m23/customers/{id}/contacts` | sales |

## New events (not in the FRD AsyncAPI yet — add in the next contract version)

| Event | Producer | Data |
| --- | --- | --- |
| `api.message.received` | M35 | conversation_id, message_id, channel, party_type, intent, routed |
| `api.message.outbound_requested` | M35 | message_id, channel, to, subject, text, language, whatsapp_window_open, template |
| `wf.task.created` / `wf.task.<status>` | M31 | task, queue, owner, alert_text, notify[{name, mobile, email}] |
| `wf.task.escalated` | M31 | same shape as `wf.task.created`; notify = queue leads (or OPM/ADM); `subject` for e-mail |
| `wf.approval.requested` / `.level_approved` / `.approved` / `.rejected` / `.returned` / `.cancelled` | M31 | approval_id, approval_no, approval_type, record_id, level, decision, comment |
| `doc.document.stored` | M30 | document_id, record_type, record_id, doc_class, file_name, source |
| `prc.spot.requested` | M24 | spot_id, rfq_no, mode, lane, due_at, recipients[{recipient_id, channel, to, language, subject, text, summary}] |
| `prc.spot.responded` / `prc.spot.answered` | M24 | spot_id, rfq_no, response_id, supplier_id, amount, currency |

## Try it without WhatsApp

- Web app → **تجربة رسالة واتساب** (simulator page), or
- `node tools/demo/simulate.mjs` (10 scripted conversations), or one message:
  `node tools/demo/simulate.mjs +966501110001 "وين شحنتي؟"`

## Not done yet

- Escalation when a task passes its due time (scheduler → lead's phone).
- Media: attachments are recorded (`meta-media:<id>`), not yet downloaded into M30.
- Sending invoice PDFs and documents on request (needs M30 files and M20 PDF).
- CSAT question after a request is resolved.
