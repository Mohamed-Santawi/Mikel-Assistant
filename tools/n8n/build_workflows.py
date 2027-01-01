#!/usr/bin/env python3
"""Builds the n8n workflows in n8n/workflows/*.json (import them in n8n: Workflows → Import from file).

    python3 tools/n8n/build_workflows.py

Design: n8n is only the channel adapter. Every decision (who the sender is, what to answer, who gets the task)
is made by the ERP. n8n receives from WhatsApp/email, calls the ERP, sends what the ERP returns, and reports
delivery back. Events from the ERP (staff alerts, staff replies, RFQs) arrive signed through the outbox relay.
"""
import json
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "n8n" / "workflows"
NS = uuid.UUID("6f1c7c2e-0000-4000-8000-00000000ea01")

ERP_CRED = {"httpHeaderAuth": {"id": "ea-erp-api-key", "name": "EA ERP API key"}}
WA_CRED = {"httpHeaderAuth": {"id": "ea-whatsapp-token", "name": "WhatsApp Cloud API token"}}
SMTP_CRED = {"smtp": {"id": "ea-smtp", "name": "EA mailbox SMTP"}}
IMAP_CRED = {"imap": {"id": "ea-imap", "name": "EA mailbox IMAP"}}

CONFIG_JS = """// Edit these values once per environment.
return [{ json: {
  erpUrl: 'http://api:3000',            // ERP API base URL as seen from n8n
  waGraphVersion: 'v25.0',
  waPhoneNumberId: 'REPLACE_PHONE_NUMBER_ID',
  waVerifyToken: 'REPLACE_VERIFY_TOKEN', // same value as in the Meta app webhook settings
  relaySecret: 'REPLACE_RELAY_SIGNING_SECRET', // = RELAY_SIGNING_SECRET of the ERP relay
  fromEmail: 'Early Arrive <ops@early-arrive.example>',
  appUrl: 'http://localhost:3001',      // web app, for links in staff alerts
} }];"""

VERIFY_JS = """// Compares the HMAC computed by the "Compute signature" Crypto node with the relay's x-ea-signature header
// (HMAC-SHA256 over "<timestamp>.<body>", 5-minute window). Works on n8n Cloud: no require() needed.
const req = $('ERP event').first().json;
const ts = Number(req.headers['x-ea-timestamp']);
const sig = String(req.headers['x-ea-signature'] || '').replace('sha256=', '');
const expected = $json.expected;
if (!ts || Math.abs(Date.now() / 1000 - ts) > 300) throw new Error('Stale or missing timestamp');
let diff = sig.length ^ expected.length;
for (let i = 0; i < Math.min(sig.length, expected.length); i++) diff |= sig.charCodeAt(i) ^ expected.charCodeAt(i);
if (diff !== 0) throw new Error('Bad signature');
return [{ json: req.body }];"""


class WF:
    def __init__(self, name: str, tags: list[str]):
        self.name, self.tags, self.nodes, self.conn = name, tags, [], {}
        self.x, self.y = 0, 0

    def node(self, name, type_, version, params, pos, creds=None, extra=None):
        n = {"parameters": params, "id": str(uuid.uuid5(NS, self.name + name)), "name": name, "type": type_, "typeVersion": version, "position": pos}
        if creds:
            n["credentials"] = creds
        if extra:
            n.update(extra)
        if type_ == "n8n-nodes-base.webhook":
            n["webhookId"] = str(uuid.uuid5(NS, "hook" + self.name + name))
        self.nodes.append(n)
        return name

    def link(self, a, b, out=0):
        self.conn.setdefault(a, {"main": []})
        while len(self.conn[a]["main"]) <= out:
            self.conn[a]["main"].append([])
        self.conn[a]["main"][out].append({"node": b, "type": "main", "index": 0})

    def chain(self, *names):
        for a, b in zip(names, names[1:]):
            self.link(a, b)

    def dump(self, file):
        wf = {"name": self.name, "nodes": self.nodes, "connections": self.conn, "active": False,
              "settings": {"executionOrder": "v1", "saveManualExecutions": True},
              "tags": [{"name": t} for t in self.tags], "pinData": {}, "meta": {"templateCredsSetupCompleted": False}}
        OUT.mkdir(parents=True, exist_ok=True)
        (OUT / file).write_text(json.dumps(wf, ensure_ascii=False, indent=2) + "\n")


def code(wf, name, js, pos):
    return wf.node(name, "n8n-nodes-base.code", 2, {"jsCode": js}, pos)


def verify(wf, pos):
    """Crypto node (HMAC) + Code node (compare). Returns the name of the last node."""
    x, y = pos
    wf.node("Compute signature", "n8n-nodes-base.crypto", 1, {
        "action": "hmac", "type": "SHA256",
        "value": "={{ $('ERP event').first().json.headers['x-ea-timestamp'] + '.' + JSON.stringify($('ERP event').first().json.body) }}",
        "dataPropertyName": "expected", "secret": "={{ $('Config').first().json.relaySecret }}", "encoding": "hex"}, [x, y])
    code(wf, "Verify signature", VERIFY_JS, [x + 220, y])
    wf.link("Compute signature", "Verify signature")
    return "Verify signature"


def config(wf, name, pos):
    return code(wf, name, CONFIG_JS, pos)


def webhook(wf, name, method, path, pos, respond="onReceived"):
    p = {"httpMethod": method, "path": path, "options": {}}
    if respond != "onReceived":
        p["responseMode"] = respond
    return wf.node(name, "n8n-nodes-base.webhook", 2, p, pos)


def http(wf, name, url, body_expr, pos, creds, method="POST", on_error=None):
    p = {"method": method, "url": url, "authentication": "genericCredentialType", "genericAuthType": "httpHeaderAuth",
         "sendBody": True, "specifyBody": "json", "jsonBody": body_expr, "options": {"timeout": 15000}}
    return wf.node(name, "n8n-nodes-base.httpRequest", 4.2, p, pos, creds, {"onError": on_error} if on_error else None)


def if_equals(wf, name, left, right, pos):
    p = {"conditions": {"options": {"caseSensitive": True, "leftValue": "", "typeValidation": "strict"},
                        "conditions": [{"id": str(uuid.uuid5(NS, wf.name + name + "c")), "leftValue": left, "rightValue": right,
                                        "operator": {"type": "string", "operation": "equals"}}], "combinator": "and"}, "options": {}}
    return wf.node(name, "n8n-nodes-base.if", 2, p, pos)


def send_email(wf, name, pos):
    p = {"fromEmail": "={{ $('Config').first().json.fromEmail }}", "toEmail": "={{ $json.to }}", "subject": "={{ $json.subject }}",
         "emailFormat": "text", "text": "={{ $json.text }}", "options": {"appendAttribution": False}}
    return wf.node(name, "n8n-nodes-base.emailSend", 2.1, p, pos, SMTP_CRED, {"onError": "continueRegularOutput"})


WA_URL = "=https://graph.facebook.com/{{ $('Config').first().json.waGraphVersion }}/{{ $('Config').first().json.waPhoneNumberId }}/messages"
ERP = "={{ $('Config').first().json.erpUrl }}"

# ------------------------------------------------------------------ 01 WhatsApp inbound
w = WF("EA 01 · WhatsApp inbound → ERP → reply", ["early-arrive", "whatsapp"])
webhook(w, "WhatsApp verify (GET)", "GET", "ea-whatsapp", [0, 0], respond="responseNode")
config(w, "Config (verify)", [220, 0])
code(w, "Check verify token", """const q = $('WhatsApp verify (GET)').first().json.query || {};
const ok = q['hub.mode'] === 'subscribe' && q['hub.verify_token'] === $('Config (verify)').first().json.waVerifyToken;
return [{ json: { reply: ok ? q['hub.challenge'] : 'forbidden' } }];""", [440, 0])
w.node("Respond challenge", "n8n-nodes-base.respondToWebhook", 1.1, {"respondWith": "text", "responseBody": "={{ $json.reply }}", "options": {}}, [660, 0])
w.chain("WhatsApp verify (GET)", "Config (verify)", "Check verify token", "Respond challenge")

webhook(w, "WhatsApp message (POST)", "POST", "ea-whatsapp", [0, 260])
config(w, "Config", [220, 260])
code(w, "Parse Meta payload", """// Meta sends messages and delivery receipts to the same webhook. One item per message or receipt.
const out = [];
const body = $('WhatsApp message (POST)').first().json.body || {};
for (const entry of body.entry || []) for (const ch of entry.changes || []) {
  const v = ch.value || {};
  const names = Object.fromEntries((v.contacts || []).map(c => [c.wa_id, c.profile && c.profile.name]));
  for (const m of v.messages || []) {
    let text = (m.text && m.text.body) || (m.button && m.button.text) || (m.interactive && ((m.interactive.button_reply || {}).title || (m.interactive.list_reply || {}).title))
      || (m.image && m.image.caption) || (m.document && m.document.caption) || (m.video && m.video.caption) || '';
    const attachments = [];
    for (const k of ['image', 'document', 'audio', 'video']) if (m[k]) attachments.push({ name: m[k].filename || k, mime: m[k].mime_type, url: 'meta-media:' + m[k].id });
    if (m.location) text = text || `[location ${m.location.latitude},${m.location.longitude}]`;
    if (!text && attachments.length) text = '[' + attachments.map(a => a.name).join(', ') + ']';
    if (!text) continue;
    out.push({ json: { kind: 'message', inbound: { channel: 'WHATSAPP', from: m.from, from_name: names[m.from], text, external_message_id: m.id,
      received_at: new Date(Number(m.timestamp) * 1000).toISOString(), attachments } } });
  }
  const map = { delivered: 'DELIVERED', read: 'READ', failed: 'FAILED' };
  for (const s of v.statuses || []) if (map[s.status])
    out.push({ json: { kind: 'status', wamid: s.id, status: map[s.status], error: s.errors && s.errors[0] ? s.errors[0].title : undefined } });
}
return out;""", [440, 260])
if_equals(w, "Is a message?", "={{ $json.kind }}", "message", [660, 260])
http(w, "ERP: handle message", f"{ERP}/v1/automation/inbound", "={{ JSON.stringify($json.inbound) }}", [880, 160], ERP_CRED)
code(w, "Build WhatsApp reply", """return $input.all().filter(i => i.json.reply).map(i => ({ json: {
  erp: i.json,
  payload: { messaging_product: 'whatsapp', recipient_type: 'individual', to: i.json.reply.to.replace('+', ''), type: 'text',
             text: { preview_url: false, body: i.json.reply.text } },
} }));""", [1100, 160])
http(w, "Send WhatsApp", WA_URL, "={{ JSON.stringify($json.payload) }}", [1320, 160], WA_CRED, on_error="continueRegularOutput")
code(w, "Delivery result", """const built = $('Build WhatsApp reply').all();
return $input.all().map((r, i) => {
  const wamid = r.json.messages && r.json.messages[0] && r.json.messages[0].id;
  return { json: { message_id: built[i].json.erp.reply.message_id,
    body: wamid ? { status: 'SENT', external_message_id: wamid } : { status: 'FAILED', error: JSON.stringify(r.json.error || r.json).slice(0, 400) } } };
});""", [1540, 160])
http(w, "ERP: reply status", f"{ERP}/v1/automation/messages/{{{{ $json.message_id }}}}/status", "={{ JSON.stringify($json.body) }}", [1760, 160], ERP_CRED)
http(w, "ERP: delivery receipt", f"{ERP}/v1/automation/messages/by-external/{{{{ encodeURIComponent($json.wamid) }}}}/status",
     "={{ JSON.stringify({ status: $json.status, error: $json.error }) }}", [880, 380], ERP_CRED, on_error="continueRegularOutput")
w.chain("WhatsApp message (POST)", "Config", "Parse Meta payload", "Is a message?")
w.link("Is a message?", "ERP: handle message", 0)
w.link("Is a message?", "ERP: delivery receipt", 1)
w.chain("ERP: handle message", "Build WhatsApp reply", "Send WhatsApp", "Delivery result", "ERP: reply status")
w.dump("01-whatsapp-inbound.json")

# ------------------------------------------------------------------ 02 Email inbound
w = WF("EA 02 · Email inbound → ERP → reply", ["early-arrive", "email"])
w.node("New email (IMAP)", "n8n-nodes-base.emailReadImap", 2, {"mailbox": "INBOX", "postProcessAction": "read", "format": "resolved", "options": {}}, [0, 0], IMAP_CRED)
config(w, "Config", [220, 0])
code(w, "Parse email", """// Skips bounces and auto-replies (no reply loops) and removes the quoted thread below the new text.
const out = [];
for (const item of $('New email (IMAP)').all()) {
  const e = item.json;
  const from = (e.from && e.from.value && e.from.value[0]) || {};
  const address = (from.address || e.from || '').toString().toLowerCase();
  const headers = e.headers || {};
  const auto = String(headers['auto-submitted'] || headers['x-autoreply'] || '').toLowerCase();
  if (!address || /no-?reply|mailer-daemon|postmaster/.test(address) || (auto && auto !== 'no')) continue;
  let text = e.text || e.textPlain || (e.html || '').replace(/<[^>]+>/g, ' ') || '';
  text = text.split(/\\n(?:On .+ wrote:|-----Original Message-----|From: .+|من: .+|في .+ كتب:)/)[0]
             .split('\\n').filter(l => !l.startsWith('>')).join('\\n').trim();
  if (!text) continue;
  out.push({ json: { inbound: { channel: 'EMAIL', from: address, from_name: from.name, subject: (e.subject || '').slice(0, 300),
    text: text.slice(0, 20000), external_message_id: e.messageId || `${address}-${e.date}`, received_at: e.date,
    attachments: (e.attachments || []).map(a => ({ name: a.filename, mime: a.contentType })) } } });
}
return out;""", [440, 0])
http(w, "ERP: handle message", f"{ERP}/v1/automation/inbound", "={{ JSON.stringify($json.inbound) }}", [660, 0], ERP_CRED)
code(w, "Build email reply", """return $input.all().filter(i => i.json.reply).map(i => ({ json: {
  erp: i.json, to: i.json.reply.to, subject: i.json.reply.subject || 'Early Arrive', text: i.json.reply.text } }));""", [880, 0])
send_email(w, "Send email", [1100, 0])
code(w, "Delivery result", """const built = $('Build email reply').all();
return $input.all().map((r, i) => ({ json: { message_id: built[i].json.erp.reply.message_id,
  body: r.json.messageId || (r.json.accepted && r.json.accepted.length) ? { status: 'SENT', external_message_id: r.json.messageId } : { status: 'FAILED', error: JSON.stringify(r.json.error || r.json).slice(0, 400) } } }));""", [1320, 0])
http(w, "ERP: reply status", f"{ERP}/v1/automation/messages/{{{{ $json.message_id }}}}/status", "={{ JSON.stringify($json.body) }}", [1540, 0], ERP_CRED)
w.chain("New email (IMAP)", "Config", "Parse email", "ERP: handle message", "Build email reply", "Send email", "Delivery result", "ERP: reply status")
w.dump("02-email-inbound.json")

# ------------------------------------------------------------------ 03 Staff replies from the ERP inbox
w = WF("EA 03 · ERP staff reply → WhatsApp / email", ["early-arrive", "outbound"])
webhook(w, "ERP event", "POST", "ea-outbound", [0, 0])
config(w, "Config", [220, 0])
verify(w, [440, 0])
if_equals(w, "WhatsApp?", "={{ $json.data.channel }}", "WHATSAPP", [880, 0])
code(w, "Build WhatsApp", """// Inside the 24-hour window: free text. Outside it Meta only accepts an approved template (ea_followup_v1).
const d = $json.data;
const to = d.to.replace('+', '');
const payload = d.whatsapp_window_open
  ? { messaging_product: 'whatsapp', to, type: 'text', text: { preview_url: false, body: d.text } }
  : { messaging_product: 'whatsapp', to, type: 'template', template: { name: d.template || 'ea_followup_v1', language: { code: d.language === 'EN' ? 'en' : 'ar' },
      components: [{ type: 'body', parameters: [{ type: 'text', text: d.text.replace(/\\s*\\n\\s*/g, ' ').slice(0, 1000) }] }] } };
return [{ json: { message_id: d.message_id, payload } }];""", [880, -100])
http(w, "Send WhatsApp", WA_URL, "={{ JSON.stringify($json.payload) }}", [1100, -100], WA_CRED, on_error="continueRegularOutput")
code(w, "WhatsApp result", """const id = $('Build WhatsApp').first().json.message_id;
const wamid = $json.messages && $json.messages[0] && $json.messages[0].id;
return [{ json: { message_id: id, body: wamid ? { status: 'SENT', external_message_id: wamid } : { status: 'FAILED', error: JSON.stringify($json.error || $json).slice(0, 400) } } }];""", [1320, -100])
code(w, "Build email", "const d = $json.data;\nreturn [{ json: { message_id: d.message_id, to: d.to, subject: d.subject || 'Early Arrive', text: d.text } }];", [880, 120])
send_email(w, "Send email", [1100, 120])
code(w, "Email result", """const id = $('Build email').first().json.message_id;
return [{ json: { message_id: id, body: $json.messageId ? { status: 'SENT', external_message_id: $json.messageId } : { status: 'FAILED', error: JSON.stringify($json.error || $json).slice(0, 400) } } }];""", [1320, 120])
http(w, "ERP: delivery status", f"{ERP}/v1/automation/messages/{{{{ $json.message_id }}}}/status", "={{ JSON.stringify($json.body) }}", [1540, 0], ERP_CRED)
w.chain("ERP event", "Config", "Compute signature")
w.link("Verify signature", "WhatsApp?")
w.link("WhatsApp?", "Build WhatsApp", 0)
w.link("WhatsApp?", "Build email", 1)
w.chain("Build WhatsApp", "Send WhatsApp", "WhatsApp result", "ERP: delivery status")
w.chain("Build email", "Send email", "Email result", "ERP: delivery status")
w.dump("03-erp-outbound.json")

# ------------------------------------------------------------------ 04 Staff alerts
w = WF("EA 04 · New task → alert the employee", ["early-arrive", "staff"])
webhook(w, "ERP event", "POST", "ea-staff-alert", [0, 0])
config(w, "Config", [220, 0])
verify(w, [440, 0])
code(w, "One item per person and channel", """// WhatsApp template ea_staff_task_v1: "هلا {{1}}، عندك مهمة جديدة: {{2}} — افتحها من هنا: {{3}}"
const d = $json.data;
const app = $('Config').first().json.appUrl;
const link = d.task_type === 'APPROVAL' && d.details?.approval_id ? `${app}/approvals/${d.details.approval_id}` : `${app}/tasks?task=${d.task_id}`;
const text = d.alert_text.replace(/\\s*\\n\\s*/g, ' ').slice(0, 900);
const out = [];
for (const p of d.notify || []) {
  if (p.mobile) out.push({ json: { channel: 'WHATSAPP', payload: { messaging_product: 'whatsapp', to: p.mobile.replace('+', ''), type: 'template',
    template: { name: 'ea_staff_task_v1', language: { code: 'ar' }, components: [{ type: 'body', parameters: [
      { type: 'text', text: p.name }, { type: 'text', text }, { type: 'text', text: link }] }] } } } });
  if (p.email) out.push({ json: { channel: 'EMAIL', to: p.email, subject: d.subject || `مهمة جديدة: ${d.title}`, text: `هلا ${p.name}،\\n\\n${d.alert_text}\\n\\nافتح المهمة من هنا: ${link}` } });
}
return out;""", [660, 0])
if_equals(w, "WhatsApp?", "={{ $json.channel }}", "WHATSAPP", [880, 0])
http(w, "Send WhatsApp", WA_URL, "={{ JSON.stringify($json.payload) }}", [1100, -100], WA_CRED, on_error="continueRegularOutput")
send_email(w, "Send email", [1100, 120])
w.chain("ERP event", "Config", "Compute signature")
w.chain("Verify signature", "One item per person and channel", "WhatsApp?")
w.link("WhatsApp?", "Send WhatsApp", 0)
w.link("WhatsApp?", "Send email", 1)
w.dump("04-staff-alerts.json")

# ------------------------------------------------------------------ 05 RFQs to suppliers and agents
w = WF("EA 05 · RFQ → suppliers and agents", ["early-arrive", "rfq"])
webhook(w, "ERP event", "POST", "ea-rfq-send", [0, 0])
config(w, "Config", [220, 0])
verify(w, [440, 0])
code(w, "One item per recipient", """// WhatsApp template ea_rfq_v1 (business-initiated): {{1}} name, {{2}} RFQ number, {{3}} one-line summary, {{4}} reply by.
// The supplier's reply opens the 24-hour window and comes back through workflow 01 or 02.
const d = $json.data;
const due = new Date(d.due_at).toISOString().slice(0, 16).replace('T', ' ') + ' UTC';
return (d.recipients || []).map(r => ({ json: r.channel === 'WHATSAPP'
  ? { channel: 'WHATSAPP', recipient_id: r.recipient_id, payload: { messaging_product: 'whatsapp', to: r.to.replace('+', ''), type: 'template',
      template: { name: 'ea_rfq_v1', language: { code: r.language === 'AR' ? 'ar' : 'en' }, components: [{ type: 'body', parameters: [
        { type: 'text', text: r.name }, { type: 'text', text: d.rfq_no }, { type: 'text', text: (r.summary || r.subject || d.rfq_no).slice(0, 500) }, { type: 'text', text: due }] }] } } }
  : { channel: 'EMAIL', recipient_id: r.recipient_id, to: r.to, subject: r.subject, text: r.text } }));""", [660, 0])
if_equals(w, "WhatsApp?", "={{ $json.channel }}", "WHATSAPP", [880, 0])
http(w, "Send WhatsApp", WA_URL, "={{ JSON.stringify($json.payload) }}", [1100, -100], WA_CRED, on_error="continueRegularOutput")
code(w, "WhatsApp result", """const built = $('WhatsApp?').all().filter(i => i.json.channel === 'WHATSAPP');
return $input.all().map((r, i) => ({ json: { recipient_id: built[i].json.recipient_id, status: r.json.messages ? 'SENT' : 'FAILED' } }));""", [1320, -100])
send_email(w, "Send email", [1100, 120])
code(w, "Email result", """const built = $('WhatsApp?').all().filter(i => i.json.channel === 'EMAIL');
return $input.all().map((r, i) => ({ json: { recipient_id: built[i].json.recipient_id, status: r.json.messageId ? 'SENT' : 'FAILED' } }));""", [1320, 120])
http(w, "ERP: recipient status", f"{ERP}/v1/m24/spot-recipients/{{{{ $json.recipient_id }}}}/status", "={{ JSON.stringify({ status: $json.status }) }}", [1540, 0], ERP_CRED)
w.chain("ERP event", "Config", "Compute signature")
w.chain("Verify signature", "One item per recipient", "WhatsApp?")
w.link("WhatsApp?", "Send WhatsApp", 0)
w.link("WhatsApp?", "Send email", 1)
w.chain("Send WhatsApp", "WhatsApp result", "ERP: recipient status")
w.chain("Send email", "Email result", "ERP: recipient status")
w.dump("05-rfq-send.json")

print("workflows →", sorted(p.name for p in OUT.glob("*.json")))
