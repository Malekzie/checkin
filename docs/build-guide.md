# CheckIn — Build Checklist

Operational checklist for bringing the API + web online end-to-end. Architecture decisions live in [`architecture.md`](./architecture.md); the domain model lives in [`data-model.md`](./data-model.md). This file is *what to do*, in order, with checkpoints you can verify.

Work top-to-bottom. Each phase ends with a checkpoint — if the checkpoint fails, don't move on. Commit at each checkpoint.

---

## Phase 0 — Confirm baseline

You should already have:

- [x] `bun install` runs cleanly from the repo root
- [x] `.env` exists (copy of `.env.example`), values match `docker-compose.yml` defaults (`checkin` / `checkin_dev`)
- [x] `just db-only` starts Postgres on 5432
- [x] `just psql` drops you into `checkin_dev` as user `checkin`

**Checkpoint:** `just psql` → prompt reads `checkin_dev=#`. Exit with `\q`. Commit.

---

## Phase 1 — Drizzle + first migration

The API owns all DB work. Web does not get a Drizzle install.

### Install (if not already pinned)

```bash
cd apps/api
bun add drizzle-orm postgres
bun add -D drizzle-kit
```

(Root `package.json` already has these as workspace deps — this just ensures the api workspace sees them.)

### Files to create

- [ ] `apps/api/drizzle.config.ts`

  ```ts
  import { defineConfig } from 'drizzle-kit'

  if (!process.env.DATABASE_URL) throw new Error('DATABASE_URL is not set')

  export default defineConfig({
    schema: './src/db/schema.ts',
    out: './src/db/migrations',
    dialect: 'postgresql',
    dbCredentials: { url: process.env.DATABASE_URL },
    verbose: true,
    strict: true,
  })
  ```

- [ ] `apps/api/src/db/schema.ts` — minimal starter. Real domain schema comes after auth lands.

  ```ts
  import { pgTable, uuid, varchar, timestamp, pgEnum, check } from 'drizzle-orm/pg-core'
  import { sql } from 'drizzle-orm'

  export const department = pgEnum('department', ['ramp', 'bagroom', 'tow', 'dispatch'])
  export const tier = pgEnum('tier', ['agent', 'lead', 'supervisor', 'dm'])

  export const users = pgTable('users', {
    id: uuid('id').primaryKey().defaultRandom(),
    email: varchar('email', { length: 256 }).notNull().unique(),
    firstName: varchar('first_name', { length: 100 }).notNull(),
    lastName: varchar('last_name', { length: 100 }).notNull(),
    department: department('department').notNull(),
    tier: tier('tier').notNull(),
    seniorityDate: timestamp('seniority_date', { withTimezone: true }),
    createdAt: timestamp('created_at', { withTimezone: true }).notNull().defaultNow(),
    updatedAt: timestamp('updated_at', { withTimezone: true }).notNull().defaultNow(),
  }, (t) => [
    check('dispatch_tier_check', sql`NOT (${t.department} = 'dispatch' AND ${t.tier} IN ('agent', 'lead'))`),
  ])

  export type User = typeof users.$inferSelect
  export type NewUser = typeof users.$inferInsert
  ```

- [ ] `apps/api/src/db/index.ts`

  ```ts
  import { drizzle } from 'drizzle-orm/postgres-js'
  import postgres from 'postgres'
  import * as schema from './schema'

  if (!process.env.DATABASE_URL) throw new Error('DATABASE_URL is not set')

  const client = postgres(process.env.DATABASE_URL, { max: 10, idle_timeout: 20 })

  export const db = drizzle(client, { schema })
  export * from './schema'
  ```

- [ ] `apps/api/src/db/migrate.ts`

  ```ts
  import { migrate } from 'drizzle-orm/postgres-js/migrator'
  import { db } from './index'

  await migrate(db, { migrationsFolder: './src/db/migrations' })
  console.log('migrations applied')
  process.exit(0)
  ```

### Generate + apply

```bash
cd apps/api
bun run db:generate        # writes SQL to src/db/migrations/
bun run db:migrate         # applies it
```

**Checkpoint:**

```bash
bun run db:studio
```

Drizzle Studio opens. `users` table exists, empty. Close with Ctrl-C. **Commit both the schema file and the generated migration SQL.** The migrations directory is part of the schema history — never gitignore it.

---

## Phase 2 — Hono shell with AppType

Rewrite `apps/api/src/index.ts` into the real entry point. Chain everything — do not split `.use()` / `.route()` across multiple statements or `AppType` inference dies.

- [ ] Replace `apps/api/src/index.ts`:

  ```ts
  import { Hono } from 'hono'
  import { logger } from 'hono/logger'
  import { cors } from 'hono/cors'

  const app = new Hono()
    .use('*', logger())
    .use(
      '/api/*',
      cors({
        origin: process.env.WEB_ORIGIN ?? 'http://localhost:5173',
        credentials: true,
      })
    )
    .get('/health', (c) => c.json({ ok: true }))

  export type AppType = typeof app

  export default {
    port: Number(process.env.PORT) || 5000,
    fetch: app.fetch,
  }
  ```

### Run it

```bash
cd apps/api
bun run dev
```

**Checkpoint:**

```bash
curl http://localhost:5000/health
# {"ok":true}
```

If it binds port 3000, your `export default` didn't include `port` — fix that. Commit.

---

## Phase 3 — Better Auth with Drizzle (Postgres)

Reference: <https://www.better-auth.com/docs/integrations/hono>

The Hono+Cloudflare example you were working from uses D1; our stack is Postgres via Drizzle. Same shape, different adapter.

### Install

```bash
cd apps/api
bun add better-auth
```

### Configure

- [ ] `apps/api/src/lib/auth.ts`

  ```ts
  import { betterAuth } from 'better-auth'
  import { drizzleAdapter } from 'better-auth/adapters/drizzle'
  import { db } from '../db'

  export const auth = betterAuth({
    database: drizzleAdapter(db, { provider: 'pg' }),
    emailAndPassword: { enabled: true },
    trustedOrigins: [process.env.WEB_ORIGIN ?? 'http://localhost:5173'],
  })
  ```

### Generate Better Auth's tables

Better Auth owns its own tables (`user`, `session`, `account`, `verification`). Generate the Drizzle schema file, merge it, migrate.

```bash
cd apps/api
bunx @better-auth/cli generate
```

The CLI inspects your `auth.ts` and writes a Drizzle schema. Follow its prompts — typically it updates or creates a schema file alongside yours. If the CLI asks where to write: point it at `src/db/auth-schema.ts`, then re-export from `src/db/schema.ts`:

```ts
// apps/api/src/db/schema.ts (add at bottom)
export * from './auth-schema'
```

Then:

```bash
bun run db:generate
bun run db:migrate
```

> Gotcha: Better Auth's generated schema uses *singular* table names (`user`, `session`). Your domain schema used plural (`users`). That's fine — they don't conflict — but be consistent within each domain. Either rename Better Auth's tables via config, or keep the convention split (auth = singular, domain = plural). No strong preference; pick one and document it in `architecture.md`.

### Wire into Hono

- [ ] Update `apps/api/src/index.ts` to mount the handler and set up session context:

  ```ts
  import { Hono } from 'hono'
  import { logger } from 'hono/logger'
  import { cors } from 'hono/cors'
  import { auth } from './lib/auth'

  type Variables = {
    user: typeof auth.$Infer.Session.user | null
    session: typeof auth.$Infer.Session.session | null
  }

  const app = new Hono<{ Variables: Variables }>()
    .use('*', logger())
    .use(
      '/api/*',
      cors({
        origin: process.env.WEB_ORIGIN ?? 'http://localhost:5173',
        credentials: true,
      })
    )
    .use('*', async (c, next) => {
      const session = await auth.api.getSession({ headers: c.req.raw.headers })
      c.set('user', session?.user ?? null)
      c.set('session', session?.session ?? null)
      await next()
    })
    .on(['POST', 'GET'], '/api/auth/*', (c) => auth.handler(c.req.raw))
    .get('/health', (c) => c.json({ ok: true }))

  export type AppType = typeof app

  export default {
    port: Number(process.env.PORT) || 5000,
    fetch: app.fetch,
  }
  ```

### Verify

```bash
# Register a user
curl -i -X POST http://localhost:5000/api/auth/sign-up/email \
  -H "Content-Type: application/json" \
  -d '{"email":"rob@example.com","password":"hunter22hunter22","name":"Rob"}'
```

You should get a 200 and a `Set-Cookie` header with the session.

```bash
# Grab the cookie from the response and hit the session endpoint
curl -i http://localhost:5000/api/auth/get-session \
  -H "Cookie: <paste session cookie here>"
```

Returns the session + user JSON.

**Checkpoint:** sign-up works, session endpoint returns the user when given the cookie. Commit.

---

## Phase 4 — First protected route

Prove the auth middleware and chain work together by gating a real endpoint.

- [ ] `apps/api/src/middleware/require-auth.ts`

  ```ts
  import type { MiddlewareHandler } from 'hono'
  import type { auth } from '../lib/auth'

  type Variables = {
    user: typeof auth.$Infer.Session.user | null
    session: typeof auth.$Infer.Session.session | null
  }

  export const requireAuth: MiddlewareHandler<{ Variables: Variables }> = async (c, next) => {
    if (!c.var.user) return c.json({ code: 'UNAUTHORIZED', message: 'Login required' }, 401)
    await next()
  }
  ```

- [ ] `apps/api/src/routes/users.ts`

  ```ts
  import { Hono } from 'hono'
  import type { auth } from '../lib/auth'
  import { requireAuth } from '../middleware/require-auth'

  type Variables = {
    user: typeof auth.$Infer.Session.user | null
    session: typeof auth.$Infer.Session.session | null
  }

  export const users = new Hono<{ Variables: Variables }>()
    .use('*', requireAuth)
    .get('/me', (c) => c.json({ user: c.var.user }))
  ```

- [ ] Wire into `apps/api/src/index.ts`. Keep it in the *same chained expression* as the existing routes:

  ```ts
  import { users } from './routes/users'
  // ...
  const app = new Hono<{ Variables: Variables }>()
    // ...existing middleware...
    .on(['POST', 'GET'], '/api/auth/*', (c) => auth.handler(c.req.raw))
    .get('/health', (c) => c.json({ ok: true }))
    .route('/api/users', users)
  ```

### Verify

```bash
# Unauthenticated → 401
curl -i http://localhost:5000/api/users/me

# Authenticated → user JSON
curl -i http://localhost:5000/api/users/me \
  -H "Cookie: <session cookie>"
```

**Checkpoint:** protected route returns 401 without cookie, user object with it. Commit.

---

## Phase 5 — Switch to Zod OpenAPI

You've got working routes. Now give them self-describing specs. This is the substrate Scalar reads in the next phase. Doing it now (rather than later) avoids rewriting every route.

### Install

```bash
cd apps/api
bun add @hono/zod-openapi
```

### Pattern change

`Hono` becomes `OpenAPIHono`. Plain `.get(...)` becomes `.openapi(route, handler)` with a route definition built via `createRoute`. The `AppType` export still works — `hc<AppType>` stays typed.

### Convert the users route as the template

- [ ] Introduce the schema in `packages/shared/src/schemas/users.ts`:

  ```ts
  import { z } from '@hono/zod-openapi'

  export const userSchema = z
    .object({
      id: z.string().uuid().openapi({ example: '9f0e1b...' }),
      email: z.string().email(),
      name: z.string(),
    })
    .openapi('User')

  export const sessionUserResponse = z.object({ user: userSchema.nullable() }).openapi('MeResponse')
  ```

  Export from `packages/shared/src/index.ts`.

- [ ] Rewrite `apps/api/src/routes/users.ts`:

  ```ts
  import { OpenAPIHono, createRoute } from '@hono/zod-openapi'
  import { sessionUserResponse } from '@checkin/shared'
  import { requireAuth } from '../middleware/require-auth'
  import type { auth } from '../lib/auth'

  type Variables = {
    user: typeof auth.$Infer.Session.user | null
    session: typeof auth.$Infer.Session.session | null
  }

  const meRoute = createRoute({
    method: 'get',
    path: '/me',
    responses: {
      200: {
        content: { 'application/json': { schema: sessionUserResponse } },
        description: 'Current authenticated user',
      },
      401: { description: 'Not authenticated' },
    },
  })

  export const users = new OpenAPIHono<{ Variables: Variables }>()
    .use('*', requireAuth)
    .openapi(meRoute, (c) => c.json({ user: c.var.user }))
  ```

- [ ] In `apps/api/src/index.ts`, swap the root `Hono` for `OpenAPIHono` and mount the doc endpoint in the chain:

  ```ts
  import { OpenAPIHono } from '@hono/zod-openapi'
  // ...
  const app = new OpenAPIHono<{ Variables: Variables }>()
    // ...existing middleware...
    .route('/api/users', users)
    .doc('/doc', {
      openapi: '3.1.0',
      info: { version: '0.1.0', title: 'CheckIn API' },
    })

  export type AppType = typeof app
  ```

  Keep the chain intact. Don't assign to `app` between calls.

### Verify

```bash
curl http://localhost:5000/doc | jq '.paths'
```

You should see `/api/users/me` listed with its response schemas.

**Checkpoint:** `/doc` returns a valid OpenAPI document. `/api/users/me` still works. Commit.

---

## Phase 6 — Scalar API reference UI

```bash
cd apps/api
bun add @scalar/hono-api-reference
```

- [ ] Mount in `apps/api/src/index.ts` (same chain):

  ```ts
  import { Scalar } from '@scalar/hono-api-reference'
  // ...
  const app = new OpenAPIHono<{ Variables: Variables }>()
    // ...existing chain...
    .doc('/doc', { openapi: '3.1.0', info: { version: '0.1.0', title: 'CheckIn API' } })
    .get('/reference', Scalar({ url: '/doc' }))
  ```

**Checkpoint:** Open <http://localhost:5000/reference>. Scalar's UI loads, lists `/api/users/me`, lets you try it. Commit.

---

## Phase 7 — Wire SvelteKit to the typed API

Web's job: import `AppType`, get fully typed fetch calls, let cookies flow.

- [ ] `packages/api-client/src/index.ts`

  ```ts
  import { hc } from 'hono/client'
  import type { AppType } from '@checkin/api'

  export function createClient(baseUrl: string) {
    return hc<AppType>(baseUrl, {
      init: { credentials: 'include' },
    })
  }

  export type Client = ReturnType<typeof createClient>
  ```

- [ ] `apps/web/src/lib/api/client.ts`

  ```ts
  import { createClient } from '@checkin/api-client'
  import { env } from '$env/dynamic/public'

  export const api = createClient(env.PUBLIC_API_URL ?? 'http://localhost:5000')
  ```

- [ ] `apps/web/src/routes/+page.server.ts` — prove the chain works:

  ```ts
  import { api } from '$lib/api/client'

  export const load = async () => {
    const res = await api.health.$get()
    const data = await res.json()
    return { health: data }
  }
  ```

- [ ] `apps/web/src/routes/+page.svelte` — render it:

  ```svelte
  <script lang="ts">
    let { data } = $props()
  </script>

  <h1>CheckIn</h1>
  <p>API health: {JSON.stringify(data.health)}</p>
  ```

### Verify end-to-end

Two terminals:

```bash
# terminal 1 — API
just db-only
cd apps/api && bun run dev

# terminal 2 — web
cd apps/web && bun run dev
```

Open <http://localhost:5173>. Page shows `API health: {"ok":true}`.

**Kill the type chain test:** change `/health` in the API to return `c.json({ status: 'ok' })` (different shape). Run `bun run --filter @checkin/web check`. Svelte-check must fail until you update the load function. Revert after.

**Checkpoint:** web renders API data, breaking the API shape breaks the web typecheck. Commit.

---

## Phase 8 — Unblock CI

The CI workflow exists but has nothing real to run. Confirm each step passes locally before pushing.

```bash
bun install --frozen-lockfile
bun run format:check
bun run --filter @checkin/web check
bun run test
bun run build
```

All five must exit 0. If `bun run test` has no tests, Bun exits 0 with a warning — that's fine for now.

**Checkpoint:** push to a branch, CI goes green. Commit any CI tweaks needed.

---

## What comes next

You now have: DB, migrations, auth, one protected route, typed client, typed UI, generated API spec, interactive docs, green CI. The infrastructure is done. Every future commit is domain work.

Recommended order for domain (per [`data-model.md`](./data-model.md)):

1. **Shifts** — table, conflict-detection domain function, exclusion constraint in a hand-written migration, CRUD routes.
2. **PTO** — balances + requests. Simpler than shifts; good unit of work for practicing the three-layer pattern (route → service → domain).
3. **Trade offers — full shifts first.** Billboard + direct. No partials yet.
4. **Partial coverage.** Write the splitting algorithm in `src/domain/partial-coverage.ts` against [`data-model.md`](./data-model.md)'s spec. Unit tests first, table-driven. Then wire it into the acceptance service in a transaction.
5. **Notifications** — cheap, side-effect only, do last.

Resist the urge to build feature UIs until the API for that feature has tests. The portfolio signal is "disciplined full-stack dev," not "lots of features."

---

## Troubleshooting

- **`Cannot find module '@checkin/shared'` after adding a workspace dep** → run `bun install` at the repo root. Workspace symlinks don't refresh automatically.
- **API binds port 3000 not 5000** → your `export default` is missing `port`. Should be `{ port: 5000, fetch: app.fetch }`, not bare `app`.
- **Stale browser at `localhost:3000`** → service worker from a previous project. DevTools → Application → Service Workers → Unregister. Clear site data.
- **`AppType` fields show as `any` on the web side** → something in the API's route chain got split or reassigned. Find the `const app = ...` expression and make sure it's one unbroken chain.
- **Drizzle migration fails on constraints** → you probably edited an *applied* migration. Don't — generate a new one. Old migrations are history.
- **Better Auth CLI can't find your config** → run it from the `apps/api/` directory where `auth.ts` lives. It walks up looking for the instance.

---

## Reference links

- Better Auth + Hono: <https://www.better-auth.com/docs/integrations/hono>
- Better Auth + Drizzle: <https://www.better-auth.com/docs/adapters/drizzle>
- Hono Zod OpenAPI: <https://hono.dev/examples/zod-openapi>
- Scalar + Hono: <https://github.com/scalar/scalar/blob/main/documentation/integrations/hono.md>
- Drizzle Kit: <https://orm.drizzle.team/docs/kit-overview>
