# CheckIn — Architecture

This document captures the load-bearing design decisions. If something in the code surprises you, the *why* should be here. If it isn't, update this file.

## Goal

A shift management platform for shift-based workforces (airlines, hospitals, hospitality, manufacturing). Core value: fast, honest shift trades with conflict-aware scheduling and real partial-coverage support — not just full swaps.

Built as a portfolio project. "Good" means an external reviewer can open the repo, understand the architecture in fifteen minutes, and see patterns that hold up in a production codebase.

## System shape

Three deployable surfaces, plus two type-only packages that hold the contract between them.

```
┌─────────────────┐         ┌─────────────────┐         ┌─────────────────┐
│ apps/web        │ ──HTTP─▶│ apps/api        │ ──SQL──▶│ PostgreSQL 16   │
│ SvelteKit 2     │         │ Hono on Bun     │         │                 │
│ Svelte 5        │         │ Drizzle ORM     │         │                 │
└─────────────────┘         └─────────────────┘         └─────────────────┘
         ▲                           ▲
         │ imports types only        │ imports
         │                           │
┌─────────────────┐         ┌─────────────────┐
│ @checkin/       │         │ @checkin/       │
│ api-client      │         │ shared          │
│ (hc<AppType>)   │         │ (Zod schemas)   │
└─────────────────┘         └─────────────────┘
```

- **apps/api** — Hono HTTP server on Bun. Owns the database, schema, migrations, and all business logic. Single source of truth for data shape.
- **apps/web** — SvelteKit SSR app. Pure UI — no direct DB access, no Drizzle imports. Talks to the API over HTTP via the typed client.
- **@checkin/shared** — Zod schemas used by both sides. The portable validation contract.
- **@checkin/api-client** — Thin wrapper exporting `hc<AppType>` from the API. Type-only dependency on the API at the package boundary.

## Type flow — the core architectural idea

End-to-end type safety without codegen, OpenAPI, or a separate build step. One change to the database shape ripples through every consumer at compile time.

```
apps/api/src/db/schema.ts     ─┐
  (Drizzle tables)             │  $inferSelect / $inferInsert
                               ▼
apps/api/src/routes/*.ts      ─┐
  (Hono routes + zValidator)   │  chained .route() calls preserve types
                               ▼
apps/api/src/index.ts         ─┐
  export type AppType =        │  import type only
    typeof app                 │
                               ▼
packages/api-client/src/index.ts
  hc<AppType>(baseUrl)        ─┐
                               │  workspace dep
                               ▼
apps/web/src/lib/**
  fully typed fetch calls
```

Two rules this imposes:

1. **Never break `AppType` inference.** In `apps/api/src/index.ts` all `.use()`, `.get()`, `.route()` calls must be one chained expression. Splitting the chain or reassigning `app` collapses inferred route types to `any`. If the web side starts showing `any`-typed responses, this is almost always the cause.
2. **`@checkin/api-client` depends on `@checkin/api` for types only.** Runtime uses `hono/client`. Importing runtime values from `@checkin/api` into the browser bundle pulls the server in with it.

### Why `@checkin/shared` exists separately from Drizzle's inferred types

Drizzle is server-only (pulls in `postgres`, Node APIs). The browser bundle can't import it. Zod schemas are the portable seam — server validates requests against them, client validates forms against them, and `z.infer<>` gives both sides the same TypeScript type. Don't try to share Drizzle's `$inferSelect` types directly with the web package — route everything cross-boundary through Zod in `@checkin/shared`.

## Data ownership

The API owns data. Period.

- Schema lives in `apps/api/src/db/schema.ts`.
- Migrations live in `apps/api/src/db/migrations/` and **must be committed**.
- Drizzle config lives in `apps/api/drizzle.config.ts`.
- Web has no Drizzle install, no DB connection, no `lib/server/db/`. Those were deleted as `sv create` artifacts.

If the web layer needs data, it calls the API. No shortcuts via SvelteKit server routes hitting the DB directly.

## Auth posture

**Plan:** Better Auth (server-side sessions, not JWT) owned by the API.

- API issues a session cookie on login (`HttpOnly`, `Secure`, `SameSite=Strict`), stored in a Postgres session table.
- Every protected API route runs session middleware that reads the cookie, looks up the session row, attaches `user` to the Hono context.
- Web sends the cookie automatically (`credentials: 'include'` in the `hc` client). Web never holds the signing secret, never cryptographically verifies the session itself.
- SvelteKit's role is passive: `hooks.server.ts` calls `GET /api/auth/session` once per request to resolve `event.locals.user`, which pages read for UI gating. The authoritative check is always the API middleware on the protected route.

**Why sessions over JWT:** revocation is instant (delete the row), no signing-key rotation pain, no refresh-token dance. JWT becomes interesting if we split the API into multiple services or need stateless auth for scale — not the case for this repo.

**What web *never* does:** cryptographic verification. Web can read unverified claims for display if it ever gets a JWT, but must never trust them for authorization decisions.

## Validation

Zod schemas in `@checkin/shared` are the shared contract.

- **Server:** `@hono/zod-validator` wraps each route; invalid requests are rejected with a 400 before the handler runs.
- **Client:** the same schemas validate form input before POST. Forms that submit bad data fail locally, fast.

Keep the Zod schemas *shape-only*. Business rules (shift conflicts, trade eligibility) belong in the API's domain layer, not in validators.

## Testing

- **Unit tests** in `apps/api/` — Bun's built-in test runner. Pure functions (conflict detection, partial-coverage splitting) test without a DB.
- **Integration tests** — hit a real Postgres, ideally the test container from `docker-compose.yml`. Don't mock Drizzle; the schema/DB interaction is exactly what we want to exercise.
- **Web tests** — Vitest 4 with `vitest-browser-svelte` + Playwright provider for component tests. Server code tests run under Node.
- **E2E** — deferred. Add Playwright flows once there's UI worth asserting against.

CI runs format-check, typecheck (svelte-check), tests, and build. No deploy workflow until the target host is decided.

## Deploy target

**Undecided.** Candidates: Fly.io, DigitalOcean App Platform, Railway. Managed Postgres from whichever provider wins or Neon. Web possibly on Vercel for best SvelteKit DX with the API elsewhere. CI is deliberately host-agnostic for now — the workflow is lint/test/build only.

## Rejected / deferred

- **SvelteKit-only full-stack.** Rejected at project inception. Easier to ship but loses the demo-worthy type chain and the separation needed to add a mobile client later (original inspiration has both mobile + web).
- **.NET API.** Considered (author's background is .NET). Deferred to a possible future rewrite — a TypeScript-first version ships first.
- **OpenAPI / codegen.** Unnecessary given Hono's RPC mode. One less build step to maintain.
- **Field-level permissions in the API.** Row-level is enough for v1. Revisit when the domain demands it.

## Non-obvious decisions worth flagging

- **Bun over Node.** Native TypeScript execution (no transpile step in dev), fast install, fewer moving parts. Trade-off: slightly smaller ecosystem and occasional sharp edges with packages that assume Node. Acceptable for a greenfield project.
- **Drizzle over Prisma.** Keeps TypeScript types close to the SQL. No separate generate step beyond migrations. Studio is good enough. Prisma's UX is arguably smoother but the second-codegen-step + query-engine runtime dependency were not worth it.
- **Tailwind 4 + Svelte 5 runes.** Both on the bleeding edge. Accepting the churn because starting fresh on stable-but-older versions would age the codebase the moment it ships.

## When this doc is wrong

It will be. Update it when you make an architectural decision worth remembering. If you're about to add a third surface, change how auth flows, or break the type chain for a reason — write down *why* first, here.
