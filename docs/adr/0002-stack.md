# ADR 0002 — Technology stack

**Status:** accepted · **Date:** 2026-12-26

| Layer | Choice | Why |
| --- | --- | --- |
| Language | TypeScript (strict) everywhere | One language for API, web and generated contracts |
| API | NestJS 11 on Fastify | Module system matches the FRD modules; guards, filters, DI; Fastify for speed |
| Database | PostgreSQL 16 | Required by the package (RLS, schemas, jsonb) |
| SQL access | Kysely + generated types (`kysely-codegen`) | SQL-first: the migrations are the source of truth; full typing without an ORM model to keep in sync; works with many schemas and RLS |
| Migrations | Plain SQL files + small runner with checksums | Reviewable by DBAs and module owners; matches the delivered DDL |
| Validation | zod | Same schemas in API and web |
| Web | Next.js 15, React 19, Tailwind 4 | Team stack; server components; RTL support |
| Auth | Keycloak (OpenID Connect) | Self-hosted in KSA, MFA, roles, customer and partner realms |
| Events | Transactional outbox → Redis Streams | Simple to run; can move to Kafka or NATS without changing producers |
| Files | S3-compatible (MinIO locally) | M30 documents with hash and retention |
| Automation | n8n | WhatsApp, email and supplier RFQ flows (ADR 0005) |
| Tests | vitest, SQL tests | Fast; RLS tested in the database itself |

Rejected: Prisma (weak multi-schema and RLS support, its schema would duplicate the SQL); microservices from day one (cost
without benefit at this size).
