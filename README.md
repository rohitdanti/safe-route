# SafeRoute

SafeRoute is a commuter-focused platform for comparing safer routes, finding nearby parking, reserving parking, paying for reservations, and receiving live updates.

This repository is being built in phases. The current focus is Phase 0: foundation.

## Current Status

- Step 1 complete: base folder structure created
- Step 2 complete: root workspace initialization
- Step 3 complete: shared JS/TS config packages created
- Step 4 complete: Node service scaffolds created
- Step 5 complete: Java service scaffolds created
- Step 6 complete: Go route-service scaffold created
- Step 7 complete: Python notification worker scaffold created
- Step 8 complete: health endpoint contract standardized
- Steps 9–11 complete: Docker Compose, Prometheus, and Grafana configs created and runtime-verified
- Step 12 complete: README and architecture docs
- Step 13 complete: CI pipeline added
- Step 14 complete: full baseline verification passed — all services healthy, all infra containers running

## Repository Layout

```text
apps/
services/
packages/
infra/
docs/
```

## Planned Root Tooling

- pnpm workspaces for JavaScript and TypeScript packages
- Turborepo for build orchestration
- Shared TypeScript and lint configuration under `packages/config`

## Prerequisites

- Node.js 22.22.2
- pnpm 10.8.0
- Java 21
- Gradle 9+
- Go 1.26+
- Python 3.13 with the project `.venv`
- Docker Desktop or a compatible Docker Engine installation

Node is pinned in `.nvmrc`. In a new shell, run:

```bash
nvm use
```

## Local Development

Install JavaScript workspace dependencies from the repo root:

```bash
pnpm install
```

Shared workspace commands:

```bash
pnpm build
pnpm lint
pnpm test
```

## Start Local Services

Node services:

```bash
cd services/graphql-gateway
pnpm dev

cd services/auth-service
pnpm dev
```

Java services:

```bash
cd services/parking-service
gradle bootRun

cd services/reservation-service
gradle bootRun

cd services/payment-service
gradle bootRun

cd services/operator-service
gradle bootRun
```

Go service:

```bash
cd services/route-service
go run ./cmd/server
```

Python worker:

```bash
cd services/notification-worker
"/Users/rohith/Local Files/Projects/Safe Route/.venv/bin/python" main.py
```

## Start Local Infrastructure

The local infrastructure stack is defined in `infra/docker/docker-compose.yml` and uses values from `.env.shared`.

Start it from the repo root with:

```bash
docker compose --env-file .env.shared -f infra/docker/docker-compose.yml up -d
```

Or use the convenience script from the repo root, which starts infra and all services in one command:

```bash
./run-phase0.sh
```

To stop everything:

```bash
./stop-phase0.sh
```

## Health Checks

All HTTP services use the same Phase 0 health contract:

- `GET /internal/health`
- `GET /internal/ready`

Example checks:

```bash
curl http://localhost:4000/internal/health
curl http://localhost:4001/internal/health
curl http://localhost:8081/internal/health
curl http://localhost:8085/internal/health
```

Expected response shape:

```json
{
	"status": "ok",
	"service": "service-name"
}
```

## CI

The CI pipeline (`.github/workflows/ci.yml`) currently covers:

- `pnpm install --frozen-lockfile`
- `turbo run lint` — ESLint across all JS/TS packages
- `turbo run build` — TypeScript compilation for all JS/TS packages

**Not yet covered by CI in Phase 0:**

- Java services (`parking-service`, `reservation-service`, `payment-service`, `operator-service`) — must be built individually with `gradle build`
- Go service (`route-service`) — must be built individually with `go build ./...`
- Python worker (`notification-worker`) — must be started individually with `python main.py`

These will be integrated into CI in a later phase once each service has stable build tooling and test coverage.

## Documentation

- High-level roadmap: `docs/planning/plan.md`
- Detailed system specification: `docs/planning/safe_route_detailed_build_specification.md`
- Product summary: `docs/planning/summary.md`
- Phase 0 execution guide: `docs/planning/phase-0-breakdown.md`
- System overview: `docs/architecture/system-overview.md`
- Health check contract: `docs/architecture/health-checks.md`