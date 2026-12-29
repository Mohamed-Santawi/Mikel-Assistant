#!/usr/bin/env node
// Runs the Code nodes of n8n/workflows/*.json outside n8n, with n8n's $() / $input / $json mocked,
// against a running ERP. Proves the JavaScript and the ERP contract without an n8n server.
//   API_URL=http://localhost:3000 N8N_API_KEY=... RELAY_SIGNING_SECRET=... node tools/n8n/test_workflows.mjs [relay-capture.log]
import { readFileSync, existsSync } from 'node:fs';
import { createHmac } from 'node:crypto';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const API = process.env.API_URL ?? 'http://localhost:3000';
const KEY = process.env.N8N_API_KEY ?? 'demo-n8n-key-change-me';
const SECRET = process.env.RELAY_SIGNING_SECRET ?? 'dev-secret';
let failures = 0;
const ok = (cond, msg) => { console.log(`${cond ? '  ✓' : '  ✗'} ${msg}`); if (!cond) failures++; };

const wf = (f) => JSON.parse(readFileSync(new URL(`../../n8n/workflows/${f}`, import.meta.url)));
const codeOf = (w, name) => w.nodes.find((n) => n.name === name).parameters.jsCode;

/** Executes one Code node. outputs = { nodeName: [items] } for $('nodeName'). */
function run(js, outputs, input = []) {
  const $ = (name) => ({ first: () => outputs[name][0], all: () => outputs[name] });
  const $input = { all: () => input, first: () => input[0] };
  const $json = input[0]?.json;
  return new Function('$', '$input', '$json', 'require', js)($, $input, $json, require);
}

async function erp(path, body) {
  const r = await fetch(API + path, { method: 'POST', headers: { 'content-type': 'application/json', 'x-api-key': KEY }, body: JSON.stringify(body) });
  return { status: r.status, json: await r.json() };
}

const config = (w, name = 'Config') => {
  const items = run(codeOf(w, name), {});
  items[0].json.relaySecret = SECRET;
  return items;
};

// ---------------------------------------------------------------- 01 WhatsApp inbound
{
  console.log('01 WhatsApp inbound');
  const w = wf('01-whatsapp-inbound.json');
  const cfgV = run(codeOf(w, 'Config (verify)'), {});
  const v = run(codeOf(w, 'Check verify token'), { 'WhatsApp verify (GET)': [{ json: { query: { 'hub.mode': 'subscribe', 'hub.verify_token': cfgV[0].json.waVerifyToken, 'hub.challenge': '12345' } } }], 'Config (verify)': cfgV });
  ok(v[0].json.reply === '12345', 'answers the Meta verification challenge');
  const bad = run(codeOf(w, 'Check verify token'), { 'WhatsApp verify (GET)': [{ json: { query: { 'hub.mode': 'subscribe', 'hub.verify_token': 'wrong', 'hub.challenge': '1' } } }], 'Config (verify)': cfgV });
  ok(bad[0].json.reply === 'forbidden', 'refuses a wrong verify token');

  const meta = { object: 'whatsapp_business_account', entry: [{ id: 'WABA', changes: [{ field: 'messages', value: {
    messaging_product: 'whatsapp', metadata: { phone_number_id: '111' },
    contacts: [{ wa_id: '966501110001', profile: { name: 'Ahmed' } }],
    messages: [{ from: '966501110001', id: `wamid.test.${Date.now()}`, timestamp: String(Math.floor(Date.now() / 1000)), type: 'text', text: { body: 'وين وصلت شحناتي؟' } }],
    statuses: [{ id: 'wamid.out.1', status: 'delivered' }, { id: 'wamid.out.2', status: 'sent' }],
  } }] }] };
  const parsed = run(codeOf(w, 'Parse Meta payload'), { 'WhatsApp message (POST)': [{ json: { body: meta } }] });
  ok(parsed.length === 2 && parsed[0].json.kind === 'message' && parsed[1].json.kind === 'status', 'splits messages and receipts (ignores "sent")');
  const res = await erp('/v1/automation/inbound', parsed[0].json.inbound);
  ok(res.status === 200 && res.json.action === 'REPLY', `ERP answers automatically (${res.json.intent})`);
  const built = run(codeOf(w, 'Build WhatsApp reply'), {}, [{ json: res.json }]);
  ok(built[0].json.payload.to === '966501110001' && built[0].json.payload.text.body.includes('EA-'), 'builds a Graph API text message with the shipment status');
  const replyWamid = `wamid.reply.${Date.now()}`;
  const fakeGraph = [{ json: { messaging_product: 'whatsapp', messages: [{ id: replyWamid }] } }];
  const result = run(codeOf(w, 'Delivery result'), { 'Build WhatsApp reply': built }, fakeGraph);
  ok(result[0].json.body.status === 'SENT', 'reports SENT with the wamid');
  const st = await erp(`/v1/automation/messages/${result[0].json.message_id}/status`, result[0].json.body);
  ok(st.status === 201 || st.status === 200, 'ERP accepts the delivery status');
  const rc = await erp(`/v1/automation/messages/by-external/${encodeURIComponent(replyWamid)}/status`, { status: 'READ' });
  ok(rc.json.updated === true, 'read receipt (✓✓) updates the reply');
  const dup = await erp('/v1/automation/inbound', parsed[0].json.inbound);
  ok(dup.json.action === 'DUPLICATE' && dup.json.reply === null, 'a repeated Meta webhook is ignored');
}

// ---------------------------------------------------------------- 02 Email inbound
{
  console.log('02 Email inbound');
  const w = wf('02-email-inbound.json');
  const mails = [
    { json: { from: { value: [{ address: 'Sarah@GulfRetail.example', name: 'Sarah' }] }, subject: 'Invoices', messageId: `<m${Date.now()}@mail>`, date: new Date().toISOString(),
      text: 'Hi,\nPlease send my open invoices.\n\nOn Mon, 1 Jan 2027 Early Arrive wrote:\n> old text' } },
    { json: { from: { value: [{ address: 'mailer-daemon@mail.example' }] }, subject: 'Undelivered', messageId: '<b@x>', text: 'bounce' } },
    { json: { from: { value: [{ address: 'x@y.example' }] }, headers: { 'auto-submitted': 'auto-replied' }, subject: 'Out of office', messageId: '<o@x>', text: 'away' } },
  ];
  const parsed = run(codeOf(w, 'Parse email'), { 'New email (IMAP)': mails });
  ok(parsed.length === 1, 'skips bounces and auto-replies');
  ok(!parsed[0].json.inbound.text.includes('old text') && parsed[0].json.inbound.from === 'sarah@gulfretail.example', 'strips the quoted thread, lower-cases the sender');
  const res = await erp('/v1/automation/inbound', parsed[0].json.inbound);
  ok(res.json.intent === 'INVOICE' && res.json.reply.subject.startsWith('Re:'), `ERP replies to the email (${res.json.intent})`);
  const built = run(codeOf(w, 'Build email reply'), {}, [{ json: res.json }]);
  ok(built[0].json.to === 'sarah@gulfretail.example', 'email reply goes back to the sender');
  const result = run(codeOf(w, 'Delivery result'), { 'Build email reply': built }, [{ json: { messageId: '<r1@ea>', accepted: ['sarah@gulfretail.example'] } }]);
  ok(result[0].json.body.status === 'SENT', 'reports SENT');
}

// ---------------------------------------------------------------- 03/04/05 Signed ERP events
const log = process.argv[2] ?? '/tmp/mock-n8n.log';
if (existsSync(log)) {
  const events = readFileSync(log, 'utf8').trim().split('\n').map((l) => JSON.parse(l));
  const sign = (body) => { const ts = String(Math.floor(Date.now() / 1000)); return { ts, sig: 'sha256=' + createHmac('sha256', SECRET).update(`${ts}.${JSON.stringify(body)}`).digest('hex') }; };
  const asRequest = (e) => { const { ts, sig } = sign(e.body); return [{ json: { headers: { 'x-ea-timestamp': ts, 'x-ea-signature': sig }, body: e.body } }]; };
  // What the "Compute signature" Crypto node outputs, computed the same way (value expression + secret from Config).
  const cryptoNode = (w, req) => {
    const p = w.nodes.find((n) => n.name === 'Compute signature').parameters;
    const r = req[0].json;
    const value = r.headers['x-ea-timestamp'] + '.' + JSON.stringify(r.body);
    if (!p.value.includes("x-ea-timestamp") || p.action !== 'hmac' || p.type !== 'SHA256') throw new Error('Crypto node misconfigured');
    return [{ json: { expected: createHmac('sha256', SECRET).update(value).digest('hex') } }];
  };
  const verify = (w, cfg, req) => run(codeOf(w, 'Verify signature'), { Config: cfg, 'ERP event': req }, cryptoNode(w, req));

  const need = (name) => { const e = events.findLast((x) => x.body.event_name === name); if (!e) console.log(`  – skipped: no ${name} event captured yet`); return e; };
  console.log('03 Staff reply');
  const e3 = need('api.message.outbound_requested');
  if (e3) {
    const w = wf('03-erp-outbound.json'); const cfg = config(w);
    const e = e3;
    const verified = verify(w, cfg, asRequest(e));
    ok(verified[0].json.event_id === e.body.event_id, 'accepts a correctly signed event');
    let threw = false;
    try { verify(w, cfg, [{ json: { headers: { 'x-ea-timestamp': String(Math.floor(Date.now() / 1000)), 'x-ea-signature': 'sha256=' + '0'.repeat(64) }, body: e.body } }]); } catch { threw = true; }
    ok(threw, 'rejects a forged signature');
    const b = run(codeOf(w, 'Build WhatsApp'), {}, verified);
    ok(b[0].json.payload.type === (e.body.data.whatsapp_window_open ? 'text' : 'template'), `uses ${b[0].json.payload.type} message for the 24-hour window state`);
    const closed = run(codeOf(w, 'Build WhatsApp'), {}, [{ json: { ...verified[0].json, data: { ...verified[0].json.data, whatsapp_window_open: false, template: 'ea_followup_v1' } } }]);
    ok(closed[0].json.payload.template.name === 'ea_followup_v1', 'falls back to the approved template outside the window');
  }
  console.log('04 Staff alerts');
  const e4 = need('wf.task.created');
  if (e4) {
    const w = wf('04-staff-alerts.json'); const cfg = config(w);
    const e = e4;
    const v = verify(w, cfg, asRequest(e));
    const items = run(codeOf(w, 'One item per person and channel'), { Config: cfg }, v);
    ok(items.length >= 1 && items[0].json.payload.template.name === 'ea_staff_task_v1', `alerts ${items[0].json.payload.to} with template ea_staff_task_v1`);
    ok(items[0].json.payload.template.components[0].parameters.length === 3, 'template has the 3 parameters (name, text, link)');
  }
  console.log('05 RFQ send');
  const e5 = need('prc.spot.requested');
  if (e5) {
    const w = wf('05-rfq-send.json'); const cfg = config(w);
    const e = e5;
    const v = verify(w, cfg, asRequest(e));
    const items = run(codeOf(w, 'One item per recipient'), {}, v);
    const wa = items.filter((i) => i.json.channel === 'WHATSAPP'); const em = items.filter((i) => i.json.channel === 'EMAIL');
    ok(items.length === e.body.data.recipients.length, `one message per recipient (${wa.length} WhatsApp, ${em.length} email)`);
    ok(!wa.length || wa[0].json.payload.template.components[0].parameters.length === 4, 'WhatsApp RFQ template has 4 parameters');
    ok(!em.length || em[0].json.text.includes(e.body.data.rfq_no), 'email RFQ carries the RFQ number for the reply');
    const res = run(codeOf(w, 'WhatsApp result'), { 'WhatsApp?': items }, wa.map(() => ({ json: { messages: [{ id: 'x' }] } })));
    ok(!wa.length || res[0].json.status === 'SENT', 'maps the Graph answer to the recipient status');
  }
} else console.log(`(no relay capture at ${log}; skipping 03–05)`);

console.log(failures ? `\n${failures} check(s) failed` : '\nall workflow checks passed');
process.exit(failures ? 1 : 0);
