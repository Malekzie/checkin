# Building CheckIn from scratch

This repo is a skeleton. Every file is empty. Your job is to fill them in, one at a time, understanding what each piece does before you move on. This doc is your roadmap.

**The goal:** a shift management platform. Hono + Drizzle + Bun backend, SvelteKit frontend, PostgreSQL, all TypeScript. Deployed eventually, but the first milestone is just `/health` responding on the API and a SvelteKit page that calls it successfully.

**How to use this doc:** work top-to-bottom. Don't skip around. Each section builds on the previous one. When you finish a section, the repo should be in a working state — you should be able to commit. If something doesn't work, fix it before moving on; don't accumulate broken state.

---

## Phase 0: Prep

Before you write code, install the tools you'll need:

- **Bun** 1.3+ — `curl -fsSL https://bun.sh/install | bash` (or Windows: `powershell -c "irm bun.sh/install.ps1|iex"`)
- **Docker Desktop** — for Postgres
- **just** — `winget install Casey.Just` on Windows, `brew install just` on macOS
- **Git** and a **GitHub account**
- An editor — **VS Code** with the Svelte and ESLint extensions is the simplest path

Then:

```bash
cd checkin
git init
git add .
git commit -m "initial empty scaffold"
```

Push to a fresh GitHub repo so you have somewhere to save your work as you go.

---

## Phase 1: Root config files

These files don't do anything interesting on their own but everything else depends on them.

### `package.json` (root)

This is the **monorepo root manifest**. Not a real package, just the coordinator. It needs:

- A `name`, `version`, and `"private": true` (so you can never accidentally publish it)
- A `workspaces` array listing the folders that contain sub-packages. Yours will be `["apps/*", "packages/*"]`.
- A `scripts` section with top-level commands: `dev`, `build`, `test`, `lint`, `format`, and the database ones (`db:generate`, `db:migrate`, `db:studio`). Each should use `bun run --filter '*' <script>` to fan out to workspaces, except the db ones which should use `bun run --filter @checkin/api db:<thing>`.
- A small `devDependencies` section with `prettier` and `typescript` — tools used across the whole repo.
- `"engines": { "bun": ">=1.3.0" }` and `"packageManager": "bun@1.3.12"` so teammates (or future you) don't accidentally use the wrong runtime.

**What you'll learn here:** how Bun workspaces work. Read <https://bun.com/docs/cli/install#workspaces>.

### `.gitignore`

Standard fare for a Bun + Node + Svelte project. Include:

- `node_modules/`, `.bun/`, `dist/`, `build/`, `.svelte-kit/`, `.vite/`
- `.env` and `.env.*.local` (but **not** `.env.example`)
- `*.log`, `.DS_Store`, IDE folders
- **Do NOT** ignore `apps/api/src/db/migrations/` — those are part of your schema history and must be committed.

### `.env.example`

A template `.env` file, committed to the repo so teammates know what variables exist. Populate real values in `.env` (which is gitignored). You'll need at minimum:

- `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`, `POSTGRES_PORT`
- `DATABASE_URL` — the full Postgres connection string used by the API
- `WEB_ORIGIN` — the allowed CORS origin (`http://localhost:5173` in dev)
- `PUBLIC_API_URL` — what the SvelteKit app uses to reach the API
- Auth secrets (add these when you wire up Better Auth)

### `.editorconfig`, `.prettierrc.json`, `bunfig.toml`

Boilerplate consistency tooling.

- `.editorconfig` — tells any editor the indent style, charset, line endings. Two spaces everywhere except `*.cs` and `Makefile`-style files.
- `.prettierrc.json` — formatting rules. Single quotes, trailing commas, 100 char line width, and include `prettier-plugin-svelte` in the `plugins` array.
- `bunfig.toml` — Bun's config file. Mostly empty for now. Look up the docs at <https://bun.com/docs/runtime/bunfig> when you have a reason to add something.

### `justfile`

Your top-level task runner. Recipes you'll want from day one:

- `default` — lists all recipes (calls `just --list`)
- `setup` — copies `.env.example` to `.env`, runs `bun install`
- `dev` — `docker compose -f infra/docker-compose.yml up`
- `db-only` — starts just Postgres, for when you're running the API directly with `bun run dev`
- `down`, `reset`, `logs`, `psql` — Docker Compose conveniences
- `db-generate`, `db-migrate`, `db-studio` — Drizzle commands (delegated to the api workspace)

Syntax reference: <https://github.com/casey/just>. Also put `set dotenv-load := true` at the top so `.env` gets loaded automatically.

---

## Phase 2: Database first

This is the heart of the project. Build the database layer before anything else — it's the source of truth that the rest of the stack derives types from.

### `infra/docker-compose.yml`

One service for now: `postgres`. Use the `postgres:16-alpine` image. You'll want:

- Environment variables reading from `.env` (`POSTGRES_USER`, etc.)
- A named volume so data persists across `docker compose down`
- A `healthcheck` using `pg_isready` so other services can wait for it
- Port `5432` mapped to the host

You'll add API and web services later in Phase 4. Starting minimal keeps things understandable.

### `apps/api/package.json`

The API package manifest. Key fields:

- `"name": "@checkin/api"`, `"type": "module"`, `"private": true`
- Scripts: `dev` (`bun run --hot src/index.ts`), `start`, `build`, `test`, `lint`, plus the db scripts (`db:generate` → `drizzle-kit generate`, `db:migrate` → `bun run src/db/migrate.ts`, `db:studio` → `drizzle-kit studio`, `db:push` → `drizzle-kit push`)
- Dependencies you'll need: `hono`, `@hono/zod-validator`, `drizzle-orm`, `postgres`, `zod`, `@checkin/shared` (as `workspace:*`)
- Dev dependencies: `@types/bun`, `drizzle-kit`, `typescript`

Add `better-auth` when you get to Phase 6.

### `apps/api/tsconfig.json`

Strict TypeScript for Bun. Important flags:

- `"strict": true`, `"noUncheckedIndexedAccess": true`, `"noImplicitOverride": true`
- `"moduleResolution": "bundler"`, `"module": "ESNext"`, `"target": "ESNext"`
- `"allowImportingTsExtensions": true`, `"noEmit": true` (Bun runs TS directly; no emit needed)
- `"types": ["bun"]`

Reference: <https://bun.com/docs/typescript>.

### `apps/api/drizzle.config.ts`

Tells `drizzle-kit` where your schema lives and where to output migrations. Minimal config:

- `schema: './src/db/schema.ts'`
- `out: './src/db/migrations'`
- `dialect: 'postgresql'`
- `dbCredentials.url`: read from `process.env.DATABASE_URL`

Docs: <https://orm.drizzle.team/docs/kit-overview>.

### `apps/api/src/db/schema.ts` ⭐

**The single source of truth for your database.** This is one of the most important files in the project.

Start small. Define a `users` table with:

- `id` (uuid, primary key, `defaultRandom()`)
- `email` (varchar 256, not null, unique)
- `firstName`, `lastName` (varchar 100, not null)
- `role` (a pgEnum: `'employee' | 'manager' | 'admin'`, default `'employee'`)
- `seniorityDate` (timestamp with timezone, nullable)
- `createdAt`, `updatedAt` (timestamp with timezone, defaultNow)

At the bottom of the file, export inferred types:

```ts
export type User = typeof users.$inferSelect;
export type NewUser = typeof users.$inferInsert;
```

These types are **automatically derived from the schema**. Change a column, TypeScript updates everywhere.

Docs: <https://orm.drizzle.team/docs/column-types/pg>.

### `apps/api/src/db/index.ts`

The database client. This file:

1. Imports `drizzle` from `drizzle-orm/postgres-js` and `postgres` from `postgres`
2. Reads `DATABASE_URL` from env
3. Creates a postgres.js client (with sensible pool settings: `max: 10`, `idle_timeout: 20`)
4. Wraps it with `drizzle(client, { schema })`
5. Exports the wrapped `db` and re-exports everything from `./schema`

Now `import { db, users } from '../db'` works anywhere.

### `apps/api/src/db/migrate.ts`

A small script that runs pending migrations. It should:

1. Connect to the DB
2. Call `migrate(db, { migrationsFolder: './src/db/migrations' })`
3. Close the connection and exit

Runs via `bun run src/db/migrate.ts`. You'll invoke it after generating migrations.

### Milestone check

At this point:

```bash
# Start just Postgres
just db-only

# Generate the initial migration from your schema
cd apps/api
bun run db:generate

# Inspect it — you should see SQL in apps/api/src/db/migrations/
ls src/db/migrations

# Apply it
bun run db:migrate

# Open Drizzle Studio to browse the database
bun run db:studio
```

If the `users` table exists in Drizzle Studio, Phase 2 is done. **Commit here.**

---

## Phase 3: The API

Time to wire up HTTP.

### `packages/shared/package.json`

Tiny package. Just:

- `"name": "@checkin/shared"`, `"type": "module"`, `"private": true`
- `main` and `types` both pointing at `./src/index.ts`
- One dependency: `zod`

### `packages/shared/src/schemas/users.ts`

Zod schemas for user validation. Define:

- `userRoleSchema` — `z.enum(['employee', 'manager', 'admin'])`
- `createUserSchema` — object with `email`, `firstName`, `lastName`, optional `role`
- `userIdParamSchema` — `z.object({ id: z.string().uuid() })`
- `userSchema` — the response shape, matching the Drizzle select shape

At the bottom: `export type CreateUserInput = z.infer<typeof createUserSchema>;` etc.

**Why is this separate from Drizzle's types?** Because the web package shouldn't import Drizzle (it's a server-side library). Zod schemas work in the browser. This is the clean seam.

### `packages/shared/src/schemas/index.ts` and `packages/shared/src/index.ts`

Barrel exports. `index.ts` re-exports from `./schemas` so consumers can `import { createUserSchema } from '@checkin/shared'`.

### `apps/api/src/routes/users.ts`

Your first route file. A Hono sub-app that exports handlers for:

- `GET /` — list all users from the db
- `GET /:id` — get one, 404 if missing (use `zValidator('param', userIdParamSchema)`)
- `POST /` — create a user (use `zValidator('json', createUserSchema)`)

Use Drizzle queries: `db.select().from(users)`, `db.select().from(users).where(eq(users.id, id))`, `db.insert(users).values(input).returning()`.

Return `c.json(data)` for success, `c.json({ error: '...' }, 404)` for errors.

Docs: <https://hono.dev/docs/guides/validation>, <https://orm.drizzle.team/docs/select>.

### `apps/api/src/index.ts` ⭐

The Hono app entry point. Structure:

1. Create `new Hono()`
2. Chain `.use()` calls for middleware: `logger()`, `prettyJSON()`, `cors({ origin: ..., credentials: true })`
3. Chain `.get('/health', c => c.text('Healthy'))` for the health check
4. Chain `.route('/api/users', users)` to mount the users sub-app
5. Export a default object `{ port, fetch: app.fetch }` — this is what Bun.serve looks for when you run the file
6. **Critically:** `export type AppType = typeof app;` at the bottom — this is what the api-client package will import

The `typeof app` export is the secret sauce. Because you chained everything in one expression, TypeScript can infer every route, param, and response shape from this one type.

Docs: <https://hono.dev/docs/concepts/stacks>, <https://hono.dev/docs/getting-started/bun>.

### Milestone check

With Postgres running (`just db-only`):

```bash
cd apps/api
bun install
bun run dev
```

In another terminal:

```bash
curl http://localhost:5000/health
# Should print: Healthy

curl http://localhost:5000/api/users
# Should print: []

curl -X POST http://localhost:5000/api/users \
  -H "Content-Type: application/json" \
  -d '{"email":"rob@example.com","firstName":"Rob","lastName":"Test"}'

curl http://localhost:5000/api/users
# Should show your user
```

If that works, **commit**. You now have a working API.

---

## Phase 4: The frontend

Bring SvelteKit into the picture.

### `apps/web/package.json`

Run `bunx sv create .` inside `apps/web` if you want scaffolding help, or write the package.json by hand with:

- `@sveltejs/kit`, `svelte`, `@sveltejs/adapter-node`, `@sveltejs/vite-plugin-svelte`, `vite`
- Dev deps: `svelte-check`, `typescript`, `eslint`, `typescript-eslint`, `eslint-plugin-svelte`, `eslint-config-prettier`, `globals`, `vitest`, `@types/bun`
- Workspace deps: `@checkin/api-client` (as `workspace:*`)

### `apps/web/svelte.config.js`, `vite.config.ts`, `tsconfig.json`, `eslint.config.js`

Stock SvelteKit configs. Use `adapter-node`. Tsconfig extends `./.svelte-kit/tsconfig.json`.

Reference: any fresh `bunx sv create` output.

### `apps/web/src/app.html`, `app.d.ts`

Standard SvelteKit shell files. `app.html` is the HTML template; `app.d.ts` is where you extend the `App.Locals` type later (for auth session data).

### `packages/api-client/package.json`

- `"name": "@checkin/api-client"`, `"type": "module"`, `"private": true`
- Dependencies: `hono` (for the `hc` client helper), and **`@checkin/api`** as `workspace:*`
- That last part is key — the client package depends on the api package **for its types only**. Hono's type system resolves everything at compile time.

### `packages/api-client/src/index.ts` ⭐

The typed fetch client. Just a few lines:

```ts
import { hc } from 'hono/client';
import type { AppType } from '@checkin/api';

export function createClient(baseUrl: string) {
  return hc<AppType>(baseUrl, {
    init: { credentials: 'include' },
  });
}
```

Export the return type too so callers can type-annotate.

**The magic:** any change to routes in `apps/api/src/index.ts` instantly flows here via `AppType`. No codegen. No OpenAPI. Just TypeScript.

### `apps/web/src/lib/api/client.ts`

Thin wrapper around `@checkin/api-client` that:

- Reads `PUBLIC_API_URL` from `$env/dynamic/public`
- Calls `createClient(baseUrl)`
- Exports the instance

So every route can do `import { api } from '$lib/api/client'` and get a typed client.

### `apps/web/src/routes/+layout.svelte`, `+page.svelte`, `health/+page.*`

- `+layout.svelte` — shared layout (header, nav, etc.). Svelte 5 syntax: `let { children } = $props();` then `{@render children()}`.
- `+page.svelte` — landing page. Minimal content.
- `health/+page.server.ts` — a `load` function that calls `api.health.$get()`, reads the response, returns `{ ok, message }`.
- `health/+page.svelte` — displays the result.

### Add web to docker-compose.yml

Now that you have the web app, add an `api` and `web` service to `infra/docker-compose.yml`. Both use the `oven/bun:1` image, mount the repo as a volume, and run `bun install && bun run --filter @checkin/<name> dev`.

### Milestone check

```bash
just down
just dev
```

Open <http://localhost:5173>. Navigate to `/health`. You should see "Healthy" coming from the API. **Commit.**

At this point you have end-to-end type-safe full-stack. Change the `/health` endpoint in the API to return `c.json({ status: 'ok' })` instead of `c.text('Healthy')` — the SvelteKit code should fail to compile until you update it to handle the new shape. That's the whole point of the stack.

---

## Phase 5: Domain — Shifts and Trades

Now you build the actual product. Each entity follows the same pattern:

1. **Schema** — add tables to `apps/api/src/db/schema.ts`, generate + migrate
2. **Shared types** — add Zod schemas in `packages/shared/src/schemas/`
3. **Domain logic** — pure functions in `apps/api/src/domain/` (conflict detection, trade eligibility rules, etc.)
4. **Services** — use case orchestration in `apps/api/src/services/` (`postShiftToBillboard`, `acceptTradeOffer`, etc.)
5. **Routes** — HTTP handlers in `apps/api/src/routes/`
6. **UI** — pages in `apps/web/src/routes/`

Build in this order:

1. **Shifts** — the `shifts` table with a `tstzrange` column (Drizzle's pg has custom types; you'll need a helper). Endpoints to list, get by id, create, assign. Conflict detection in `domain/conflict-detection.ts`.
2. **Trade offers** — billboard + direct. Start with full shifts, skip partial coverage initially.
3. **Partial coverage** — the tricky one. See `docs/data-model.md` for the splitting algorithm.
4. **PTO balances** — simpler, straightforward CRUD-ish.

For each, write a unit test in `apps/api/__tests__/` before the route. Use `bun test` — no extra deps needed.

---

## Phase 6: Auth

Once the domain works, add Better Auth.

Rough steps:

1. `bun add better-auth` in the api workspace
2. Create `apps/api/src/lib/auth.ts` with `betterAuth({ ... })` configuration — point it at Drizzle + Postgres
3. Mount the auth handler: `.on(['POST', 'GET'], '/api/auth/*', (c) => auth.handler(c.req.raw))`
4. Generate Better Auth's tables and run migrations
5. Add `apps/api/src/middleware/require-auth.ts` that validates the session
6. On the web side: `bun add better-auth` and wire up a session store

Full docs at <https://www.better-auth.com/docs>.

---

## Phase 7: CI

Write the GitHub Actions workflows last. By now you know what the build should look like:

- `web-ci.yml` — checkout, setup-bun, `bun install --frozen-lockfile`, lint, typecheck, test, build. Path-filtered on `apps/web/**` and `packages/**`.
- `api-ci.yml` — same but with a Postgres service container, and runs `bun test` plus a build.
- `e2e.yml` — optional, runs both stacks together with Playwright. Skip for MVP.

Use `oven-sh/setup-bun@v2` for Bun installation.

---

## Phase 8: Deployment

Not urgent, but the target is:

- **Database:** managed Postgres on DigitalOcean or Neon (free tier)
- **API:** DigitalOcean App Platform or Fly.io, running the Dockerized Bun container
- **Web:** Vercel (best SvelteKit DX) or DigitalOcean alongside the API

Set up a custom domain and HTTPS. This is the "live demo link" a recruiter clicks from your resume.

---

## When you get stuck

- **Type errors from Drizzle** — 90% of the time, you forgot to regenerate types after a schema change. `bun run db:generate` and restart your TS server.
- **Hono RPC types are `any`** — the `AppType` export at the bottom of `apps/api/src/index.ts` isn't being inferred. Make sure you're chaining all your `.route()` calls in one expression, not reassigning `app`.
- **"Cannot find module '@checkin/shared'"** — you forgot `bun install` after adding a workspace dependency.
- **Postgres container won't start** — check ports. You probably have another Postgres running on 5432.

---

## Quality bar

Before you call any phase "done," ask yourself:

- Is there at least one test for the thing I just built?
- Is the README still accurate?
- Did I commit with a meaningful message?
- Would a future me understand this code in 3 months?

Portfolio projects are evaluated on craft, not feature count. One polished module beats five half-baked ones.

---

## Stretch goals worth considering

Once the MVP is shippable:

- **OpenTelemetry tracing** through the whole stack. Shows production-grade thinking.
- **Rate limiting** on the API (Hono has middleware for this).
- **Redis** for session storage and as a pub/sub for real-time.
- **Playwright E2E tests** as a GitHub Actions workflow.
- **A status page** at `/status` showing DB connectivity, version, uptime.

Each of these is a resume bullet on its own. Don't chase them until the core works.

---

Good luck. The boring parts are the ones that make this a real project.
