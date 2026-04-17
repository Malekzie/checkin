# CheckIn

A shift management platform for shift-based workforces. TypeScript monorepo built as a portfolio project.

Shift-based workplaces — airlines, hospitals, manufacturing, hospitality — need tools for trading shifts, posting coverage requests, and handling partial coverage. Most existing tools are slow and rigid. CheckIn is a cleaner take on the problem.

## Stack

- **Frontend:** SvelteKit 2 + Svelte 5 + TypeScript
- **Backend:** Hono on Bun
- **Database:** PostgreSQL 16 via Drizzle ORM
- **Validation:** Zod (shared between client and server)
- **Auth:** Better Auth (planned)
- **Local dev:** Docker Compose + `just`
- **CI:** GitHub Actions

End-to-end type safety via Hono's RPC mode — no OpenAPI generation, no codegen. The Drizzle schema defines the database *and* the TypeScript types. Zod schemas in `@checkin/shared` validate requests on the server and forms on the client from a single source.

## Quick start

Requirements:

- [Bun](https://bun.sh/) 1.3+
- [Docker](https://www.docker.com/) with Compose
- [just](https://github.com/casey/just) (optional — makes common tasks shorter)

```bash
git clone https://github.com/you/checkin.git
cd checkin
cp .env.example .env
bun install
just db-only             # start Postgres
cd apps/api
bun run db:migrate       # apply migrations
bun run dev              # API on http://localhost:5000

# In another terminal:
cd apps/web
bun run dev              # web on http://localhost:5173
```

Without `just`, replace `just db-only` with:

```bash
docker compose -f infra/docker-compose.yml up postgres -d
```

## Layout

```
checkin/
├── apps/
│   ├── api/          Hono + Drizzle API
│   └── web/          SvelteKit frontend
├── packages/
│   ├── shared/       Zod schemas (used by both sides)
│   └── api-client/   Hono RPC client
├── infra/            Docker Compose, scripts
└── docs/             Architecture, data model, build guide
```

## Status

Under active development. Currently scaffolding the API layer — see `docs/build-guide.md` for the phase-by-phase plan.

## Docs

- [docs/build-guide.md](docs/build-guide.md) — phase-by-phase guide to building the project
- [docs/architecture.md](docs/architecture.md) — system design and decisions
- [docs/data-model.md](docs/data-model.md) — entities, conflict detection, partial coverage algorithm

## License

MIT — see [LICENSE](LICENSE).