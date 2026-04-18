# CheckIn — Build Checklist

Track progress phase by phase. Each phase ends with a checkpoint — if it fails, don't move on. Commit at each checkpoint.

Architecture decisions → [`architecture.md`](./architecture.md)
Domain model → [`data-model.md`](./data-model.md)

---

## Phase 0 — Baseline

- [x] `bun install` runs cleanly from repo root
- [x] `.env` exists with correct values
- [x] `just db-only` starts Postgres on 5432
- [x] `just psql` connects to `checkin_dev`

**Checkpoint:** `just psql` → prompt reads `checkin_dev=#`

---

## Phase 1 — Drizzle + first migration

- [x] `drizzle.config.ts` exists in `apps/api/`
- [x] `apps/api/src/db/schema/` has at least a `users` table with `department` and `tier` enums
- [x] `apps/api/src/db/index.ts` exports `db` (Drizzle client)
- [x] `bun run db:generate` produces SQL in `src/db/migrations/`
- [x] `bun run db:migrate` applies it without error

**Checkpoint:** `bun run db:studio` → Drizzle Studio opens, `users` table visible. Commit schema + migration SQL.

---

## Phase 2 — Hono shell

- [x] `apps/api/src/index.ts` is a real Hono app (not the stub "Hello" response)
- [x] Logger and CORS middleware mounted
- [x] `/health` route returns `{ ok: true }`
- [x] `AppType` exported from `index.ts`
- [x] API starts on port 5000

**Checkpoint:** `curl http://localhost:5000/health` returns `{"ok":true}`

---

## Phase 3 — Better Auth

- [x] `better-auth` installed in `apps/api/`
- [x] `apps/api/src/lib/auth.ts` configures auth with Drizzle adapter + email/password
- [x] Better Auth tables generated and migrated (`user`, `session`, `account`, `verification`)
- [ ] Auth handler mounted at `/api/auth/*` in `index.ts`
- [ ] Session middleware sets `user` and `session` on Hono context

**Checkpoint:** `POST /api/auth/sign-up/email` returns 200 with a session cookie. `GET /api/auth/get-session` with that cookie returns the user.

---

## Phase 4 — First protected route

- [ ] `requireAuth` middleware in `apps/api/src/middleware/`
- [ ] `GET /api/users/me` route exists, guarded by `requireAuth`
- [ ] Route is wired into the chain in `index.ts`

**Checkpoint:** `/api/users/me` without cookie → 401. With cookie → user JSON.

---

## Phase 5 — Zod OpenAPI

- [ ] `@hono/zod-openapi` installed
- [ ] Root app uses `OpenAPIHono` instead of plain `Hono`
- [ ] Shared user schema in `packages/shared/src/schemas/`
- [ ] Users route uses `createRoute` + `.openapi()`
- [ ] `/doc` endpoint mounted and returns valid OpenAPI JSON

**Checkpoint:** `curl http://localhost:5000/doc | jq '.paths'` lists `/api/users/me` with response schema.

---

## Phase 6 — Scalar API UI

- [ ] `@scalar/hono-api-reference` installed
- [ ] `/reference` route mounted, pointing at `/doc`

**Checkpoint:** `http://localhost:5000/reference` loads Scalar UI and lists your routes.

---

## Phase 7 — SvelteKit wire-up

- [ ] `packages/api-client/src/index.ts` exports `createClient` using `hc<AppType>`
- [ ] `apps/web/src/lib/api/client.ts` creates the client using `PUBLIC_API_URL`
- [ ] A load function in web calls the API and renders real data
- [ ] Breaking the API response shape causes `svelte-check` to fail on the web side

**Checkpoint:** Web app renders live API data. Intentionally breaking the API shape breaks the web typecheck. Revert after confirming.

---

## Phase 8 — CI green

- [ ] `bun install --frozen-lockfile` passes
- [ ] `bun run format:check` passes
- [ ] `bun run --filter @checkin/web check` passes
- [ ] `bun run test` exits 0
- [ ] `bun run build` exits 0

**Checkpoint:** Push to a branch. CI goes green.

---

## What comes next

Infrastructure done. Everything from here is domain work.

1. **Shifts** — table, conflict detection, exclusion constraint, CRUD routes
2. **PTO** — balances and requests
3. **Trade offers** — full shifts first (billboard + direct), partials later
4. **Partial coverage** — splitting algorithm in `src/domain/`, unit tests first
5. **Notifications** — side-effect only, do last

Build API + tests for a feature before building its UI.

---

## Troubleshooting

- **`Cannot find module '@checkin/...'`** → run `bun install` at repo root
- **API on port 3000 not 5000** → `export default` is missing `port`
- **`AppType` fields are `any` on web side** → route chain in `index.ts` got split or reassigned; make it one unbroken expression
- **Drizzle migration fails on constraints** → don't edit applied migrations; generate a new one
- **Better Auth CLI can't find config** → run it from `apps/api/`
