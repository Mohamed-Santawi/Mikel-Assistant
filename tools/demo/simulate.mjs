#!/usr/bin/env node
// Simulates WhatsApp / email messages exactly as n8n sends them to the ERP, and prints the ERP's decision.
//   node tools/demo/simulate.mjs                       # runs the demo script below
//   node tools/demo/simulate.mjs +966501110001 "وين شحنتي"   # one WhatsApp message
// Needs API_URL (default http://localhost:3000) and N8N_API_KEY (the raw key whose hash is in INTEGRATION_CLIENTS).
const API = process.env.API_URL ?? 'http://localhost:3000';
const KEY = process.env.N8N_API_KEY ?? 'demo-n8n-key-change-me';
const year = new Date().getUTCFullYear();

async function send(channel, from, text, subject) {
  const res = await fetch(`${API}/v1/automation/inbound`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-api-key': KEY },
    body: JSON.stringify({ channel, from, text, subject, external_message_id: `sim-${Date.now()}-${Math.random().toString(36).slice(2)}` }),
  });
  const r = await res.json();
  console.log(`\n▶ ${channel} ${from}: ${text}`);
  if (!res.ok) return console.log('  ERROR', res.status, r), r;
  console.log(`  ${r.action} · intent=${r.intent} · party=${r.party_type}${r.query_no ? ' · ' + r.query_no : ''}`);
  console.log('  ' + r.reply.text.replace(/\n/g, '\n  '));
  if (r.reply?.message_id) {
    await fetch(`${API}/v1/automation/messages/${r.reply.message_id}/status`, {
      method: 'POST', headers: { 'content-type': 'application/json', 'x-api-key': KEY },
      body: JSON.stringify({ status: 'SENT', external_message_id: `wamid.sim.${r.reply.message_id}` }),
    });
  }
  return r;
}

if (process.argv[2]) {
  const to = process.argv[2];
  await send(to.includes('@') ? 'EMAIL' : 'WHATSAPP', to, process.argv[3] ?? 'السلام عليكم', process.argv[4]);
} else {
  await send('WHATSAPP', '966501110001', 'السلام عليكم');
  await send('WHATSAPP', '966501110001', 'وين وصلت شحناتي؟');
  await send('WHATSAPP', '966501110001', `ابغى حالة الحاوية MSCU1234567`);
  await send('WHATSAPP', '966501110001', `وش وضع الفاتورة EA-INV-${year}-90001`);
  await send('WHATSAPP', '966501110001', 'ابغى عرض سعر شحن جوي من الرياض للقاهرة 300 كيلو');
  await send('EMAIL', 'Sarah Johnson <sarah@gulfretail.example>', `Where is EA-AF-${year}-90002 ?`, 'Shipment status');
  await send('EMAIL', 'sarah@gulfretail.example', `Please check EA-AF-${year}-99999`, 'Missing shipment');
  await send('WHATSAPP', '966555000999', `وين شحنتي EA-AF-${year}-90001`);
  await send('WHATSAPP', '966555000998', 'مرحبا، ابي اسعار الشحن البري للدمام');
  await send('WHATSAPP', '966501110002', 'The cargo arrived damaged, I want to file a complaint');
}
