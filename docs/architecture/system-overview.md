# System Overview

This document captures the current SafeRoute architecture at the end of the implemented Phase 0 scaffolding work.

## Clients

- `apps/web` will hold the React web client.
- `apps/ios` will hold the iOS client.

Both clients are intended to communicate only with the GraphQL gateway in V1.

## Service Layout

The backend is organized into separate service boundaries from the start:

- `graphql-gateway`: Node.js and TypeScript
- `auth-service`: Node.js and TypeScript
- `parking-service`: Java and Spring Boot
- `reservation-service`: Java and Spring Boot
- `payment-service`: Java and Spring Boot
- `operator-service`: Java and Spring Boot
- `route-service`: Go
- `notification-worker`: Python

This is deliberate. Even in Phase 0, the goal is to preserve the final service boundaries so later phases add business behavior instead of reshaping the repo.

## Shared Packages

The shared package layer lives under `packages/`:

- `config`: base TypeScript, ESLint, and Prettier configuration
- `shared-types`: placeholder for cross-service TypeScript types
- `graphql-schema`: placeholder for GraphQL schema assets
- `ui`: placeholder for shared UI code

## Infrastructure Dependencies

The local infrastructure plan currently includes:

- PostgreSQL with PostGIS
- Redis
- RabbitMQ
- MailHog
- Prometheus
- Grafana

These are defined under `infra/` and wired for local Docker Compose startup.

## Health Strategy

Every HTTP service exposes:

- `GET /internal/health`
- `GET /internal/ready`

These endpoints currently return a shared response shape and serve as the baseline contract for local verification, container checks, and future orchestration.

## Current Phase 0 State

Implemented now:

- monorepo root tooling
- shared JS/TS config packages
- Node, Java, Go, and Python service scaffolds
- consistent HTTP health endpoints across runnable services
- Prometheus and Grafana provisioning files
- local Docker Compose definition for core infra

Not implemented yet:

- business logic
- databases and migrations for real application flows
- GraphQL schema and resolvers beyond placeholders
- production deployment manifests and cloud infrastructure