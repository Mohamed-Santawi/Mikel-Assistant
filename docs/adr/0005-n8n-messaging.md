# ADR 0005 — WhatsApp, email and supplier RFQs through n8n, governed by M35

**Status:** accepted and built (client confirmation pending, gap G-05) · **Date:** 2026-12-26

The FRDs have no module for inbound customer messages or for sending RFQs to suppliers and agents, yet the business needs
both. Decision: build them as n8n workflows that use the ERP API as their only data source.

- Channels: WhatsApp Business Cloud API (official; templates for messages outside the 24-hour window) and the company mailbox.
- n8n authenticates as an M35 API client with narrow scopes (read job status, invoices, quotations; create M27 queries and
  M31 tasks; create M24 spot requests).
- Inbound message → classify → if the answer is in the ERP (shipment status, invoice copy, quotation status) reply; else
  create an M31 task for the right team and notify the employee.
- RFQ: M24 spot request / M25 requisition → n8n sends to selected suppliers → replies parsed → M24 answers / M25 supplier
  quotes → M31 review task.
- Consent: only contacts with `m23.contact_consents` WHATSAPP = GRANTED receive WhatsApp messages.
- Every message in or out is logged through M35 (`api_messages`).
