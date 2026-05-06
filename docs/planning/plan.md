# SafeRoute — Phased Build Plan

This document is the canonical execution roadmap for building SafeRoute V1. It is organized into nine sequential phases. Each phase is self-contained, independently verifiable, and leaves the system in a working state before the next phase begins.

---

## How to read this document

Each phase section covers:
- **What it is** — the goal and scope of the phase
- **What it solves** — the capability gap it fills
- **Services and files involved** — the specific parts of the codebase touched
- **Step-by-step implementation** — ordered tasks within the phase
- **How to verify completion** — concrete checks before moving on

---

## Phase dependency map

```
Phase 0  (Foundation)
  └── Phase 1  (Auth)
        ├── Phase 2  (Route Search)       ← can run parallel with Phase 3
        ├── Phase 3  (Parking Search)     ← can run parallel with Phase 2
        │     └── Phase 4  (Reservations)
        │           └── Phase 5  (Payments)
        │                 └── Phase 6  (Notifications + Live Subscriptions)
        └── Phase 7  (Operator Portal)    ← can start after Phase 1
Phase 8  (Production Hardening)           ← depends on all phases
```

---

## Phase 0 — Foundation

### What it is
The project skeleton. No business logic. No features. Just the baseline infrastructure that every subsequent phase builds on top of.

### What it solves
Without this phase, nothing else can run. This phase answers: "Can the project be checked out, started locally, and confirmed alive?"

### Services and files involved
- Root monorepo config (`pnpm-workspace.yaml`, `turbo.json`, root `package.json`)
- `infra/docker/docker-compose.yml`
- `infra/prometheus/prometheus.yml`
- `infra/grafana/` provisioning config
- `.github/workflows/ci.yml`
- `packages/config/` shared TypeScript and ESLint base configs
- Skeleton health endpoints on every service

### Step-by-step implementation

**Step 1 — Initialize the monorepo**
- Create the root `saferoute/` directory.
- Initialize pnpm workspace with a `pnpm-workspace.yaml` that includes `apps/*`, `services/*`, and `packages/*`.
- Add root `package.json` with dev dependencies: `turbo`, `typescript`, `eslint`, `prettier`.
- Create `turbo.json` with pipeline tasks `build`, `test`, `lint` each with correct `dependsOn` and `outputs` fields.

**Step 2 — Create the full folder structure**
Create all directories from the spec at once:
```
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

**Step 3 — Scaffold each service with a health endpoint**
Every service must expose `GET /internal/health` and `GET /internal/ready` from day one.

- `graphql-gateway`: Initialize Node.js + TypeScript. Add Express. Expose health endpoints.
- `auth-service`: Same Node.js + TypeScript + Express stack with health endpoints.
- `parking-service`: Initialize Spring Boot 3.x with Java 21. Add `spring-boot-starter-web` and Flyway. Add `HealthController` returning 200. Add `application.yml` with datasource placeholder.
- `reservation-service`: Same Spring Boot setup as parking-service.
- `payment-service`: Same Spring Boot setup. Add Stripe Java SDK dependency.
- `operator-service`: Same Spring Boot setup.
- `route-service`: Initialize Go module (`go mod init`). Add `chi` router. Add health handler at `/internal/health`.
- `notification-worker`: Initialize Python 3.12 project with Poetry. Add `pika` and `jinja2` as dependencies. Write a `main.py` entry point that logs "worker starting" and exits cleanly.

**Step 4 — Docker Compose for infrastructure dependencies**
Write `infra/docker/docker-compose.yml` with these containers for local development:
- `postgres` — PostgreSQL 16 with PostGIS extension available, port 5432
- `redis` — Redis 7, port 6379
- `rabbitmq` — RabbitMQ 3 with management plugin, ports 5672 and 15672
- `mailhog` — local SMTP + web UI for email testing, ports 1025 and 8025
- `prometheus` — mounts `infra/prometheus/prometheus.yml`
- `grafana` — mounts `infra/grafana/provisioning/` folder

Create `.env.shared` with `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`, `REDIS_URL`, `RABBITMQ_URL`.
Add `.env.local.override` to `.gitignore`.

Application service containers will be added to Docker Compose in their respective phases.

**Step 5 — Prometheus and Grafana baseline**
Write `infra/prometheus/prometheus.yml` with:
- global scrape interval of 15 seconds
- placeholder scrape targets for each service (to be filled in later phases)

Write `infra/grafana/provisioning/datasources/prometheus.yml` to auto-provision Prometheus as the default datasource.

**Step 6 — Shared packages scaffold**
- `packages/config/` — base `tsconfig.base.json` with `strict: true`, base ESLint config that all JS/TS packages extend
- `packages/shared-types/` — empty TypeScript package with an `index.ts` placeholder
- `packages/graphql-schema/` — empty package; will hold `.graphql` schema files starting in Phase 1

**Step 7 — CI pipeline baseline**
Write `.github/workflows/ci.yml` with a pull request pipeline that:
- checks out the repo
- installs Node dependencies with `pnpm install --frozen-lockfile`
- runs `turbo lint` and `turbo build` across all JS/TS packages

This pipeline must be green on the empty baseline before Phase 1 begins.

### How to verify completion
- `docker compose up -d` starts postgres, redis, rabbitmq, mailhog, prometheus, and grafana with no errors
- `curl http://localhost:9090` returns the Prometheus UI
- `curl http://localhost:3000` returns the Grafana login screen
- `curl http://localhost:15672` returns the RabbitMQ management UI
- Each service health endpoint returns `200 OK` when started manually
- CI pipeline runs green on the main branch

---

## Phase 1 — Auth and App Shell

### What it is
Google OAuth login working end-to-end, SafeRoute JWTs issued and verified, the web app shell with protected and public routes, and the GraphQL gateway's base setup with a working `me` query.

### What it solves
Users cannot interact with anything without identity. This phase delivers the authentication foundation that every subsequent feature depends on.

### Services and files involved
- `services/auth-service/` — full OAuth and JWT implementation
- `services/graphql-gateway/` — Apollo Server setup, JWT middleware, `me` query
- `apps/web/` — React app scaffold, login page, protected route shell
- `packages/graphql-schema/schema.graphql` — initial schema with `User` type and `me` query
- Database migrations for `users`, `oauth_accounts`, `refresh_tokens` tables

### Step-by-step implementation

**Step 1 — Auth-service database migrations**
Auth-service uses `node-pg-migrate`. Create migrations in `services/auth-service/migrations/`:
- `001_create_users.sql` — id (UUID PK), email (unique), full_name, role, created_at, updated_at
- `002_create_oauth_accounts.sql` — id, user_id (FK), provider (always `google`), provider_user_id, created_at. Unique constraint on `(provider, provider_user_id)`.
- `003_create_refresh_tokens.sql` — id, user_id (FK), token_hash, expires_at, revoked_at (nullable), created_at.

**Step 2 — Implement auth-service**

`POST /v1/auth/google/callback`
- Accept `{ code, redirectUri }`.
- Validate `redirectUri` against an allowlist of allowed origins.
- Exchange `code` for Google tokens using Google's token endpoint.
- Fetch Google user profile (email, name, sub).
- Upsert into `users` — if email exists update `updated_at`, else insert.
- Upsert into `oauth_accounts` keyed on `(provider, provider_user_id)`.
- Issue SafeRoute access token (JWT, RS256, TTL 15 minutes) signed with an RS256 private key loaded from an environment variable, including claims: `sub` (user_id), `email`, `role`, `jti`.
- Issue refresh token: generate a cryptographically random opaque string, store its argon2 or bcrypt hash in `refresh_tokens` with `expires_at = NOW() + 30 days`.
- Return `{ accessToken, refreshToken, user: { id, email, fullName, role } }`.
- Never log raw refresh tokens.

`POST /v1/auth/refresh`
- Accept `{ refreshToken }`.
- Look up the stored hash, verify it is not expired or revoked.
- Issue a fresh access token. Optionally rotate the refresh token.

`GET /v1/auth/.well-known/jwks.json`
- Return the public key so other services can verify JWTs without calling auth-service at runtime.

**Step 3 — GraphQL gateway scaffold**
- Initialize Apollo Server 4 with Express in `services/graphql-gateway/src/server.ts`.
- Add JWT middleware: extract `Authorization: Bearer <token>`, verify against the auth-service JWKS endpoint or a locally cached public key, attach decoded user to Apollo context.
- Return a structured `UNAUTHENTICATED` GraphQL error for missing or invalid tokens.
- Add `packages/graphql-schema` as a workspace dependency.
- Write the initial schema in `packages/graphql-schema/schema.graphql`:
  ```graphql
  type User {
    id: ID!
    email: String!
    fullName: String!
    role: String!
  }
  type Query {
    me: User!
  }
  ```
- Implement `me` resolver: read `context.user` set by JWT middleware and return it.
- Add the gateway container to `docker-compose.yml`.

**Step 4 — React web app scaffold**
- Bootstrap with Vite + React 19 + TypeScript (`pnpm create vite`).
- Add Tailwind CSS.
- Add Apollo Client pointing to `http://localhost:4000/graphql`.
- Add React Router v7.
- Create the following route pages (empty placeholders with a page title are sufficient):
  - `/` — Landing page
  - `/login` — Login page with a "Sign in with Google" button
  - `/app` — Protected layout wrapper (redirects to `/login` if no access token in memory)
  - `/app/routes` — Route search page
  - `/app/parking` — Parking results page
  - `/app/checkout` — Checkout page
  - `/app/reservation` — Active reservation page
  - `/app/history` — Reservation history page
  - `/app/notifications` — Notifications page
  - `/app/profile` — Profile page
  - `/operator` — Operator layout wrapper
  - `/operator/lots` — Lot list page

- Implement the login flow:
  - "Sign in with Google" redirects to Google OAuth authorization URL.
  - After Google redirects back with `code`, send `code` to the gateway via a `loginWithGoogle` mutation.
  - Gateway forwards to auth-service `POST /v1/auth/google/callback`.
  - Store access token in memory only (React context or Zustand).
  - Refresh token goes into an HTTP-only cookie set by auth-service (browser cannot read it directly).
  - Redirect to `/app/routes` after successful login.

- Add an Apollo query for `me` in the protected layout. Display the user's name in the nav bar when authenticated.

**Step 5 — Add auth-service to Docker Compose**
Add `auth-service` container with environment variables: `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `JWT_PRIVATE_KEY`, `DATABASE_URL`, `ALLOWED_REDIRECT_URIS`.

### How to verify completion
- Clicking "Sign in with Google" and completing the OAuth flow redirects to `/app/routes` with the user's name in the nav bar
- `curl -H "Authorization: Bearer <token>" http://localhost:4000/graphql` with `{ me { id email } }` returns the signed-in user
- Accessing `/app` without a token in memory redirects to `/login`
- `POST /v1/auth/refresh` with a valid refresh token returns a new access token
- Sending an invalid JWT to the gateway returns a GraphQL `UNAUTHENTICATED` error

---

## Phase 2 — Route Search and Safety Scoring

### What it is
The route-service fetches route alternatives from Google Maps and applies a deterministic safety scoring formula. The web app renders ranked route cards with ETA, safety score, and a human-readable explanation.

### What it solves
The central value proposition of SafeRoute. This phase enables the core user journey: "Which route should I take?"

### Services and files involved
- `services/route-service/` — full Go implementation
- `services/graphql-gateway/` — `searchRoutes` query resolver
- `apps/web/` — route search page and route result cards
- `packages/graphql-schema/schema.graphql` — RouteSearchInput, RouteOption types
- Database migration — `incidents` table
- Seed data — 50 incident records in Phoenix/Tempe metro

### Step-by-step implementation

**Step 1 — Incidents table migration**
Create the `incidents` table migration (owned by a shared migration runner or the reservation-service schema):
- id (UUID PK), source, external_reference (nullable), latitude (numeric 9,6), longitude (numeric 9,6), severity (low/medium/high), category (collision/theft/roadwork/lighting), occurred_at (timestamptz), expires_at (timestamptz nullable), created_at (timestamptz)
- Index on `occurred_at`
- Index on `(latitude, longitude)`

**Step 2 — Seed incident data**
Write a seed SQL script that inserts 50 incident records in Tempe/Phoenix:
- Distribute incidents along at least two distinct route corridors (e.g., University Drive corridor and Rural Road corridor)
- Mix severities: roughly 25 low, 15 medium, 10 high
- Mix categories across all four types
- Set `occurred_at` to recent dates and `expires_at` to future dates so they are active during demo
- Ensure one corridor has noticeably more high-severity incidents so route scoring produces a clear difference

**Step 3 — Implement route-service in Go**

File structure:
```
services/route-service/
  main.go
  internal/
    handler/routes.go         — HTTP handler for POST /v1/routes/score
    scoring/scorer.go         — deterministic scoring formula
    scoring/incidents.go      — incident corridor query
    maps/client.go            — Google Maps Routes API HTTP client
    cache/redis.go            — Redis cache helper
  config/config.go
  go.mod
```

`POST /v1/routes/score` handler logic:
1. Parse `{ origin: {lat, lng}, destination: {lat, lng}, departureTime }`.
2. Build Redis cache key: `route:{originHash}:{destinationHash}:{departureBucket}` using 5-minute departure buckets.
3. Return cached JSON response if Redis key exists (TTL 300 seconds).
4. Call Google Maps Routes API requesting up to 3 route alternatives.
5. For each route, run the scoring pipeline (below).
6. Sort routes by `safetyScore` descending.
7. Serialize response, write to Redis, return.

**Scoring formula (exact from spec, must not deviate):**
```
base_score = 100
final_score = base_score - incident_penalty - time_of_day_penalty - destination_parking_penalty - traffic_stress_penalty
```

Incident penalty:
- Query Postgres `incidents` table for records whose `(latitude, longitude)` falls within a 100-meter corridor around the route polyline. Only include incidents where `expires_at IS NULL OR expires_at > NOW()`.
- low severity: -2 per incident
- medium severity: -5 per incident
- high severity: -10 per incident
- Cap total at -40

Time of day penalty (use destination's local timezone):
- 22:00 to 05:00 local time: -10
- 05:00 to 07:00 local time: -4
- All other times: 0

Destination parking penalty (query parking-service for nearest lot to destination, or use lowest risk lot):
- risk_tag `low`: 0
- risk_tag `medium`: -6
- risk_tag `high`: -12
- Additional: `-floor((100 - lighting_score) / 10)`, capped at -8

Traffic stress penalty:
- traffic delay > 15 minutes: -8
- traffic delay > 8 minutes: -4
- otherwise: 0

Explanation builder: produce 1–2 sentences from whichever penalties fired. Examples:
- "Fastest option, but carries moderate risk due to incident density near the destination."
- "Slightly longer route with lower incident exposure and better-lit nearby parking."

Return per spec section 8.5 including `routeId`, `etaMinutes`, `distanceMeters`, `safetyScore`, `trafficDelayMinutes`, `encodedPolyline`, `riskFlags`, `explanation`, `breakdown`.

**Step 4 — Wire route-service into the GraphQL gateway**
Add to `packages/graphql-schema/schema.graphql`:
```graphql
input RouteSearchInput {
  originLat: Float!
  originLng: Float!
  destinationLat: Float!
  destinationLng: Float!
  departureTime: String!
}
type ScoreBreakdown { incidentPenalty: Int! timeOfDayPenalty: Int! parkingRiskPenalty: Int! trafficStressPenalty: Int! }
type RouteOption {
  routeId: ID!
  etaMinutes: Int!
  distanceMeters: Int!
  safetyScore: Int!
  trafficDelayMinutes: Int!
  encodedPolyline: String!
  riskFlags: [String!]!
  explanation: String!
  breakdown: ScoreBreakdown!
}
extend type Query {
  searchRoutes(input: RouteSearchInput!): [RouteOption!]!
}
```
Implement the resolver: authenticate user from context, call `route-service POST /v1/routes/score`, map the response to GraphQL types.

**Step 5 — Route search and results UI**
In `apps/web/src/pages/routes/`:
- Origin and destination text inputs wired to Google Places Autocomplete (use `@react-google-maps/api` or the Places Autocomplete widget)
- Departure time picker (default to now)
- On submit, fire `searchRoutes` query with extracted lat/lng
- Render result cards for each route:
  - ETA badge, distance, safety score bar (color-coded: green ≥ 75, yellow 50–74, red < 50)
  - Risk flags as chips
  - Human-readable explanation text
  - Expandable score breakdown showing each penalty

**Step 6 — Add route-service to Docker Compose**
Add `route-service` container with: `GOOGLE_MAPS_API_KEY`, `POSTGRES_DSN`, `REDIS_URL`.

### How to verify completion
- Entering two Tempe/Phoenix addresses returns 2–3 route cards ordered by safety score
- Each card shows ETA, distance, safety score, explanation, and breakdown
- Route results are cached in Redis for 5 minutes (verify with `redis-cli get <key>`)
- Performing the same search twice does not trigger a second call to Google Maps API
- Changing departure time to midnight decreases safety score by 10 (time of day penalty)
- Route scoring unit tests in `internal/scoring/scorer_test.go` pass with 90%+ coverage

---

## Phase 3 — Parking Search

### What it is
PostGIS-powered nearby parking lot search, Redis-cached availability counts, and the lot detail view on the web app.

### What it solves
After picking a route, users need to find available parking near the destination. This phase delivers the parking discovery half of the core journey.

### Services and files involved
- `services/parking-service/` — full Java Spring Boot implementation
- `services/graphql-gateway/` — `nearbyParking` and `parkingLot` resolvers
- `apps/web/` — parking results page and lot detail drawer
- `packages/graphql-schema/schema.graphql` — NearbyParkingInput, ParkingLotSummary, ParkingLot, PricingRule types
- Database migrations for `parking_lots`, `parking_spots`, `pricing_rules`, `lot_images`
- Seed data for 2 operators, 8 lots, spots, and pricing rules

### Step-by-step implementation

**Step 1 — Enable PostGIS and create migrations**
In `services/parking-service/src/main/resources/db/migration/`:
- `V1__enable_postgis.sql` — `CREATE EXTENSION IF NOT EXISTS postgis;`
- `V2__create_parking_lots.sql` — all columns from spec. Add a `geom geography(POINT, 4326)` column in addition to `latitude`/`longitude`. Populate it with `ST_SetSRID(ST_MakePoint(longitude, latitude), 4326)` via a trigger or `GENERATED ALWAYS AS` expression.
- `V3__create_parking_spots.sql`
- `V4__create_pricing_rules.sql`
- `V5__create_lot_images.sql`
- `V6__indexes.sql` — `CREATE INDEX ... USING GIST (geom)` on `parking_lots`

**Step 2 — Seed parking lots and operators**
Write a `DataSeeder.java` Spring Boot `CommandLineRunner` that runs only if `parking_lots` is empty:
- Insert 2 operators
- Insert 8 parking lots in Tempe/Phoenix metro area near universities, downtown, and transit hubs. Each lot must have a distinct combination of `base_hourly_rate_cents`, `risk_tag`, `lighting_score`, and operating hours. Ensure at least one `risk_tag = high` and at least one `risk_tag = low` lot.
- Insert `active_spots` counts per lot (no individual spot rows required in V1 unless helpful for demo)
- Insert pricing rules: at least weekday and weekend rates for each lot

**Step 3 — Implement parking-service**

`GET /v1/lots/nearby?lat=&lng=&radiusMeters=&startTime=&endTime=`
- Use PostGIS: `ST_DWithin(geom, ST_SetSRID(ST_MakePoint(:lng, :lat), 4326)::geography, :radiusMeters)`
- For each lot, read `availableCount` from Redis key `lot:{lotId}:available_count`.
- If the Redis key is missing, compute available count from Postgres: `active_spots - COUNT(reservations WHERE status IN ('hold_created','payment_pending','confirmed','active') AND time window overlaps)`. Write result back to Redis.
- Return sorted by distance. Do not implement Haversine sorting in Java code.

`GET /v1/lots/{lotId}`
- Return full lot detail: all columns, pricing rules, image S3 keys, current available_count from Redis.

`POST /v1/lots/{lotId}/availability` — Operator-only. Stub with 403 until Phase 7.

Redis cache warming: on startup, compute and write `lot:{lotId}:available_count` and `lot:{lotId}:last_refreshed_at` for all active lots.

**Step 4 — Wire parking into the GraphQL gateway**
Add to schema:
```graphql
input NearbyParkingInput {
  lat: Float!
  lng: Float!
  radiusMeters: Int!
  startTime: String!
  endTime: String!
}
type ParkingLotSummary {
  id: ID!
  name: String!
  latitude: Float!
  longitude: Float!
  distanceMeters: Int!
  availableCount: Int!
  hourlyRateCents: Int!
  lightingScore: Int!
  riskTag: String!
  openTimeLocal: String!
  closeTimeLocal: String!
}
type PricingRule {
  id: ID!
  dayOfWeek: Int!
  startLocalTime: String!
  endLocalTime: String!
  multiplierBps: Int!
}
type ParkingLot {
  id: ID!
  name: String!
  address: String!
  latitude: Float!
  longitude: Float!
  totalSpots: Int!
  activeSpots: Int!
  availableCount: Int!
  hourlyRateCents: Int!
  lightingScore: Int!
  riskTag: String!
  openTimeLocal: String!
  closeTimeLocal: String!
  timezone: String!
  pricingRules: [PricingRule!]!
  imageKeys: [String!]!
}
extend type Query {
  nearbyParking(input: NearbyParkingInput!): [ParkingLotSummary!]!
  parkingLot(id: ID!): ParkingLot!
}
```
Implement resolvers calling parking-service.

**Step 5 — Parking search and lot detail UI**
In `apps/web/src/pages/parking/`:
- Auto-fire `nearbyParking` query using the destination coordinates from the selected route in Phase 2
- Render lot cards: name, distance, available spots badge, hourly rate, risk tag badge, lighting score
- Clicking a lot opens a side drawer showing: full lot details, operating hours, pricing rules breakdown, and a "Reserve Here" button that navigates to checkout

**Step 6 — Add parking-service to Docker Compose**
Add `parking-service` container with `SPRING_DATASOURCE_URL`, `REDIS_URL`.

### How to verify completion
- `GET /v1/lots/nearby?lat=33.4255&lng=-111.9400&radiusMeters=3000` returns at least 4 lots
- `availableCount` is read from Redis (confirm with `redis-cli get lot:{id}:available_count`)
- Killing Redis and restarting parking-service rebuilds the availability cache from Postgres
- `EXPLAIN ANALYZE` on the nearby query shows a GiST index scan, not a sequential scan
- No Haversine distance calculation exists in Java code
- Lot detail page renders lot info, hours, and pricing rules correctly

---

## Phase 4 — Reservations

### What it is
Reservation hold creation with Postgres row-level locking to prevent double booking, RabbitMQ-driven hold expiration, and the reservation history view.

### What it solves
The most important correctness problem in the system. This phase ensures that two users cannot book the same spot at the same time, and that unpaid holds are released automatically.

### Services and files involved
- `services/reservation-service/` — full Java implementation
- `services/graphql-gateway/` — reservation mutations and queries
- `apps/web/` — checkout step 1 (lot and time selection), reservation history page, active reservation stub
- `packages/graphql-schema/schema.graphql` — Reservation, ReservationHoldResult, CreateReservationHoldInput types
- Database migrations for `reservations`, `reservation_events`
- RabbitMQ — `reservation.events` exchange, `reservation-expiration-queue`

### Step-by-step implementation

**Step 1 — Database migrations in reservation-service**
In `services/reservation-service/src/main/resources/db/migration/`:
- `V1__create_reservations.sql` — all columns from spec including `status VARCHAR(32)`, `qr_code_token` (nullable), `hold_expires_at`, `confirmed_at`, `cancelled_at`, `completed_at`
- `V2__create_reservation_events.sql` — audit trail table
- `V3__indexes.sql`:
  - `(user_id, created_at DESC)`
  - `(lot_id, start_time, end_time)`
  - `(status, hold_expires_at)`

**Step 2 — Implement reservation hold with double-booking prevention**

`POST /v1/reservations/holds`
Accept `{ userId, lotId, startTime, endTime }`.

The entire logic runs inside a single Postgres `@Transactional` method:
1. `SELECT * FROM parking_lots WHERE id = :lotId FOR UPDATE` — acquires a row-level lock.
2. Count conflicting overlapping reservations:
   ```sql
   SELECT COUNT(*) FROM reservations
   WHERE lot_id = :lotId
   AND status IN ('hold_created', 'payment_pending', 'confirmed', 'active')
   AND start_time < :endTime
   AND end_time > :startTime
   ```
3. If `count >= active_spots`: throw `409 CONFLICT` with message "No availability for the requested time window."
4. Calculate `amount_cents`:
   - Find applicable pricing_rules for `day_of_week` and time range
   - Apply `multiplier_bps / 10000.0 * base_hourly_rate_cents * duration_hours`
5. Insert reservation: status = `hold_created`, `hold_expires_at = NOW() + 10 minutes`
6. Insert reservation_event: `from_status = null`, `to_status = 'hold_created'`, `actor_type = 'user'`
7. Transaction commits.
8. After commit: publish `reservation.created` to RabbitMQ `reservation.events` exchange.
9. Publish a delayed expiration message to `reservation-expiration-queue` with `{ reservationId, holdExpiresAt }`.
10. Return `{ reservationId, status, amountCents, currency, holdExpiresAt }`.

**Step 3 — Hold expiration**
For local development (no RabbitMQ delayed plugin): add a `@Scheduled(fixedDelay = 60_000)` method in `ExpirationScheduler.java`:
- Query: `SELECT * FROM reservations WHERE status IN ('hold_created', 'payment_pending') AND hold_expires_at < NOW()`
- For each: update status to `expired`, insert reservation_event, publish `reservation.expired` to RabbitMQ.

In production the path is RabbitMQ delayed message plugin. Keep expiration logic centralized in reservation-service, not in the worker.

**Step 4 — Additional reservation endpoints**
- `GET /v1/reservations/{reservationId}` — return full reservation detail
- `GET /v1/users/{userId}/reservations?limit=&cursor=` — paginated list ordered by `created_at DESC`
- `POST /v1/reservations/{reservationId}/cancel` — set status `cancelled`, insert event, publish `reservation.cancelled`. Only allow cancellation if status is in `hold_created`, `payment_pending`, or `confirmed`.
- `POST /v1/reservations/{reservationId}/confirm` — internal only, called by payment-service in Phase 5. Stub with 501 Not Implemented for now.

**Step 5 — Wire reservations into the GraphQL gateway**
Add to schema:
```graphql
input CreateReservationHoldInput {
  lotId: ID!
  startTime: String!
  endTime: String!
}
type ReservationHoldResult {
  reservationId: ID!
  status: String!
  amountCents: Int!
  currency: String!
  holdExpiresAt: String!
}
type Reservation {
  id: ID!
  lotId: ID!
  startTime: String!
  endTime: String!
  status: String!
  amountCents: Int!
  currency: String!
  qrCodeToken: String
  holdExpiresAt: String
  confirmedAt: String
  cancelledAt: String
  createdAt: String!
}
type ReservationEdge { cursor: String! node: Reservation! }
type ReservationConnection { edges: [ReservationEdge!]! hasNextPage: Boolean! }
extend type Mutation {
  createReservationHold(input: CreateReservationHoldInput!): ReservationHoldResult!
  cancelReservation(reservationId: ID!): Reservation!
}
extend type Query {
  activeReservation: Reservation
  myReservations(limit: Int, cursor: String): ReservationConnection!
}
```
Resolvers extract `userId` from JWT context and pass it to service calls.

**Step 6 — Checkout step 1 UI**
In `apps/web/src/pages/checkout/`:
- Show lot name, selected time window, calculated price from `ReservationHoldResult`
- "Confirm Hold" button calls `createReservationHold` mutation
- On success, navigate to `/app/checkout/payment` (payment UI added in Phase 5), passing `reservationId` and `holdExpiresAt`
- Show a countdown timer counting down to `holdExpiresAt`

**Step 7 — Reservation history page**
In `apps/web/src/pages/history/`:
- Fire `myReservations` query on load with pagination
- Render a list of reservation cards: lot name, dates, status badge, amount
- "Load more" pagination

**Step 8 — Add reservation-service to Docker Compose**
Add `reservation-service` container with `SPRING_DATASOURCE_URL`, `RABBITMQ_URL`.

### How to verify completion
- `POST /v1/reservations/holds` returns `hold_created` status and a 10-minute expiry timestamp
- Two concurrent requests attempting to hold the same lot/time window: exactly one returns 201 and the other returns 409 (test with a k6 or concurrent curl)
- A hold with `hold_expires_at` in the past transitions to `expired` within the next scheduler cycle (≤ 60 seconds)
- `myReservations` query returns the user's history with correct pagination
- Cancelling a reservation returns `cancelled` status and creates a reservation_event row

---

## Phase 5 — Payments

### What it is
Stripe payment intent creation, webhook signature verification, idempotent reservation confirmation, QR code generation, and the active reservation page.

### What it solves
Money flows in. A confirmed reservation with a QR code is the end state of the entire commuter booking funnel.

### Services and files involved
- `services/payment-service/` — full Java implementation
- `services/reservation-service/` — `confirm` endpoint (implement the stub from Phase 4)
- `services/graphql-gateway/` — `createPaymentIntent` mutation
- `apps/web/` — checkout payment step with Stripe Elements, active reservation page with QR code
- `packages/graphql-schema/schema.graphql` — PaymentIntentResult type
- Database migration for `payments` table

### Step-by-step implementation

**Step 1 — Database migration in payment-service**
`services/payment-service/src/main/resources/db/migration/V1__create_payments.sql`:
- All columns from spec
- `UNIQUE` constraint on `provider_payment_intent_id`
- `UNIQUE` constraint on `idempotency_key`
- Index on `provider_payment_intent_id`

**Step 2 — Implement payment-service**

`POST /v1/payments/intents`
Accept `{ reservationId, amountCents, currency, idempotencyKey }`.
1. Call `reservation-service GET /v1/reservations/{reservationId}` — verify it is in `hold_created` or `payment_pending` state.
2. Create a Stripe `PaymentIntent` using the Stripe Java SDK with the `idempotencyKey` as the Stripe idempotency key header.
3. Persist to `payments` table with `status = 'requires_payment_method'`.
4. Call `reservation-service PATCH /v1/reservations/{reservationId}/status` to set status to `payment_pending`.
5. Return `{ paymentId, providerPaymentIntentId, clientSecret, status }`.

`POST /v1/payments/webhooks/stripe`
Security: call `Stripe.Webhook.constructEvent(payload, sigHeader, webhookSecret)`. Reject with 400 if signature invalid.

For `payment_intent.succeeded`:
1. Look up payment record by `provider_payment_intent_id`. If not found return 200 (unknown payment, ignore safely).
2. Check `last_webhook_event_id` — if this Stripe event ID was already processed, return 200 immediately (idempotency).
3. Update `payments.status = 'succeeded'`, set `last_webhook_event_id`.
4. Call `POST /v1/reservations/{reservationId}/confirm` on reservation-service exactly once.
5. Reservation-service: sets status to `confirmed`, generates `qr_code_token` (UUID v4), sets `confirmed_at`, inserts reservation_event, decrements `lot:{lotId}:available_count` in Redis by 1, publishes `reservation.confirmed` to RabbitMQ.

For `payment_intent.payment_failed`: update `payments.status = 'failed'`. Publish `reservation.payment_failed`.

**Step 3 — Complete the reservation confirm endpoint**
Implement the Phase 4 stub in reservation-service `POST /v1/reservations/{reservationId}/confirm`:
- Accept only from internal services (verify a shared secret header or rely on private cluster network)
- Set status `confirmed`, generate `qr_code_token`, set `confirmed_at`
- Insert reservation_event
- Decrement Redis `lot:{lotId}:available_count`
- Publish `reservation.confirmed`

**Step 4 — Wire payment mutation into the GraphQL gateway**
Add to schema:
```graphql
type PaymentIntentResult {
  paymentId: ID!
  providerPaymentIntentId: String!
  clientSecret: String!
  status: String!
}
extend type Mutation {
  createPaymentIntent(reservationId: ID!): PaymentIntentResult!
}
```
Resolver calls payment-service and returns `clientSecret` to the client.

**Step 5 — Checkout step 2 — payment UI**
In `apps/web/src/pages/checkout/payment/`:
- On mount, call `createPaymentIntent` mutation to get `clientSecret`.
- Render Stripe Elements card input (`@stripe/stripe-js`, `@stripe/react-stripe-js`).
- On submit, call `stripe.confirmCardPayment(clientSecret)`.
- Show loading state during processing.
- On success (`paymentIntent.status === 'succeeded'`), redirect to `/app/reservation`.
- On error, display Stripe error message inline.

**Step 6 — Active reservation page**
In `apps/web/src/pages/reservation/`:
- Query `activeReservation` on load.
- Show: lot name, start time, end time, status badge.
- Render QR code image from `qrCodeToken` using the `qrcode.react` package.
- Show a live countdown timer to `endTime` (client-side setInterval).
- Show "Cancel Reservation" button (calls `cancelReservation` mutation).

**Step 7 — Add payment-service to Docker Compose and configure Stripe CLI**
- Add `payment-service` container with `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`, `SPRING_DATASOURCE_URL`, `RESERVATION_SERVICE_URL`.
- Add a note in the README that developers must run `stripe listen --forward-to http://localhost:<payment-service-port>/v1/payments/webhooks/stripe` to receive webhook events locally.

### How to verify completion
- Completing checkout creates a Stripe PaymentIntent visible in the Stripe test dashboard
- Running `stripe trigger payment_intent.succeeded` via Stripe CLI confirms the reservation exactly once (status = `confirmed`)
- Running the trigger a second time does not produce a duplicate confirmation (verify `last_webhook_event_id` check in logs)
- Active reservation page shows status `confirmed`, a rendered QR code, and a working countdown
- `payments` table has exactly one row per reservation with the correct `provider_payment_intent_id`

---

## Phase 6 — Notifications and Live Subscriptions

### What it is
RabbitMQ topology fully configured, the Python notification worker consuming events and sending emails and in-app notifications, and GraphQL WebSocket subscriptions delivering live updates to the web client.

### What it solves
The real-time layer. Without this phase, users have to refresh pages to see status changes. Operators and users stay in sync with the system automatically.

### Services and files involved
- `services/notification-worker/` — full Python implementation
- `services/reservation-service/` — in-app notification write and read endpoints
- `services/graphql-gateway/` — WebSocket subscription server setup
- `apps/web/` — notifications page, subscription hooks on active reservation and parking pages
- `packages/graphql-schema/schema.graphql` — Subscription types, NotificationConnection
- Database migration for `in_app_notifications`
- RabbitMQ — all exchanges, routing keys, and queues from spec section 13

### Step-by-step implementation

**Step 1 — RabbitMQ topology initialization**
Write a topology setup script that declares (using either a Python boot step or a Spring `@Configuration`):
- Exchange `reservation.events` — type: topic, durable
- Exchange `notification.jobs` — type: direct, durable
- Exchange `operator.events` — type: topic, durable
- Queues (all quorum queues, durable):
  - `reservation-expiration-queue`
  - `email-notification-queue`
  - `inapp-notification-queue`
  - `operator-metrics-refresh-queue`
  - `dead-letter-queue`

Bindings:
- `email-notification-queue` bound to `reservation.events` with routing keys `reservation.confirmed`, `reservation.expired`, `reservation.cancelled`
- `inapp-notification-queue` bound to same exchange with same keys
- `operator-metrics-refresh-queue` bound to `operator.events` with key `lot.#`

**Step 2 — in_app_notifications migration**
Add `V3__create_in_app_notifications.sql` to reservation-service migrations:
- All columns from spec: id, user_id (FK), category, title, body, is_read (default false), metadata_json (jsonb), created_at
- Index on `(user_id, created_at DESC)`

**Step 3 — Notification endpoints on reservation-service**
- `POST /v1/notifications` (internal) — insert into `in_app_notifications`
- `GET /v1/users/{userId}/notifications?limit=&cursor=` — paginated read
- `PATCH /v1/notifications/{notificationId}/read` — set `is_read = true`

**Step 4 — Implement notification-worker**

Directory structure:
```
services/notification-worker/
  notification_worker/
    main.py                       — start all consumers
    consumers/
      reservation_consumer.py    — consume reservation.* events
      lot_consumer.py            — consume lot.* events
    templates/
      reservation_confirmed.html (Jinja2)
      reservation_expired.html
      reservation_cancelled.html
    email/
      sender.py                  — send via SMTP (Mailhog locally)
    inapp/
      writer.py                  — POST to reservation-service /v1/notifications
    dedupe.py                    — Redis dedupe check
  pyproject.toml
  poetry.lock
```

For each consumed event:
1. Check `notification_dedupe:{eventId}` in Redis — if key exists, ack message and skip.
2. Write dedupe key with TTL 24 hours.
3. Render the appropriate Jinja2 template using event data.
4. Send email via SMTP to user's email address (fetched from event metadata or a user lookup).
5. POST to reservation-service to write in-app notification record.
6. On transient failure: `basic_nack(requeue=True)`. After max 3 retries, route to dead-letter-queue via dead-letter exchange binding.

**Step 5 — GraphQL subscriptions setup**
In graphql-gateway:
- Replace the plain HTTP server with a combined HTTP + WebSocket server using `graphql-ws`.
- Implement `reservationUpdated(reservationId: ID!): Reservation!`:
  - When reservation-service publishes state change, it also writes to Redis key `reservation_update:{reservationId}`.
  - Gateway uses a Redis pub/sub channel or a polling approach (poll every 2 seconds) to push changes to active subscriptions.
- Implement `lotAvailabilityChanged(lotId: ID!): ParkingLotSummary!`:
  - When parking-service or operator-service updates `lot:{lotId}:available_count`, they also publish a Redis message.
  - Gateway pushes updated lot summary to subscribed clients.

Add to schema:
```graphql
type Subscription {
  reservationUpdated(reservationId: ID!): Reservation!
  lotAvailabilityChanged(lotId: ID!): ParkingLotSummary!
}
```

**Step 6 — Notifications UI and subscription wiring**
In `apps/web/`:

Notifications page (`/app/notifications`):
- Query `myNotifications(limit: 20)` using new GraphQL query
- Render notification list with category, title, body, timestamp, unread dot
- Call `markNotificationRead` mutation on click

Schema additions needed:
```graphql
type AppNotification {
  id: ID!
  category: String!
  title: String!
  body: String!
  isRead: Boolean!
  createdAt: String!
}
type NotificationEdge { cursor: String! node: AppNotification! }
type NotificationConnection { edges: [NotificationEdge!]! hasNextPage: Boolean! }
extend type Query {
  myNotifications(limit: Int, cursor: String): NotificationConnection!
}
extend type Mutation {
  markNotificationRead(notificationId: ID!): Boolean!
}
```

- Show unread notification count badge in nav bar (query `myNotifications` and count unread)
- On active reservation page: subscribe to `reservationUpdated` — status badge updates live without refresh
- On parking page: subscribe to `lotAvailabilityChanged` for each visible lot — available count updates live

**Step 7 — Add notification-worker to Docker Compose**
Add `notification-worker` container with `RABBITMQ_URL`, `SMTP_HOST=mailhog`, `SMTP_PORT=1025`, `REDIS_URL`, `RESERVATION_SERVICE_URL`.

### How to verify completion
- After payment confirmation, an email appears in Mailhog at `http://localhost:8025`
- After payment confirmation, an in-app notification appears on the notifications page
- Active reservation page status badge updates live without a page refresh after a status change
- Parking result page available counts update without page refresh when availability changes
- Triggering the same RabbitMQ event twice does not create duplicate notifications (dedupe key check)
- Dead-letter queue receives messages when the worker is stopped and retries are exhausted

---

## Phase 7 — Operator Portal

### What it is
The operator-service, full role-based access enforcement, lot management, pricing rule editing, and availability control from the operator portal UI.

### What it solves
The supply side of the platform. Operators must be able to manage their lots for the parking search to reflect meaningful real-world data.

### Services and files involved
- `services/operator-service/` — full Java implementation
- `services/graphql-gateway/` — operator queries and mutations with role enforcement
- `apps/web/` — all six operator portal pages
- `packages/graphql-schema/schema.graphql` — OperatorLot, LotMetrics, operator mutation types
- Database migrations for `operators` table and `audit_logs` table

### Step-by-step implementation

**Step 1 — Database migrations in operator-service**
- `V1__create_operators.sql` — id, company_name, contact_email, created_at, updated_at
- `V2__create_audit_logs.sql` — id, actor_id (nullable UUID), actor_type, entity_type, entity_id (nullable UUID), action, metadata_json (jsonb), created_at. Index on `(entity_type, entity_id)` and `(actor_id, created_at DESC)`.

**Step 2 — Role-based access control in the GraphQL gateway**
Extend the JWT middleware to enforce roles:
- If a query or mutation is marked `@operatorOnly`, verify `context.user.role === 'operator'` before resolving. Return `FORBIDDEN` error otherwise.
- If a query or mutation is marked `@commuter`, allow commuters, operators, and admins.
- Ensure an operator cannot manage lots belonging to a different `operator_id`: resolver checks that the `lot.operator_id` matches the `JWT.sub` linked operator.

**Step 3 — Implement operator-service**

All endpoints require a valid JWT with `role = operator`. Extract `operatorId` from a lookup of `user_id` → `operators` table.

`GET /v1/operator/lots`
- Return all `parking_lots` where `operator_id = :operatorId`
- Include current `available_count` from Redis for each lot

`PATCH /v1/operator/lots/{lotId}/metadata`
- Accept subset of lot fields: name, address fields, open/close times, timezone, risk_tag, lighting_score, is_active
- Verify `lot.operator_id` matches requesting operator
- Update `parking_lots`, update `updated_at`
- Write `audit_logs` entry
- Publish `lot.metadata_updated` to `operator.events` exchange

`PUT /v1/operator/lots/{lotId}/pricing-rules`
- Accept full replacement array of pricing rule objects
- Verify operator ownership
- Delete existing rules and insert new set in a single transaction
- Write audit log
- Publish `lot.metadata_updated`

`POST /v1/operator/lots/{lotId}/availability`
- Accept `{ availableCount: int }`
- Validate `0 <= availableCount <= active_spots`
- Write to Redis `lot:{lotId}:available_count`
- Write `lot:{lotId}:last_refreshed_at`
- Write audit log
- Publish `lot.availability_changed` to `reservation.events` exchange (which triggers live subscription in gateway)

`GET /v1/operator/lots/{lotId}/metrics?startDate=&endDate=`
- Aggregate from `reservations` table: total hold attempts (not available from this service directly — query reservation-service or read from a shared read-model), confirmed count, cancelled count, expired count, sum of `amount_cents` for confirmed/completed
- Return `{ totalReservations, confirmedCount, cancelledCount, expiredCount, totalRevenueCents, currentOccupancy }`

**Step 4 — Wire operator operations into the GraphQL gateway**
Add to schema:
```graphql
type OperatorLot {
  id: ID!
  name: String!
  availableCount: Int!
  activeSpots: Int!
  totalSpots: Int!
  riskTag: String!
  lightingScore: Int!
  openTimeLocal: String!
  closeTimeLocal: String!
  isActive: Boolean!
}
type LotMetrics {
  totalReservations: Int!
  confirmedCount: Int!
  cancelledCount: Int!
  expiredCount: Int!
  totalRevenueCents: Int!
  currentOccupancy: Int!
}
input LotMetricsInput { startDate: String! endDate: String! }
input UpdateLotAvailabilityInput { lotId: ID! availableCount: Int! }
input UpdateLotMetadataInput { lotId: ID! name: String openTimeLocal: String closeTimeLocal: String riskTag: String lightingScore: Int }
input UpdatePricingRulesInput { lotId: ID! rules: [PricingRuleInput!]! }
input PricingRuleInput { dayOfWeek: Int! startLocalTime: String! endLocalTime: String! multiplierBps: Int! }
extend type Query {
  operatorLots: [OperatorLot!]!
  operatorLotMetrics(lotId: ID!, input: LotMetricsInput!): LotMetrics!
}
extend type Mutation {
  updateLotAvailability(input: UpdateLotAvailabilityInput!): OperatorLot!
  updateLotMetadata(input: UpdateLotMetadataInput!): OperatorLot!
  updatePricingRules(input: UpdatePricingRulesInput!): [PricingRule!]!
}
```

**Step 5 — Operator portal UI**
All operator pages live under the `/operator` protected layout (requires `role === 'operator'` redirect guard).

Operator dashboard (`/operator`):
- Summary cards: total active lots, reservations today, estimated revenue today
- Table of lots with quick availability override input field per row

Lot list page (`/operator/lots`):
- Full list of lots with columns: name, status, available/total slots, risk tag, today's reservations, actions

Lot edit page (`/operator/lots/:id/edit`):
- Form for name, address, open/close times, timezone, risk_tag (select), lighting_score (slider 0–100), is_active (toggle)
- Calls `updateLotMetadata` mutation on save

Pricing rules page (`/operator/lots/:id/pricing`):
- Editable table of rules grouped by day of week
- Add row / delete row functionality
- "Save all rules" calls `updatePricingRules` mutation

Availability control page (`/operator/lots/:id/availability`):
- Current available count (live, via `operatorLots` query)
- Number input + "Update" button calls `updateLotAvailability`
- Submitting triggers the live subscription update for any commuters viewing that lot

Metrics page (`/operator/lots/:id/metrics`):
- Date range picker
- Stat cards: reservations, confirmations, cancellations, expirations, revenue
- Simple bar chart for daily reservation counts using Recharts

**Step 6 — Add operator-service to Docker Compose**
Add `operator-service` container with `SPRING_DATASOURCE_URL`, `REDIS_URL`, `RABBITMQ_URL`.

### How to verify completion
- Signing in as a user with `role = operator` loads the operator dashboard
- A commuter JWT calling `operatorLots` query receives a `FORBIDDEN` error
- Updating lot metadata via the operator portal is visible within 1 second on `GET /v1/lots/{lotId}` in parking-service
- Updating pricing rules takes effect on the next reservation hold price calculation
- Adjusting available count via operator portal updates `lot:{lotId}:available_count` in Redis and the live parking page for any commuter subscribed to that lot
- All operator writes produce rows in `audit_logs` with the correct actor_id and entity_id

---

## Phase 8 — Production Hardening

### What it is
All services deployed to AWS EKS, full CI/CD pipelines operational, Grafana dashboards and Prometheus alerts configured, Playwright E2E tests passing, and k6 load tests confirming the system holds up under concurrent load.

### What it solves
Turning a working local system into a production-grade deployment. This phase answers: "Can this run reliably for real users?"

### Services and files involved
- `infra/kubernetes/` — all Kubernetes manifests
- `infra/terraform/` — VPC, EKS, RDS, ElastiCache, S3, ECR, Secrets Manager
- `infra/grafana/dashboards/` — 5 Grafana dashboard JSON files
- `infra/prometheus/alerts.yml` — 6 alert rules
- `.github/workflows/` — 3 CI/CD pipeline files
- `apps/web/e2e/` — Playwright test suite
- `infra/k6/` — k6 load test scripts

### Step-by-step implementation

**Step 1 — Instrument every service with Prometheus metrics**
Each service must expose a `/metrics` endpoint:
- Node.js services: use `prom-client`. Register default metrics plus custom ones.
- Java services: add `micrometer-registry-prometheus` and `spring-boot-starter-actuator`. Expose `/actuator/prometheus`.
- Go: use `prometheus/client_golang` with a `/metrics` handler.
- Python worker: use `prometheus_client` with a background thread HTTP server.

Required metrics per service (from spec section 19.2):

| Service | Metrics |
|---|---|
| graphql-gateway | `gw_request_total`, `gw_error_total`, `gw_request_duration_seconds` (histogram), `gw_resolver_duration_seconds` |
| reservation-service | `rsv_hold_attempts_total`, `rsv_hold_failures_total`, `rsv_conflict_total`, `rsv_confirmed_total`, `rsv_expired_total` |
| payment-service | `pmt_intent_created_total`, `pmt_webhook_success_total`, `pmt_webhook_failure_total`, `pmt_webhook_duplicate_total` |
| parking-service | `pkg_search_total`, `pkg_cache_hits_total`, `pkg_stale_availability_total` |
| route-service | `route_fetch_latency_seconds`, `route_scoring_latency_seconds`, `route_external_errors_total` |
| notification-worker | `ntf_queue_lag`, `ntf_sent_total`, `ntf_retry_total`, `ntf_dead_letter_total` |

Every log line must be structured JSON with a `requestId` or `correlationId` field.

Update `infra/prometheus/prometheus.yml` to add scrape jobs for all service `/metrics` endpoints.

**Step 2 — Grafana dashboards**
Write JSON dashboard definitions in `infra/grafana/dashboards/`:
1. `user-journey.json` — funnel panels: route searches → parking searches → holds → payment intents → confirmations. Each panel shows count over time.
2. `reservation-reliability.json` — hold success rate, conflict rate, expiration rate, hold creation latency histogram.
3. `payment-operations.json` — payment intent volume, webhook success and failure rate, duplicate detection count.
4. `lot-availability.json` — per-lot `available_count` time series, cache hit ratio, stale availability count.
5. `route-service.json` — Google Maps API call latency, scoring duration, external API error rate.

Add a Grafana provisioning config in `infra/grafana/provisioning/dashboards/all.yml` to auto-load all JSON files.

**Step 3 — Prometheus alert rules**
Write `infra/prometheus/alerts.yml` with the following alert rules (exact from spec section 19.5):

```yaml
- alert: GraphQLHighLatency
  expr: histogram_quantile(0.95, rate(gw_request_duration_seconds_bucket[5m])) > 0.5
  for: 5m

- alert: ReservationHoldHighFailureRate
  expr: rate(rsv_hold_failures_total[5m]) / rate(rsv_hold_attempts_total[5m]) > 0.05
  for: 5m

- alert: StripeWebhookValidationFailures
  expr: increase(pmt_webhook_failure_total[10m]) > 3

- alert: RabbitMQDeadLetterGrowth
  expr: increase(ntf_dead_letter_total[5m]) > 0

- alert: LotAvailabilityStale
  expr: time() - pkg_last_refreshed_at > 60

- alert: RouteServiceExternalErrors
  expr: rate(route_external_errors_total[5m]) > 0.1
```

**Step 4 — Terraform infrastructure**
Write Terraform modules in `infra/terraform/`:

`modules/networking/` — VPC with public and private subnets across 2 AZs. Internet Gateway on public subnets. NAT Gateway for private subnet outbound access. No inbound public access to private subnets.

`modules/eks/` — EKS cluster in private node group subnets. Use managed node groups. Install AWS Load Balancer Controller for ALB Ingress.

`modules/rds/` — RDS PostgreSQL 16 instance. `publicly_accessible = false`. Enable PostGIS via parameter group. Automated backups enabled. Subnet group in private subnets.

`modules/elasticache/` — Redis 7 cluster. `publicly_accessible = false`. Subnet group in private subnets.

`modules/s3/` — Two buckets: `saferoute-dev-assets` and `saferoute-prod-assets`. Versioning enabled. Block public access on both.

`modules/ecr/` — One ECR repository per service (8 total). Image scanning on push enabled.

`modules/secrets/` — Secrets Manager entries for: `POSTGRES_PASSWORD`, `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`, `GOOGLE_CLIENT_SECRET`, `GOOGLE_MAPS_API_KEY`, `JWT_PRIVATE_KEY`. Never commit these values to git.

**Step 5 — Kubernetes manifests**
Write Kubernetes YAML in `infra/kubernetes/`:

Namespaces: `saferoute-app`, `saferoute-observability`.

For each of the 8 services, write:
- `Deployment` — image from ECR (tagged with `${COMMIT_SHA}`), resource requests and limits defined on every container, readiness probe on `/internal/ready`, liveness probe on `/internal/health`.
- `Service` — ClusterIP for all services. One `Ingress` object for the graphql-gateway only, pointing to the AWS ALB.
- `HorizontalPodAutoscaler` — minReplicas 2, maxReplicas 4, targetCPUUtilizationPercentage 70.
- `ConfigMap` — non-secret environment config.
- `Secret` — references to AWS Secrets Manager via External Secrets Operator or injected by CI.
- `PodDisruptionBudget` — `minAvailable: 1` for all core services.

Production replica counts: all services start at 2 replicas.

All pods must define both `requests` and `limits` for CPU and memory. No BestEffort pods allowed.

**Step 6 — GitHub Actions pipelines**
Write three workflow files:

`.github/workflows/pr.yml` (runs on pull request):
```
1. pnpm install --frozen-lockfile
2. turbo lint
3. turbo test (JS/TS)
4. Go test ./... in route-service
5. poetry run pytest in notification-worker
6. ./gradlew test for each Java service
7. GraphQL schema validation (check schema compiles)
8. Docker build smoke check for each service (build image, do not push)
```

`.github/workflows/main.yml` (runs on push to main):
```
1. All steps from PR pipeline
2. Build and push Docker images to ECR tagged with $GITHUB_SHA
3. Apply Flyway migrations to staging RDS
4. kubectl apply -f infra/kubernetes/ --namespace saferoute-app (staging cluster)
5. Wait for rollout: kubectl rollout status deployment/... (each service)
6. Run smoke test: curl the GraphQL health endpoint and assert 200
```

`.github/workflows/release.yml` (manual dispatch):
```
1. Requires manual approval in GitHub environment "production"
2. Build and push release-tagged Docker images to ECR
3. Apply Flyway migrations to production RDS
4. Rolling deployment to production EKS namespace
5. Post-deploy smoke test
6. Alert Slack on failure (optional)
```

**Step 7 — Playwright E2E test suite**
Write tests in `apps/web/e2e/` using Playwright:

- `auth.spec.ts` — sign in with Google OAuth (use a test account), verify redirect to `/app/routes`, verify `me` query returns correct user
- `routes.spec.ts` — enter origin and destination, submit, verify 2+ route cards appear with score and explanation text
- `parking.spec.ts` — after route results, verify parking page shows lots, open lot detail drawer
- `reservation.spec.ts` — select a lot, set time window, click Reserve, verify hold created with countdown
- `payment.spec.ts` — enter Stripe test card details, submit, call Stripe CLI to trigger webhook success, verify reservation status becomes `confirmed`
- `active-reservation.spec.ts` — verify active reservation page shows lot name, QR code element, countdown timer
- `cancel.spec.ts` — cancel an active reservation, verify status changes to `cancelled`

Use Playwright `page.route()` to mock the Stripe webhook trigger in the test environment.

**Step 8 — k6 load tests**
Write k6 scripts in `infra/k6/`:

`route-search-burst.js`:
- 50 virtual users
- Each VU sends `searchRoutes` GraphQL query with Phoenix→Tempe coordinates
- Duration: 60 seconds
- Assert: p95 < 1000ms, error rate < 1%

`parking-nearby-search.js`:
- 30 virtual users
- Each VU sends `nearbyParking` query for Tempe coordinates
- Duration: 60 seconds
- Assert: p95 < 800ms

`concurrent-reservation-holds.js`:
- 20 virtual users, all start at the same timestamp
- Each VU attempts to create a hold for the same lot and the same time window simultaneously
- Assert: exactly `active_spots` succeed with 200, the rest return 409
- Assert: no 500 errors

**Step 9 — Security hardening checklist**
Before declaring V1 done, verify each item:
- [ ] All external endpoints served over HTTPS only
- [ ] JWT signature verified on every request at the gateway
- [ ] Internal service calls do not re-accept user-supplied JWT headers blindly
- [ ] Stripe webhook `Stripe-Signature` header verified before processing
- [ ] Google OAuth `redirectUri` validated against allowlist in auth-service
- [ ] S3 uploads use pre-signed URLs; raw credentials never go to the client
- [ ] RDS instance `publicly_accessible = false`
- [ ] ElastiCache not in public subnet
- [ ] Rate limiting on `searchRoutes` and `createReservationHold` mutations (e.g., `express-rate-limit` on the gateway)
- [ ] No secrets in code, environment files checked into git, or CI logs
- [ ] Audit log rows written for all operator writes

### How to verify completion (V1 Acceptance Criteria)

All of the following must be true before V1 is declared complete:

| Criterion | Where to verify |
|---|---|
| Web login works with Google OAuth | Browser demo flow |
| Route search returns ranked options with explanations | Route results page |
| Nearby parking search works against seeded lots | Parking results page |
| Reservation hold creates and expires after timeout if unpaid | `reservations` table + scheduler logs |
| Stripe webhook confirms reservation exactly once | `payments` table `last_webhook_event_id` check |
| Active reservation page shows QR token and countdown | Active reservation page |
| Operator can modify lot pricing and available count | Operator portal → lot availability + pricing |
| All services run locally with `docker compose up` | `docker compose ps` all healthy |
| All services deploy to EKS staging | `kubectl get pods -n saferoute-app` all running |
| Grafana dashboards and critical alerts are present | Grafana UI `http://<grafana>/dashboards` |
| Playwright happy-path test passes | `npx playwright test` green |
| k6 concurrent reservation test passes | `k6 run infra/k6/concurrent-reservation-holds.js` assertions pass |

---

## Quick reference — Key files per phase

| Phase | Key files to create |
|---|---|
| 0 | `pnpm-workspace.yaml`, `turbo.json`, `docker-compose.yml`, `.env.shared`, `prometheus.yml`, `ci.yml`, `packages/config/tsconfig.base.json` |
| 1 | `auth-service/migrations/`, `graphql-gateway/src/server.ts`, `apps/web/src/main.tsx`, `packages/graphql-schema/schema.graphql` |
| 2 | `route-service/internal/scoring/scorer.go`, `route-service/internal/maps/client.go`, incidents migration SQL, seed SQL |
| 3 | `parking-service/src/main/resources/db/migration/`, `LotSearchController.java`, `DataSeeder.java` |
| 4 | `reservation-service/.../ReservationController.java`, `HoldService.java` (with `SELECT FOR UPDATE`), `ExpirationScheduler.java` |
| 5 | `payment-service/.../PaymentController.java`, `StripeWebhookHandler.java`, `apps/web/src/pages/checkout/payment/` |
| 6 | `notification_worker/main.py`, `consumers/reservation_consumer.py`, `graphql-gateway/src/subscriptions.ts` |
| 7 | `operator-service/.../OperatorLotController.java`, `apps/web/src/pages/operator/` (all 6 pages) |
| 8 | `infra/kubernetes/`, `infra/terraform/`, `infra/grafana/dashboards/`, `alerts.yml`, `.github/workflows/`, `apps/web/e2e/`, `infra/k6/` |
