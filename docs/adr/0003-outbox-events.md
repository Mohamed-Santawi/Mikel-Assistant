# ADR 0003 — Transactional outbox and idempotent inbox

**Status:** accepted · **Date:** 2026-12-26

A change and its event are written in the same database transaction (`mNN.outbox`). A relay running as `ea_relay` publishes
unpublished rows in `created_at` order to Redis Streams (one stream per event prefix), then sets `published_at`. Failures
increase `attempts` and keep `last_error`; after 10 attempts the row is reported in M35 as dead-letter.

Receivers record `(consumer, idempotency_key)` in their own `inbox` in the same transaction as their reaction, so a
repeated delivery changes nothing. The API uses the same inbox (consumer `api`) for `Idempotency-Key` on POST requests.
