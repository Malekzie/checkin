# ShiftShare — top-level task runner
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
# Code generation
# ========================

# Regenerate TypeScript types from the live API's OpenAPI spec
gen-types:
    bun run gen:types

# Seed the database with sample data
seed:
    bun run seed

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
    cd apps/api && dotnet test

# ========================
# Build
# ========================

# Build all apps for production
build:
    bun run build
    cd apps/api && dotnet publish -c Release

# ========================
# Utility
# ========================

# Show project structure (requires `tree`)
tree:
    tree -I 'node_modules|bin|obj|.svelte-kit|build|dist' -L 3
