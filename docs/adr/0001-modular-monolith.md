# ADR 0001 — Modular monolith with one schema per module

**Status:** accepted · **Date:** 2026-12-26

## Context
The FRD package defines 45 modules with clear ownership (schema per module, no cross-schema joins, events between modules).
Phase 1 has 16 modules and a small team.

## Decision
One NestJS application and one PostgreSQL database. Each FRD module is a Nest module that owns exactly one schema (`mNN`),
its routes (`/v1/mNN/...`) and its events. Cross-module calls go through exported services or events.

## Consequences
- One deploy, one transaction model, easy local development.
- Any module can move to its own service later with no data model change (it already owns its schema and events).
- Discipline is needed: lint rule / review check that no service queries another module's schema.
