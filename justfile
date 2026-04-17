# CheckIn — top-level task runner
# Install just: https://github.com/casey/just
# Run `just` to list all recipes.

set dotenv-load := true

# Default: show available recipes
default:
    @just --list

# ========================
# Setup
# ========================

# First-time setup: copy .env, install deps, build images
setup:
    @echo "→ Copying .env.example to .env (if not present)"
    @test -f .env || cp .env.example .env
    @echo "→ Installing JS dependencies with Bun"
    bun install
    @echo "→ Building Docker images"
    docker compose -f infra/docker-compose.yml build
    @echo ""
    @echo "✓ Setup complete. Run 'just dev' to start the stack."

# ========================
# Development
# ========================

# Start the full stack (postgres + api + web) with hot reload
dev:
    docker compose -f infra/docker-compose.yml up

# Start the stack in the background
dev-detached:
    docker compose -f infra/docker-compose.yml up -d

# Start only Postgres (use when running api/web directly on the host with `bun run dev`)
db-only:
    docker compose -f infra/docker-compose.yml up postgres -d

# Stop the stack
down:
    docker compose -f infra/docker-compose.yml down

# Stop the stack and remove volumes (fresh DB next time)
reset:
    docker compose -f infra/docker-compose.yml down -v

# Tail logs from all services (or one: `just logs api`)
logs service="":
    docker compose -f infra/docker-compose.yml logs -f {{service}}

# Open a psql shell against the dev database
psql:
    docker compose -f infra/docker-compose.yml exec postgres \
        psql -U $POSTGRES_USER -d $POSTGRES_DB

# ========================
# Database
# ========================

# Generate Drizzle migration SQL from schema changes
db-generate:
    bun run db:generate

# Apply pending migrations
db-migrate:
    bun run db:migrate

# Open Drizzle Studio
db-studio:
    bun run db:studio

# ========================
# Quality
# ========================

# Run all linters
lint:
    bun run lint

# Format the JS/TS/Svelte side of the repo
format:
    bun run format

# Check formatting without writing changes (CI-friendly)
format-check:
    bun run format:check

# Run all tests across the repo
test:
    bun run test

# ========================
# Build
# ========================

# Build all apps for production
build:
    bun run build

# ========================
# Utility
# ========================

# Show project structure (requires `tree`)
tree:
    tree -I 'node_modules|.svelte-kit|build|dist|.gitnexus' -L 3
