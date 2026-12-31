# n8n — WhatsApp and email channel adapter

n8n does **not** decide anything. It receives messages, passes them to the ERP (`POST /v1/automation/inbound`), sends what the
ERP answers, and reports delivery. Staff alerts, staff replies and RFQs come **from** the ERP as signed events through the
outbox relay. All wording, routing and data access live in the ERP (`apps/api/src/modules/m35-automation`).

| Workflow | Trigger | Does |
| --- | --- | --- |
| `01-whatsapp-inbound` | Meta webhook `GET/POST /webhook/ea-whatsapp` | Verifies the webhook, sends each message to the ERP, replies on WhatsApp, records ✓/✓✓ receipts |
| `02-email-inbound` | IMAP (company mailbox) | Skips bounces and auto-replies, strips quoted text, sends to the ERP, replies by SMTP |
| `03-erp-outbound` | ERP event `api.message.outbound_requested` | Sends a staff reply from the inbox (free text in the 24-hour window, template `ea_followup_v1` after it) |
| `04-staff-alerts` | ERP events `wf.task.created` and `wf.task.escalated` | WhatsApp template `ea_staff_task_v1` (and/or email) to the employee the task was assigned to |
| `05-rfq-send` | ERP event `prc.spot.requested` | Sends the RFQ to every supplier/agent (template `ea_rfq_v1` or email); replies come back via 01/02 |

The JavaScript inside the workflows is tested against a live ERP by `tools/n8n/test_workflows.mjs` (24 checks).
Rebuild the JSON after editing: `python3 tools/n8n/build_workflows.py`.

## Set up (once per environment)

1. **Start n8n** — `pnpm infra:up` (n8n on http://localhost:5678, stored in Postgres database `n8n`). In production n8n needs a
   public HTTPS URL (`N8N_PUBLIC_URL`) so Meta can reach the webhook.
2. **Import** — Workflows → Import from file → each file in `n8n/workflows/` (or `docker compose exec n8n n8n import:workflow --separate --input=/workflows`).
3. **Credentials** (Credentials → New):
   - `EA ERP API key` — type *Header Auth*: name `X-Api-Key`, value = the raw key whose SHA-256 is in the ERP's `INTEGRATION_CLIENTS`.
   - `WhatsApp Cloud API token` — type *Header Auth*: name `Authorization`, value `Bearer <permanent system-user token>`.
   - `EA mailbox IMAP` and `EA mailbox SMTP` — the company mailbox (e.g. ops@…).
   Open each HTTP/Email node once and pick the credential if n8n did not match it by name.
4. **Config node** — in every workflow edit the first Code node `Config`: `erpUrl`, `waPhoneNumberId`, `waVerifyToken`,
   `relaySecret` (= ERP `RELAY_SIGNING_SECRET`), `fromEmail`, `appUrl`.
5. **ERP relay** — set `EVENT_WEBHOOKS` in the ERP `.env` to the production URLs of workflows 03, 04, 05 and run `pnpm relay`.
6. **Meta app** (developers.facebook.com → WhatsApp → Configuration): callback URL `https://<n8n>/webhook/ea-whatsapp`,
   verify token = `waVerifyToken`, subscribe to the `messages` field.
7. **Activate** the five workflows.

## WhatsApp message templates to submit to Meta

Business-initiated messages (outside the customer's 24-hour window) must use approved templates. Submit these
(category *Utility*). `{{n}}` are parameters filled by the workflows.

| Name | Language | Body |
| --- | --- | --- |
| `ea_staff_task_v1` | ar | هلا {{1}}، عندك مهمة جديدة: {{2}} — افتحها من هنا: {{3}} |
| `ea_followup_v1` | ar | إيرلي أرايف: {{1}} |
| `ea_followup_v1` | en | Early Arrive: {{1}} |
| `ea_rfq_v1` | ar | هلا {{1}}، عندنا طلب عرض سعر رقم {{2}}: {{3}}. نأمل تردون على هالرسالة بالسعر الإجمالي والعملة ومدة الترانزيت وصلاحية العرض قبل {{4}}. يعطيكم العافية. |
| `ea_rfq_v1` | en | Hello {{1}}, Early Arrive requests a rate for {{2}}: {{3}}. Please reply to this message with total price and currency, transit days and validity before {{4}}. |

## Costs to tell the client

Meta charges per template message (staff alerts, RFQs, follow-ups after 24 h); replies inside the 24-hour window are free.
Use email for staff alerts if WhatsApp template volume is a concern (`notify_email` on the queue member).

## Security

- ERP events are signed: `x-ea-signature: sha256=HMAC(secret, "<x-ea-timestamp>.<body>")`; workflows check it with n8n's Crypto node (works on n8n Cloud) and reject bad or old (> 5 min) signatures.
- The n8n API key only has scope `automation`: it can post inbound messages and delivery statuses, nothing else.
- Customers get shipment, invoice and quotation details only when they write from a phone/email registered on their account
  (M23 contacts); unknown senders are routed to customer service for verification.
- Meta's `X-Hub-Signature-256` check needs the raw request body; enable it with a reverse proxy or n8n's raw-body option before go-live.
