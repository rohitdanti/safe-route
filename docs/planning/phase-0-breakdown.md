# Phase 0 - SCAFFOLDING 
# Breakdown

This document breaks down Phase 0 into small, sequential steps with detailed instructions for what to do, why it matters, and how to verify each part before moving forward.

Phase 0 is the repo-and-infrastructure bootstrap phase. The goal is not to build product behavior yet. The goal is to leave the project in a state where every later phase has a consistent place to live, a standard way to start locally, and a reliable baseline for health checks, CI, and shared tooling.

Treat Phase 0 as a sequence of small, verifiable setup tasks. Do them in order. Do not skip ahead to auth, parking, or route logic.

## Goal

By the end of Phase 0, you should have:

1. a monorepo with the full folder structure
2. shared workspace tooling for JS/TS packages
3. skeleton services in Node, Java, Go, and Python
4. health endpoints on each service
5. Docker Compose running core infra locally
6. baseline Prometheus and Grafana config
7. a CI pipeline that passes on the empty foundation

## Step 1: Create the real repo layout

Your current workspace only has planning documents. Phase 0 starts by turning that into the actual project structure.

Create these top-level folders:

```text
apps/
services/
packages/
infra/
docs/
.github/
```

Inside them, create:

```text
apps/web/
apps/ios/

services/graphql-gateway/
services/auth-service/
services/parking-service/
services/reservation-service/
services/payment-service/
services/route-service/
services/notification-worker/
services/operator-service/

packages/shared-types/
packages/graphql-schema/
packages/ui/
packages/config/

infra/docker/
infra/kubernetes/
infra/terraform/
infra/grafana/
infra/prometheus/

docs/architecture/
docs/api/
docs/db/
docs/runbooks/
docs/adr/
```

What to do:

1. Create the folders exactly once.
2. Keep names consistent with the spec.
3. Do not add extra services yet.

What this solves:

- gives every phase a fixed place to live
- avoids later renames and import path churn

Success check:

- the repo tree matches the planned structure
- no feature files yet, only structure

## Step 2: Initialize the root workspace

Now create the root monorepo files.

Create:

- `package.json`
- `pnpm-workspace.yaml`
- `turbo.json`
- `.gitignore`
- `.editorconfig`
- `README.md`

What to put in `pnpm-workspace.yaml`:

```yaml
packages:
  - apps/*
  - services/*
  - packages/*
```

What the root `package.json` should contain:

1. repo name
2. `"private": true`
3. workspace scripts such as:
   - `build`
   - `lint`
   - `test`
   - `dev`
4. dev dependencies:
   - `turbo`
   - `typescript`
   - `eslint`
   - `prettier`

What `turbo.json` should define:

- `build`
- `lint`
- `test`

Keep it simple. Example shape:

- `build` depends on upstream `build`
- `lint` depends on upstream `lint`
- `test` depends on upstream `build`

What this solves:

- one command surface for the repo
- consistent workspace package discovery
- future CI support

Success check:

1. `pnpm install` works at the repo root
2. `pnpm turbo run build` does not fail because of malformed workspace config

## Step 3: Add shared config packages

Create the base package that all JS/TS packages will extend.

Inside `packages/config`, create:

- `package.json`
- `tsconfig.base.json`
- `eslint.base.js` or flat config if you prefer modern ESLint
- optional `prettier.config.js`

Your `tsconfig.base.json` should include:

1. `strict: true`
2. `moduleResolution` appropriate for NodeNext or Bundler depending on your stack
3. common path and target settings

Your ESLint config should include:

1. TypeScript parser support
2. basic recommended rules
3. no overly aggressive style rules yet

Also create placeholder packages:

- `packages/shared-types`
- `packages/graphql-schema`
- `packages/ui`

Each should have at least:

- `package.json`
- `src/` or an entry file like `index.ts`

What this solves:

- shared TS rules from day one
- no duplicated config across gateway, auth-service, and web app

Success check:

- these packages can be resolved as workspace packages
- root install still works cleanly

## Step 4: Scaffold the Node services

Start with the easiest services first:

- `services/graphql-gateway`
- `services/auth-service`

For each one, create:

- `package.json`
- `tsconfig.json`
- `src/server.ts`
- `src/app.ts`
- `src/routes/health.ts`

Use:

- Node.js
- TypeScript
- Express

Each service should expose:

- `GET /internal/health`
- `GET /internal/ready`

Response can be minimal:

```json
{ "status": "ok" }
```

Do not add business logic yet.

Recommended minimum dependencies:

- `express`
- `typescript`
- `tsx` or `ts-node-dev`
- type packages for Express and Node

Suggested scripts:

- `dev`
- `build`
- `start`
- `lint`

What this solves:

- proves the service runtime works
- gives future phases a stable entrypoint and route structure

Success check:

1. each Node service starts locally
2. `curl` to both health endpoints returns `200`

## Step 5: Scaffold the Java services

Now create:

- `services/parking-service`
- `services/reservation-service`
- `services/payment-service`
- `services/operator-service`

Use Spring Boot 3.x with Java 21.

For each service, create:

- `build.gradle` or `pom.xml`
- `src/main/java/.../Application.java`
- `src/main/java/.../HealthController.java`
- `src/main/resources/application.yml`

Dependencies:

- Spring Web
- actuator optional but recommended
- Flyway
- JPA optional in Phase 0, but acceptable to include now because these services will need it soon

For `payment-service`, also add the Stripe Java SDK dependency now, because the spec calls it out.

Each service must expose:

- `GET /internal/health`
- `GET /internal/ready`

Do not implement DB entities or feature endpoints yet.

What this solves:

- establishes the Java runtime and service conventions early
- prevents backend domain services from being invented differently later

Success check:

1. each Spring service builds
2. each one starts without needing real business configuration
3. health endpoints return `200`

## Step 6: Scaffold the Go route service

Inside `services/route-service`, create:

- `go.mod`
- `cmd/server/main.go` or a simple `main.go`
- router setup
- health handlers

Use:

- Go
- `chi` router

Implement:

- `GET /internal/health`
- `GET /internal/ready`

Keep the response simple.

What this solves:

- locks in the Go service boundary now instead of later
- proves cross-language service scaffolding is real

Success check:

1. `go mod tidy` succeeds
2. service runs
3. health endpoints return `200`

## Step 7: Scaffold the Python notification worker

Inside `services/notification-worker`, create:

- `pyproject.toml`
- `main.py`

Use Poetry and Python 3.12 if you want to stay aligned to the spec.

Install dependencies:

- `pika`
- `jinja2`

For Phase 0, the worker only needs to:

1. start
2. log something like `worker starting`
3. exit cleanly or stay idle if you prefer a loop placeholder

No queue logic yet.

What this solves:

- confirms the Python worker boundary exists
- avoids deferring cross-language environment problems until much later

Success check:

- the worker can start from a clean environment without import errors

## Step 8: Add root health strategy

Before infra, standardize how services report liveness.

For every service:

1. `health` means process is alive
2. `ready` means ready to accept requests

In Phase 0, both can return success even if dependencies are not wired yet. The important thing is consistency of route names and response shape.

Pick one JSON shape and reuse it everywhere. Example:

```json
{
  "status": "ok",
  "service": "auth-service"
}
```

What this solves:

- consistent readiness behavior for Docker, CI, and later orchestration
- easier Prometheus and uptime checks later

Success check:

- every service uses the same internal endpoint naming

## Step 9: Create Docker Compose for local infrastructure

Inside `infra/docker`, create `docker-compose.yml`.

Add these services:

1. `postgres`
2. `redis`
3. `rabbitmq`
4. `mailhog`
5. `prometheus`
6. `grafana`

Expected infra:

- PostgreSQL 16 with PostGIS available
- Redis 7
- RabbitMQ 3 with management plugin
- MailHog
- Prometheus
- Grafana

Suggested ports:

- Postgres: `5432`
- Redis: `6379`
- RabbitMQ: `5672`
- RabbitMQ management: `15672`
- MailHog SMTP: `1025`
- MailHog UI: `8025`
- Prometheus: `9090`
- Grafana: `3000`

Also create:

- `.env.shared`

Put shared values there:

- `POSTGRES_USER`
- `POSTGRES_PASSWORD`
- `POSTGRES_DB`
- `REDIS_URL`
- `RABBITMQ_URL`

Add `.env.local.override` to `.gitignore`.

Do not add app containers yet unless you want the extra work. The spec only requires infra dependencies in Compose for Phase 0.

What this solves:

- local dev dependencies start the same way for everyone
- later services have stable connection targets

Success check:

1. `docker compose up -d` works
2. each container comes up without crash loops
3. UIs are reachable in browser

## Step 10: Add Prometheus baseline

Inside `infra/prometheus`, create `prometheus.yml`.

Minimum config:

1. `global.scrape_interval: 15s`
2. placeholder scrape jobs for all services

Even if the services are not yet exposing metrics, still define the jobs now using placeholder targets. This is enough for Phase 0.

Example idea:

- one job for `graphql-gateway`
- one for `auth-service`
- one for each Java service
- one for `route-service`

What this solves:

- observability starts as part of the platform, not as an afterthought
- later phases can just attach metrics endpoints

Success check:

- Prometheus UI loads
- config is accepted on startup
- no YAML errors

## Step 11: Add Grafana provisioning

Inside `infra/grafana`, create provisioning folders such as:

```text
infra/grafana/provisioning/datasources/
infra/grafana/provisioning/dashboards/
```

Create datasource provisioning file for Prometheus so Grafana auto-connects on startup.

At minimum:

- one Prometheus datasource
- set it as default
- point it at the Compose hostname for Prometheus

You do not need real dashboards yet.

What this solves:

- makes observability usable immediately
- avoids manual Grafana setup every time the stack restarts

Success check:

1. Grafana opens
2. Prometheus is already configured as a datasource

## Step 12: Add baseline docs for local startup

At this point, create a basic root `README.md` with:

1. prerequisites
2. how to install dependencies
3. how to start infra
4. how to run each service
5. how to test health endpoints

Also add a short architecture note under `docs/architecture` describing:

- clients
- gateway
- services
- infra dependencies

What this solves:

- makes the repo usable by someone other than you
- reduces setup confusion before feature phases begin

Success check:

- a new developer could read the README and start the baseline

## Step 13: Add CI

Create `.github/workflows/ci.yml`.

Keep Phase 0 CI narrow. It should prove the skeleton is healthy, not do everything.

At minimum:

1. checkout
2. setup Node
3. install with `pnpm install --frozen-lockfile`
4. run workspace `lint`
5. run workspace `build`

If your Java, Go, and Python services are present but not yet integrated into one root build flow, that is acceptable for Phase 0. Just be explicit in the README about what CI currently covers.

What this solves:

- prevents the baseline from drifting or breaking silently
- gives you a green starting point before Phase 1

Success check:

- CI passes on the foundation branch with no feature code

## Step 14: Verify the full baseline

Once everything exists, run a final verification pass.

Infrastructure checks:

1. start Compose
2. open Prometheus
3. open Grafana
4. open RabbitMQ management
5. open MailHog UI

Service checks:

1. run each service manually
2. hit `/internal/health`
3. hit `/internal/ready`

Repo checks:

1. root install succeeds
2. root lint/build succeeds
3. CI workflow is valid

Only after this should you call Phase 0 complete.

## Recommended Working Order For You

If you want the least friction, do it in this exact sequence:

1. create folders
2. create root workspace files
3. create shared config package
4. scaffold Node services
5. scaffold Java services
6. scaffold Go service
7. scaffold Python worker
8. add Docker Compose
9. add Prometheus and Grafana provisioning
10. add README and docs
11. add CI
12. run full verification

## Mistakes To Avoid

These are the most likely Phase 0 traps:

1. adding business logic too early
2. skipping health endpoints on nonessential services
3. making each service use different port or startup conventions without documenting them
4. overcomplicating CI before the codebase exists
5. trying to containerize all app services in Phase 0
6. forgetting shared config, then duplicating TypeScript setup everywhere
7. postponing docs until later

## Definition Of Done

Phase 0 is done when:

1. the monorepo exists and installs cleanly
2. all planned service folders exist
3. every service has a runnable skeleton
4. every service exposes health endpoints
5. Compose starts local infra successfully
6. Prometheus and Grafana are reachable
7. CI is green on the skeleton
8. the repo has startup instructions