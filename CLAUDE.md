# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repo state: scaffolding

This is an early-phase skeleton. Most domain files are empty or unwritten. `docs/architecture.md` and `docs/data-model.md` hold the design rationale; read those before implementing domain logic.

Current reality check:

- `apps/api/src/index.ts` is a stub Hono "Hello" app. No DB client, routes, migrations, or `AppType` export yet.
- `apps/api/src/db/`, `apps/api/drizzle.config.ts`, `apps/api/src/routes/` do not exist.
- `packages/shared/src/schemas/` is empty. `packages/api-client/src/index.ts` is empty.
- User is building the API + SvelteKit scaffold themselves — don't pre-fill those files unless asked.

## Stack

- **Runtime:** Bun 1.3+ (pinned via `packageManager` + `engines`). Bun runs TypeScript directly — no separate build/transpile step for the API.
- **API:** Hono on Bun + Drizzle ORM + `postgres` driver + Zod (via `@hono/zod-validator`).
- **Web:** SvelteKit 2 + Svelte 5 (runes — `$props()`, `$state()`, `{@render children()}`) + Tailwind 4 + Vite 8 + Vitest 4 with `vitest-browser-svelte` + Playwright.
- **DB:** PostgreSQL 16 (Docker), schema managed by Drizzle Kit migrations.

## Commands

Root runs are Bun workspace fan-outs (`bun run --filter '*' <script>`). From the repo root:

```bash
bun install                 # install all workspaces
bun run dev                 # fan-out dev across workspaces
bun run build               # fan-out build
bun run test                # fan-out test
bun run lint                # fan-out lint
bun run format              # prettier --write across repo
bun run format:check        # CI-friendly format check

# DB commands delegate to @checkin/api:
bun run db:generate         # generate migration SQL from schema.ts
bun run db:migrate          # apply pending migrations
bun run db:studio           # open Drizzle Studio
bun run db:push             # push schema without a migration (dev only)
```

Per-workspace:

```bash
bun run --filter @checkin/api  dev      # hot-reload API (port 5000)
bun run --filter @checkin/web  dev      # SvelteKit dev (port 5173)
bun run --filter @checkin/web  check    # svelte-check (typecheck Svelte)
```

Single test:

- **API** (Bun's built-in runner): `cd apps/api && bun test <file-or-pattern>` — e.g. `bun test users` or `bun test -t "creates a user"`.
- **Web** (Vitest): `cd apps/web && bunx vitest run <pattern>` — omit `run` for watch mode. Browser tests use the Playwright provider, so Playwright browsers must be installed (`bunx playwright install`).

Local Postgres-only (when running the API directly on the host rather than via Compose):

```bash
just db-only                # or: docker compose -f infra/docker-compose.yml up postgres -d
just psql                   # psql shell into the dev DB
just reset                  # down + remove volumes (fresh DB)
```

`just dev` starts the full stack via Docker Compose — but see the caveats below before relying on it.

## Architecture — the load-bearing ideas

### End-to-end type safety without codegen

The stack is designed around one type-flow chain. Changing one link changes every consumer, with TypeScript catching mismatches at compile time:

```
apps/api/src/db/schema.ts   (Drizzle tables — source of truth for DB shape)
          ↓ $inferSelect / $inferInsert
apps/api/src/routes/*.ts    (Hono routes with zValidator — source of truth for HTTP shape)
          ↓ chained .route() calls
apps/api/src/index.ts       (exports `type AppType = typeof app`)
          ↓ import type
packages/api-client/src/index.ts  (hc<AppType>(baseUrl))
          ↓ workspace dep
apps/web/src/lib/**         (fully typed API calls)
```

Two rules this imposes:

1. **Never break the `AppType` inference.** In `apps/api/src/index.ts`, all `.use()` / `.route()` / `.get()` calls must be chained in a single expression. Reassigning `app` or splitting the chain collapses Hono's inferred types to `any` and silently destroys end-to-end safety. If routes feel "any-typed" on the web side, this is almost always the cause.
2. **`@checkin/api-client` depends on `@checkin/api` for types only.** At runtime it only uses `hono/client`. Don't import runtime values from `@checkin/api` in the client — it would pull the server bundle into the browser.

### Why `@checkin/shared` exists separately from Drizzle types

Drizzle is a server-only library (uses `postgres`, Node APIs). The web bundle can't import it. Zod schemas in `@checkin/shared` are the portable contract used by both sides — the server validates requests against them, the client validates forms against them, and `z.infer<>` gives both the same TypeScript type. Don't try to share Drizzle's `$inferSelect` types directly with the web package; route everything cross-boundary through Zod schemas in `@checkin/shared`.

### Workspace dependency graph

```
@checkin/web  →  @checkin/api-client  →  @checkin/api  (types only)
                                      ↘
@checkin/api  →  @checkin/shared  ←──────┘  (both sides import Zod schemas here)
```

When adding a new workspace dependency, remember to `bun install` at the root — the error `"Cannot find module '@checkin/..."` during dev almost always means the workspace link wasn't refreshed.

## Data ownership: API only

Schema and migrations live in `apps/api/src/db/` and nowhere else. The web workspace is pure UI — no Drizzle config, no direct DB access, no `lib/server/db/`. Those were deleted as `sv create` artifacts. If web needs data, it goes through the Hono API via the typed `hc<AppType>` client. Keep it that way.

## Migrations are part of the schema history

When the Drizzle `apps/api/src/db/migrations/` directory exists, it must be committed. The root `.gitignore` should *not* exclude it. Generated migration SQL is how the schema evolves on deployed environments; losing it means losing the ability to migrate forward. Don't edit applied migration files — generate a new one with `bun run db:generate` after schema changes.

## Where to look

- `docs/architecture.md` — system design and decisions (type chain, auth posture, deploy target).
- `docs/data-model.md` — entities, invariants, conflict detection, partial-coverage splitting algorithm.
- `docs/build-guide.md` — **historical.** Original phase-by-phase teaching doc from when CheckIn was scaffolded as an empty-file exercise. Architectural content (type chain, Zod/Drizzle seam, `AppType` rule) is still correct; procedural phase-by-phase instructions are obsolete. Prefer `architecture.md` / `data-model.md` for current design.
- `README.md` — high-level overview for humans (portfolio framing).

## GitNexus usage during scaffolding

The GitNexus block below is auto-managed (anything inside the `<!-- gitnexus:* -->` markers is rewritten by `npx gitnexus analyze`). Its rules — "MUST run impact analysis before editing," "MUST run detect_changes before committing" — are written for a mature codebase. Right now the graph holds 120 symbols and **zero execution flows**, because the API is a stub and no routes are wired.

While scaffolding:

- Skip `impact` on stub/empty files — blast radius of a 9-line `Hello Hono!` is meaningless.
- `query` / `context` return thin results; prefer reading `docs/build-guide.md` for intent and grep for structural navigation.
- `detect_changes` before commit is still useful — catches surprise edits to workspace configs or scaffolded files.
- Re-analyze after each build-guide phase (`npx gitnexus analyze`) — the auto-hook on `git commit` handles most of this.

Treat the GitNexus rules as fully binding once Phase 3 (routes + `AppType` exported) lands and processes > 0.

<!-- gitnexus:start -->
# GitNexus — Code Intelligence

This project is indexed by GitNexus as **checkin** (143 symbols, 140 relationships, 0 execution flows). Use the GitNexus MCP tools to understand code, assess impact, and navigate safely.

> If any GitNexus tool warns the index is stale, run `npx gitnexus analyze` in terminal first.

## Always Do

- **MUST run impact analysis before editing any symbol.** Before modifying a function, class, or method, run `gitnexus_impact({target: "symbolName", direction: "upstream"})` and report the blast radius (direct callers, affected processes, risk level) to the user.
- **MUST run `gitnexus_detect_changes()` before committing** to verify your changes only affect expected symbols and execution flows.
- **MUST warn the user** if impact analysis returns HIGH or CRITICAL risk before proceeding with edits.
- When exploring unfamiliar code, use `gitnexus_query({query: "concept"})` to find execution flows instead of grepping. It returns process-grouped results ranked by relevance.
- When you need full context on a specific symbol — callers, callees, which execution flows it participates in — use `gitnexus_context({name: "symbolName"})`.

## When Debugging

1. `gitnexus_query({query: "<error or symptom>"})` — find execution flows related to the issue
2. `gitnexus_context({name: "<suspect function>"})` — see all callers, callees, and process participation
3. `READ gitnexus://repo/checkin/process/{processName}` — trace the full execution flow step by step
4. For regressions: `gitnexus_detect_changes({scope: "compare", base_ref: "main"})` — see what your branch changed

## When Refactoring

- **Renaming**: MUST use `gitnexus_rename({symbol_name: "old", new_name: "new", dry_run: true})` first. Review the preview — graph edits are safe, text_search edits need manual review. Then run with `dry_run: false`.
- **Extracting/Splitting**: MUST run `gitnexus_context({name: "target"})` to see all incoming/outgoing refs, then `gitnexus_impact({target: "target", direction: "upstream"})` to find all external callers before moving code.
- After any refactor: run `gitnexus_detect_changes({scope: "all"})` to verify only expected files changed.

## Never Do

- NEVER edit a function, class, or method without first running `gitnexus_impact` on it.
- NEVER ignore HIGH or CRITICAL risk warnings from impact analysis.
- NEVER rename symbols with find-and-replace — use `gitnexus_rename` which understands the call graph.
- NEVER commit changes without running `gitnexus_detect_changes()` to check affected scope.

## Tools Quick Reference

| Tool | When to use | Command |
|------|-------------|---------|
| `query` | Find code by concept | `gitnexus_query({query: "auth validation"})` |
| `context` | 360-degree view of one symbol | `gitnexus_context({name: "validateUser"})` |
| `impact` | Blast radius before editing | `gitnexus_impact({target: "X", direction: "upstream"})` |
| `detect_changes` | Pre-commit scope check | `gitnexus_detect_changes({scope: "staged"})` |
| `rename` | Safe multi-file rename | `gitnexus_rename({symbol_name: "old", new_name: "new", dry_run: true})` |
| `cypher` | Custom graph queries | `gitnexus_cypher({query: "MATCH ..."})` |

## Impact Risk Levels

| Depth | Meaning | Action |
|-------|---------|--------|
| d=1 | WILL BREAK — direct callers/importers | MUST update these |
| d=2 | LIKELY AFFECTED — indirect deps | Should test |
| d=3 | MAY NEED TESTING — transitive | Test if critical path |

## Resources

| Resource | Use for |
|----------|---------|
| `gitnexus://repo/checkin/context` | Codebase overview, check index freshness |
| `gitnexus://repo/checkin/clusters` | All functional areas |
| `gitnexus://repo/checkin/processes` | All execution flows |
| `gitnexus://repo/checkin/process/{name}` | Step-by-step execution trace |

## Self-Check Before Finishing

Before completing any code modification task, verify:
1. `gitnexus_impact` was run for all modified symbols
2. No HIGH/CRITICAL risk warnings were ignored
3. `gitnexus_detect_changes()` confirms changes match expected scope
4. All d=1 (WILL BREAK) dependents were updated

## Keeping the Index Fresh

After committing code changes, the GitNexus index becomes stale. Re-run analyze to update it:

```bash
npx gitnexus analyze
```

If the index previously included embeddings, preserve them by adding `--embeddings`:

```bash
npx gitnexus analyze --embeddings
```

To check whether embeddings exist, inspect `.gitnexus/meta.json` — the `stats.embeddings` field shows the count (0 means no embeddings). **Running analyze without `--embeddings` will delete any previously generated embeddings.**

> Claude Code users: A PostToolUse hook handles this automatically after `git commit` and `git merge`.

## CLI

| Task | Read this skill file |
|------|---------------------|
| Understand architecture / "How does X work?" | `.claude/skills/gitnexus/gitnexus-exploring/SKILL.md` |
| Blast radius / "What breaks if I change X?" | `.claude/skills/gitnexus/gitnexus-impact-analysis/SKILL.md` |
| Trace bugs / "Why is X failing?" | `.claude/skills/gitnexus/gitnexus-debugging/SKILL.md` |
| Rename / extract / split / refactor | `.claude/skills/gitnexus/gitnexus-refactoring/SKILL.md` |
| Tools, resources, schema reference | `.claude/skills/gitnexus/gitnexus-guide/SKILL.md` |
| Index, status, clean, wiki CLI commands | `.claude/skills/gitnexus/gitnexus-cli/SKILL.md` |

<!-- gitnexus:end -->
