# SafeRoute Detailed Build Specification

## Document purpose
This document is the single source of truth for building SafeRoute. It is intentionally opinionated and prescriptive. It defines one implementation path only. Do not treat this as a brainstorming document. Do not substitute alternate frameworks, alternate cloud providers, alternate messaging systems, alternate databases, or alternate architectural patterns unless the document explicitly calls for an extension in a later phase.

This specification is written so that any engineer or AI coding assistant can follow the same plan and arrive at the same system shape with minimal deviation.

---

# 1. Product definition

## 1.1 Product name
SafeRoute

## 1.2 Product summary
SafeRoute is a commuter web and mobile platform that lets a user:
- search for a destination
- compare route options using ETA plus a deterministic safety score
- find nearby parking lots with live availability
- reserve a parking spot for a time window
- pay for the reservation
- receive live updates about reservation state and lot availability

The system also includes an operator portal for parking lot operators to manage lot metadata, pricing rules, and spot availability.

## 1.3 Product positioning
This is not a full navigation system and not a rideshare system.
This is not a general smart-city platform.
This is a focused consumer and operator product for route comparison and parking reservation.

## 1.4 Primary user journeys
### Commuter journey
1. User signs in.
2. User enters origin and destination.
3. User receives 2 to 3 route options with ETA and safety explanation.
4. User views parking lots near destination.
5. User chooses a lot and time window.
6. User reserves a spot.
7. User pays.
8. User receives a confirmation and QR code.
9. User can view active reservation and history.

### Operator journey
1. Operator signs in.
2. Operator manages one or more lots.
3. Operator updates pricing and lot operating hours.
4. Operator adjusts available spot count if needed.
5. Operator reviews occupancy and reservation metrics.

---

# 2. Non-negotiable implementation decisions

The following decisions are fixed and must not be changed in the initial implementation.

## 2.1 Frontend and mobile
- Web frontend must be built in **React + TypeScript + Tailwind CSS**.
- iOS app must be built in **SwiftUI**.
- The mobile app must implement only commuter-facing core workflows, not operator workflows.

## 2.2 API shape
- The client-facing API must be **GraphQL**.
- There will be a single **Node.js + TypeScript GraphQL Gateway**.
- The gateway is the only externally exposed application API.
- Internal services communicate over REST and RabbitMQ.

## 2.3 Backend service split
There will be exactly these backend services in V1:
1. **graphql-gateway** (Node.js + TypeScript)
2. **auth-service** (Node.js + TypeScript)
3. **parking-service** (Java + Spring Boot + Hibernate)
4. **reservation-service** (Java + Spring Boot + Hibernate)
5. **payment-service** (Java + Spring Boot + Hibernate)
6. **route-service** (Go)
7. **notification-worker** (Python)
8. **operator-service** (Java + Spring Boot + Hibernate)

Do not merge reservation-service into parking-service.
Do not put reservation state transitions inside GraphQL resolvers.
Do not move route scoring into the frontend.

## 2.4 Data stores
- **Postgres** is the system of record for all transactional and long-lived business data.
- **Redis** is used only for hot reads, ephemeral state, and dedupe or short-lived coordination.
- **S3** is used only for object storage such as lot images, operator imports, and exported debug snapshots.
- No other database is allowed in this project.

## 2.5 Messaging
- **RabbitMQ** is the only messaging system for this project.
- RabbitMQ must be used for background jobs, reminders, reservation expiration, and notification dispatch.
- Redis Pub/Sub must not be used as the primary async job system.

## 2.6 Cloud and deployment
- Production target is **AWS**.
- Compute orchestration must be **Kubernetes on Amazon EKS**.
- Postgres must run on **Amazon RDS for PostgreSQL**.
- Redis must run on **Amazon ElastiCache**.
- Object storage must be **Amazon S3**.
- Metrics must be scraped by **Prometheus** and visualized in **Grafana**.
- Local development must run with **Docker Compose**.

## 2.7 Auth and identity
- External login provider for V1 is **Google OAuth 2.0** only.
- SafeRoute will not use a third-party auth SaaS product.
- The auth-service will perform the OAuth code exchange and issue first-party JWTs.
- All internal services trust JWTs signed by auth-service.

## 2.8 Payments
- Payment provider for V1 is **Stripe**.
- Payment authorization and webhook processing must go through payment-service only.
- Reservation confirmation happens only after webhook-confirmed payment success.

## 2.9 Route scoring
- Route scoring is deterministic and rule-based in V1.
- No machine learning model will be used.
- The scoring algorithm must be explainable and return score breakdowns.

## 2.10 API versioning and schema evolution
- Internal REST services will use `/v1` path versioning.
- GraphQL gateway will evolve the schema without path versioning.
- Breaking changes are not allowed once frontend and mobile adopt a field.

---

# 3. Scope, goals, and non-goals

## 3.1 V1 goals
The shipped V1 must support:
- Google sign-in
- route search with 2 to 3 ranked route options
- route safety scoring and explanation
- nearby parking lot search
- live lot availability display
- reservation holds
- payment and confirmation
- active reservation display with QR token
- reservation history
- operator lot management
- observability dashboards
- deployment to AWS EKS

## 3.2 Explicit non-goals for V1
Do not implement any of the following in V1:
- Android app
- turn-by-turn navigation
- social features
- driver reviews
- ML-based prediction
- loyalty system
- surge market simulation beyond pricing rules
- multi-provider auth
- advanced revenue accounting
- multiple payment processors
- sensor hardware integration beyond simulated updates

---

# 4. System architecture

## 4.1 Architecture overview
The system follows a gateway plus domain services model.

### External clients
- React web app
- SwiftUI iOS app

### Public entry points
- GraphQL Gateway over HTTPS
- Auth callback endpoint over HTTPS
- Stripe webhook endpoint over HTTPS

### Internal services
- auth-service
- parking-service
- reservation-service
- payment-service
- route-service
- operator-service
- notification-worker

### Infrastructure dependencies
- Google Maps Routes API
- Google Maps Places API
- Google OAuth 2.0
- Stripe
- RabbitMQ
- Redis
- Postgres
- S3
- Prometheus
- Grafana

## 4.2 High-level request flow
### Read flow
Client -> GraphQL Gateway -> one or more internal services -> composed response -> client

### Write flow
Client -> GraphQL Gateway -> domain service -> Postgres transaction -> optional RabbitMQ event -> worker consumption -> side effect

### Payment confirmation flow
Client starts payment -> Stripe payment intent -> Stripe webhook -> payment-service validates -> payment-service instructs reservation-service to confirm reservation -> event published -> notification-worker sends confirmation

---

# 5. Repository and project structure

This project must use a monorepo.

## 5.1 Monorepo toolchain
- **pnpm workspaces** for JavaScript and TypeScript package management
- **Turborepo** for task orchestration
- Java services live under `services/` with their own Gradle wrappers
- Go service uses its own module under `services/route-service`
- Python worker uses `uv` or `poetry`; choose **poetry** and keep it fixed

## 5.2 Repository structure
```text
saferoute/
  apps/
    web/
    ios/
  services/
    graphql-gateway/
    auth-service/
    parking-service/
    reservation-service/
    payment-service/
    route-service/
    notification-worker/
    operator-service/
  packages/
    shared-types/
    graphql-schema/
    ui/
    config/
  infra/
    docker/
    kubernetes/
    terraform/
    grafana/
    prometheus/
  docs/
    architecture/
    api/
    db/
    runbooks/
    adr/
```

## 5.3 Language standards
- Node services: TypeScript strict mode on
- Java services: Java 21, Spring Boot 3.x, Hibernate/JPA, Flyway migrations
- Go service: Go 1.24+ style-compatible module, standard library first
- Python worker: Python 3.12, FastAPI not needed, pure worker process only

---

# 6. Service responsibilities and ownership

## 6.1 graphql-gateway
### Tech
- Node.js 22+
- TypeScript
- Apollo Server
- Express

### Responsibilities
- expose GraphQL schema
- authenticate JWTs
- call internal domain services
- aggregate responses for web and mobile clients
- expose subscriptions through WebSocket for lot availability and reservation updates
- map internal REST errors to GraphQL-safe error shapes

### Must not do
- own business rules for reservation eligibility
- calculate pricing
- write directly to Postgres
- execute payment confirmation logic

## 6.2 auth-service
### Tech
- Node.js 22+
- TypeScript
- Express
- jose for JWT signing and verification

### Responsibilities
- handle Google OAuth code exchange
- create or update user record in Postgres
- issue SafeRoute access token and refresh token
- expose token refresh endpoint
- expose JWKS or signing key verification configuration for internal services

### Token rules
- access token TTL: 15 minutes
- refresh token TTL: 30 days
- refresh token stored hashed in Postgres
- tokens include role claims: `commuter`, `operator`, `admin`

## 6.3 parking-service
### Tech
- Java 21
- Spring Boot
- Spring Web
- Spring Data JPA
- Hibernate
- Flyway

### Responsibilities
- own parking lot metadata
- own parking spot definitions
- own pricing rules
- own search by radius and destination coordinates
- own lot detail retrieval
- own source-of-truth inventory snapshots
- publish lot availability update events when authoritative inventory changes

### Inventory design
- authoritative lot capacity and spot definitions live in Postgres
- current available count lives in Redis for low-latency reads
- parking-service can rebuild Redis from Postgres if cache is lost

## 6.4 reservation-service
### Tech
- Java 21
- Spring Boot
- Spring Data JPA
- Hibernate
- Flyway

### Responsibilities
- create reservation holds
- confirm reservation after payment success
- cancel reservations
- expire holds
- complete reservations after check-out
- keep reservation audit trail

### Strong consistency rule
This service owns reservation state and must enforce no double booking.
It must use Postgres transactions with row-level locking on the selected spot or lot allocation row.

## 6.5 payment-service
### Tech
- Java 21
- Spring Boot
- Spring Web
- Stripe Java SDK
- Flyway

### Responsibilities
- create Stripe payment intents
- persist payment intents and statuses
- receive and verify Stripe webhooks
- enforce idempotency on webhook processing
- call reservation-service confirmation endpoint only once per successful payment

## 6.6 route-service
### Tech
- Go
- net/http or chi router; use **chi** and keep this fixed

### Responsibilities
- call Google Maps Routes API
- calculate safety score for each route alternative
- return ranked routes with score breakdown and explanation
- cache route results in Redis via gateway-mediated cache keys

### Must not do
- persist long-term route history
- issue auth tokens
- call Stripe

## 6.7 notification-worker
### Tech
- Python 3.12
- pika for RabbitMQ
- Jinja2 for message templates

### Responsibilities
- consume reservation and lot update events
- send email notifications in V1
- write in-app notification records into Postgres via reservation-service or dedicated endpoint
- retry on transient failures
- dead-letter permanently failing jobs

## 6.8 operator-service
### Tech
- Java 21
- Spring Boot
- Spring Data JPA
- Hibernate
- Flyway

### Responsibilities
- manage operator-owned lots
- update lot metadata
- update pricing rules
- upload lot media references
- serve operator metrics aggregated from reservations and lot states

---

# 7. Data model

Postgres is the source of truth. Every business entity listed below must be implemented exactly once in Postgres.

## 7.1 Core tables

### users
| column | type | notes |
|---|---|---|
| id | uuid pk | generated by backend |
| email | varchar(255) unique not null | lowercase enforced |
| full_name | varchar(255) not null | |
| role | varchar(32) not null | commuter or operator or admin |
| created_at | timestamptz not null | |
| updated_at | timestamptz not null | |

### oauth_accounts
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| user_id | uuid fk users(id) | |
| provider | varchar(32) not null | always `google` in V1 |
| provider_user_id | varchar(255) not null | |
| created_at | timestamptz not null | |

### refresh_tokens
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| user_id | uuid fk users(id) | |
| token_hash | varchar(255) not null | bcrypt or argon2 hash |
| expires_at | timestamptz not null | |
| revoked_at | timestamptz null | |
| created_at | timestamptz not null | |

### operators
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| company_name | varchar(255) not null | |
| contact_email | varchar(255) not null | |
| created_at | timestamptz not null | |
| updated_at | timestamptz not null | |

### parking_lots
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| operator_id | uuid fk operators(id) | |
| name | varchar(255) not null | |
| address_line_1 | varchar(255) not null | |
| city | varchar(128) not null | |
| state | varchar(64) not null | |
| postal_code | varchar(32) not null | |
| latitude | numeric(9,6) not null | |
| longitude | numeric(9,6) not null | |
| total_spots | integer not null | authoritative total |
| active_spots | integer not null | active and reservable |
| base_hourly_rate_cents | integer not null | |
| open_time_local | time not null | |
| close_time_local | time not null | |
| timezone | varchar(64) not null | IANA timezone |
| lighting_score | integer not null | 0 to 100 |
| risk_tag | varchar(32) not null | low medium high |
| is_active | boolean not null | |
| created_at | timestamptz not null | |
| updated_at | timestamptz not null | |

### parking_spots
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| lot_id | uuid fk parking_lots(id) | |
| spot_code | varchar(64) not null | unique per lot |
| spot_type | varchar(32) not null | standard ev accessible compact |
| level_label | varchar(32) null | |
| is_active | boolean not null | |
| created_at | timestamptz not null | |
| updated_at | timestamptz not null | |

### pricing_rules
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| lot_id | uuid fk parking_lots(id) | |
| day_of_week | smallint not null | 0-6 |
| start_local_time | time not null | |
| end_local_time | time not null | |
| multiplier_bps | integer not null | 10000 = 1.0 |
| is_active | boolean not null | |
| created_at | timestamptz not null | |
| updated_at | timestamptz not null | |

### incidents
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| source | varchar(64) not null | simulated or imported |
| external_reference | varchar(255) null | |
| latitude | numeric(9,6) not null | |
| longitude | numeric(9,6) not null | |
| severity | varchar(16) not null | low medium high |
| category | varchar(64) not null | collision theft roadwork lighting |
| occurred_at | timestamptz not null | |
| expires_at | timestamptz null | |
| created_at | timestamptz not null | |

### reservations
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| user_id | uuid fk users(id) | |
| lot_id | uuid fk parking_lots(id) | |
| spot_id | uuid fk parking_spots(id) | nullable until specific assignment if using lot-level allocation |
| start_time | timestamptz not null | |
| end_time | timestamptz not null | |
| status | varchar(32) not null | initiated hold_created payment_pending confirmed active expired cancelled completed |
| amount_cents | integer not null | |
| currency | varchar(8) not null | usd |
| qr_code_token | varchar(255) null | issued after confirmed |
| hold_expires_at | timestamptz null | |
| confirmed_at | timestamptz null | |
| cancelled_at | timestamptz null | |
| completed_at | timestamptz null | |
| created_at | timestamptz not null | |
| updated_at | timestamptz not null | |

### reservation_events
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| reservation_id | uuid fk reservations(id) | |
| from_status | varchar(32) null | |
| to_status | varchar(32) not null | |
| actor_type | varchar(32) not null | user system operator webhook |
| actor_id | uuid null | |
| metadata_json | jsonb not null | |
| created_at | timestamptz not null | |

### payments
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| reservation_id | uuid fk reservations(id) unique | one payment record per reservation |
| provider | varchar(32) not null | stripe |
| provider_payment_intent_id | varchar(255) unique not null | |
| amount_cents | integer not null | |
| currency | varchar(8) not null | |
| status | varchar(32) not null | requires_payment_method processing succeeded failed canceled refunded |
| idempotency_key | varchar(255) unique not null | |
| last_webhook_event_id | varchar(255) null | |
| created_at | timestamptz not null | |
| updated_at | timestamptz not null | |

### lot_images
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| lot_id | uuid fk parking_lots(id) | |
| s3_key | varchar(512) not null | |
| sort_order | integer not null | |
| created_at | timestamptz not null | |

### in_app_notifications
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| user_id | uuid fk users(id) | |
| category | varchar(64) not null | reservation_confirmed reservation_expired lot_update |
| title | varchar(255) not null | |
| body | text not null | |
| is_read | boolean not null default false | |
| metadata_json | jsonb not null | |
| created_at | timestamptz not null | |

### audit_logs
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| actor_id | uuid null | |
| actor_type | varchar(32) not null | user operator admin system |
| entity_type | varchar(64) not null | |
| entity_id | uuid null | |
| action | varchar(128) not null | |
| metadata_json | jsonb not null | |
| created_at | timestamptz not null | |

## 7.2 Indexes
The following indexes are mandatory:
- users(email)
- oauth_accounts(provider, provider_user_id)
- parking_lots(latitude, longitude) via PostGIS or numeric search strategy
- reservations(user_id, created_at desc)
- reservations(lot_id, start_time, end_time)
- reservations(status, hold_expires_at)
- payments(provider_payment_intent_id)
- incidents(occurred_at)
- incidents(latitude, longitude)
- in_app_notifications(user_id, created_at desc)

## 7.3 Geospatial decision
Use **PostGIS** extension on RDS PostgreSQL.
This is mandatory.
Do not implement manual Haversine filtering in the application layer for lot search.
Store lot coordinates in Postgres and run radius search there.

## 7.4 Redis key design
Redis stores ephemeral and computed state only.

### Key patterns
- `lot:{lotId}:available_count` -> integer
- `lot:{lotId}:last_refreshed_at` -> unix epoch seconds
- `route:{originHash}:{destinationHash}:{departureBucket}` -> JSON serialized route response, TTL 300 seconds
- `reservation_hold:{reservationId}` -> short-lived hold metadata, TTL 10 minutes
- `reservation_update:{reservationId}` -> recent event pointer for subscriptions, TTL 30 minutes
- `jwt:blacklist:{tokenId}` -> only if token revocation is implemented later
- `notification_dedupe:{eventId}` -> boolean marker, TTL 24 hours

Redis must not contain authoritative pricing rules or final payment status.

## 7.5 S3 key design
Use a single bucket per environment.

### Bucket naming
- `saferoute-dev-assets`
- `saferoute-prod-assets`

### Key prefixes
- `lot-images/{lotId}/{uuid}.jpg`
- `operator-imports/{operatorId}/{yyyy}/{mm}/{dd}/{filename}`
- `exports/debug/{yyyy}/{mm}/{dd}/{uuid}.json`

---

# 8. Internal APIs

Internal services communicate via REST over the cluster network.
Every service must expose `/internal/health` and `/internal/ready` endpoints.

## 8.1 auth-service APIs
### POST /v1/auth/google/callback
Request body:
```json
{
  "code": "string",
  "redirectUri": "string"
}
```
Response:
```json
{
  "accessToken": "jwt",
  "refreshToken": "opaque-or-jwt",
  "user": {
    "id": "uuid",
    "email": "user@example.com",
    "fullName": "User Name",
    "role": "commuter"
  }
}
```

### POST /v1/auth/refresh
Request body:
```json
{
  "refreshToken": "string"
}
```
Response same shape as callback.

## 8.2 parking-service APIs
### GET /v1/lots/nearby
Query params:
- `lat`
- `lng`
- `radiusMeters`
- `startTime`
- `endTime`

Response:
```json
{
  "lots": [
    {
      "id": "uuid",
      "name": "Lot A",
      "latitude": 0,
      "longitude": 0,
      "distanceMeters": 0,
      "availableCount": 25,
      "hourlyRateCents": 1200,
      "lightingScore": 84,
      "riskTag": "low",
      "openTimeLocal": "06:00:00",
      "closeTimeLocal": "23:00:00"
    }
  ]
}
```

### GET /v1/lots/{lotId}
Returns lot details, images, pricing rules, and available count.

### POST /v1/lots/{lotId}/availability
Operator-only. Updates live available count.

## 8.3 reservation-service APIs
### POST /v1/reservations/holds
Request body:
```json
{
  "userId": "uuid",
  "lotId": "uuid",
  "startTime": "2026-04-20T15:00:00Z",
  "endTime": "2026-04-20T18:00:00Z"
}
```
Response:
```json
{
  "reservationId": "uuid",
  "status": "hold_created",
  "amountCents": 3600,
  "currency": "usd",
  "holdExpiresAt": "2026-04-20T14:10:00Z"
}
```

### POST /v1/reservations/{reservationId}/confirm
Internal only. Called by payment-service after verified payment success.

### POST /v1/reservations/{reservationId}/cancel
### POST /v1/reservations/{reservationId}/complete
### GET /v1/reservations/{reservationId}
### GET /v1/users/{userId}/reservations

## 8.4 payment-service APIs
### POST /v1/payments/intents
Request body:
```json
{
  "reservationId": "uuid",
  "amountCents": 3600,
  "currency": "usd",
  "idempotencyKey": "uuid"
}
```
Response:
```json
{
  "paymentId": "uuid",
  "providerPaymentIntentId": "pi_xxx",
  "clientSecret": "secret",
  "status": "requires_payment_method"
}
```

### POST /v1/payments/webhooks/stripe
Consumes Stripe events. No public schema beyond provider contract.

## 8.5 route-service APIs
### POST /v1/routes/score
Request body:
```json
{
  "origin": {"lat": 0, "lng": 0},
  "destination": {"lat": 0, "lng": 0},
  "departureTime": "2026-04-20T14:30:00Z"
}
```
Response:
```json
{
  "routes": [
    {
      "routeId": "r1",
      "etaMinutes": 23,
      "distanceMeters": 12400,
      "safetyScore": 82,
      "trafficDelayMinutes": 4,
      "encodedPolyline": "...",
      "riskFlags": ["medium_incident_density"],
      "explanation": "Slightly longer route with lower incident density and lower parking risk.",
      "breakdown": {
        "incidentPenalty": 8,
        "timeOfDayPenalty": 4,
        "parkingRiskPenalty": 6,
        "trafficStressPenalty": 0
      }
    }
  ]
}
```

---

# 9. GraphQL schema contract

The GraphQL schema must be the only client contract. The following top-level design is mandatory.

## 9.1 Query types
```graphql
type Query {
  me: User!
  searchRoutes(input: RouteSearchInput!): [RouteOption!]!
  nearbyParking(input: NearbyParkingInput!): [ParkingLotSummary!]!
  parkingLot(id: ID!): ParkingLot!
  activeReservation: Reservation
  myReservations(limit: Int = 20, cursor: String): ReservationConnection!
  myNotifications(limit: Int = 20, cursor: String): NotificationConnection!
  operatorLots: [OperatorLot!]!
  operatorLotMetrics(lotId: ID!, input: LotMetricsInput!): LotMetrics!
}
```

## 9.2 Mutation types
```graphql
type Mutation {
  createReservationHold(input: CreateReservationHoldInput!): ReservationHoldResult!
  createPaymentIntent(reservationId: ID!): PaymentIntentResult!
  cancelReservation(reservationId: ID!): Reservation!
  markNotificationRead(notificationId: ID!): Boolean!
  updateLotAvailability(input: UpdateLotAvailabilityInput!): OperatorLot!
  updateLotMetadata(input: UpdateLotMetadataInput!): OperatorLot!
  updatePricingRules(input: UpdatePricingRulesInput!): [PricingRule!]!
}
```

## 9.3 Subscription types
```graphql
type Subscription {
  reservationUpdated(reservationId: ID!): Reservation!
  lotAvailabilityChanged(lotId: ID!): ParkingLotSummary!
}
```

## 9.4 Gateway resolver rules
- Resolvers must be thin.
- Resolvers call service clients.
- Resolvers must not open DB connections.
- Resolvers may merge results and map types.
- Resolvers may perform auth and permission checks.

---

# 10. Reservation and inventory strategy

This is the most important business correctness section. Follow this exactly.

## 10.1 Allocation strategy
Use **lot-level availability with optional spot assignment at confirmation time**.
Do not build an individual spot-picking UI in V1.
Users reserve a slot in a lot for a time window, not a chosen numbered spot.

### Why this is fixed
This keeps the UX simple and avoids overengineering the hold model. The system can still store `spot_id` later if check-in assigns a physical spot.

## 10.2 Availability counters
Each lot has:
- `total_spots`
- `active_spots`
- live `available_count` in Redis

Reservation-service must validate availability against Postgres-backed capacity and current overlapping confirmed/held reservations before creating a hold.

## 10.3 Hold behavior
- hold duration is **10 minutes**
- status becomes `hold_created`
- a payment intent is created immediately after hold creation
- if payment is not confirmed before `hold_expires_at`, the hold expires automatically

## 10.4 Overlap logic
Two reservations conflict if:
```text
existing.start_time < new.end_time
AND existing.end_time > new.start_time
AND existing.status IN ('hold_created', 'payment_pending', 'confirmed', 'active')
```

## 10.5 Concurrency control
Reservation-service must use:
- a Postgres transaction
- row lock on the `parking_lots` record
- overlap count query inside the same transaction
- insert reservation if overlap count < active_spots

This is the only accepted V1 strategy.
Do not use Redis as the only concurrency control mechanism.
Do not use optimistic locking for reservation creation.

## 10.6 Confirmation flow
Only payment-service may trigger reservation confirmation.
Reservation-service sets:
- status -> `confirmed`
- confirmed_at timestamp
- qr_code_token generated
Then it publishes `reservation.confirmed`.

## 10.7 Expiration flow
A RabbitMQ-delivered job runs expiration.
If current time > hold_expires_at and reservation status is still `hold_created` or `payment_pending`, reservation-service sets status -> `expired` and publishes `reservation.expired`.

---

# 11. Routing and safety scoring strategy

## 11.1 Route source
Use **Google Maps Routes API** to fetch route alternatives. The route-service will request multiple alternatives and then score them.

## 11.2 Scoring model
The scoring model is deterministic and fixed.

### Formula
```text
base_score = 100
final_score = base_score
  - incident_penalty
  - time_of_day_penalty
  - destination_parking_penalty
  - traffic_stress_penalty
```

### Incident penalty
- query incidents within a corridor around the route polyline
- low severity incident: 2 points each
- medium severity incident: 5 points each
- high severity incident: 10 points each
- cap incident_penalty at 40

### Time of day penalty
- local time between 22:00 and 05:00 => 10 points
- local time between 05:00 and 07:00 => 4 points
- all other times => 0

### Destination parking penalty
Based on chosen destination lot or default top lot nearby:
- risk_tag low => 0
- risk_tag medium => 6
- risk_tag high => 12
Then subtract additional `(100 - lighting_score) / 10`, rounded down, capped at 8.

### Traffic stress penalty
- if traffic delay > 15 minutes => 8
- if traffic delay > 8 minutes => 4
- else 0

## 11.3 Returned explanation
Each route must return a human-readable explanation of 1 to 2 sentences built from the penalties above.
Example:
- Fastest option, but carries moderate risk due to incident density near the destination.
- Slightly longer option with lower incident exposure and better-lit nearby parking.

## 11.4 Incident data source
V1 uses **simulated incident data seeded into Postgres**.
Do not integrate live municipal feeds in V1.
Create a seed job that inserts incident density across realistic corridors for demo purposes.

---

# 12. Auth and security model

## 12.1 Login flow
Use Google OAuth authorization code flow.
Exact steps:
1. Web or iOS starts login with Google.
2. Google redirects to auth-service callback.
3. auth-service exchanges code for Google tokens.
4. auth-service fetches Google user profile.
5. auth-service upserts user and oauth_accounts.
6. auth-service issues SafeRoute access token and refresh token.
7. client stores access token in memory and refresh token in secure storage.

## 12.2 Token storage
- Web: refresh token in secure HTTP-only cookie, access token in memory only
- iOS: refresh token in Keychain, access token in memory

## 12.3 Roles
- commuter
- operator
- admin

## 12.4 Authorization rules
- commuter can view and manage only their own reservations and notifications
- operator can manage only lots belonging to their operator account
- admin can read all and manage incident seeds

## 12.5 Required security controls
- HTTPS everywhere
- JWT signature verification in gateway and internal services
- Stripe webhook signature verification
- Google callback redirect URI validation
- S3 signed uploads for lot images
- audit log on all operator writes
- rate limit route search and reservation mutations

---

# 13. Messaging design with RabbitMQ

RabbitMQ is used for asynchronous workflows only.
Use **quorum queues**.

## 13.1 Exchanges
- `reservation.events` topic exchange
- `notification.jobs` direct exchange
- `operator.events` topic exchange

## 13.2 Routing keys
- `reservation.created`
- `reservation.payment_pending`
- `reservation.confirmed`
- `reservation.expired`
- `reservation.cancelled`
- `lot.availability_changed`
- `lot.metadata_updated`

## 13.3 Queues
- `reservation-expiration-queue`
- `email-notification-queue`
- `inapp-notification-queue`
- `operator-metrics-refresh-queue`
- `dead-letter-queue`

## 13.4 Expiration handling
When a hold is created, reservation-service publishes a delayed expiration job with reservationId and holdExpiresAt.
If delayed delivery plugin is unavailable in local development, use a polling expiration scheduler in reservation-service. In production the desired path is delayed or scheduled job via queue. Keep code paths consistent by routing all expiration work through reservation-service.

## 13.5 Notification dedupe
notification-worker must write a Redis dedupe key for each processed event ID before sending side effects.
If key exists, skip processing.

---

# 14. Frontend requirements

## 14.1 Tech and architecture
- React 19-compatible app structure
- TypeScript strict mode
- Tailwind CSS
- Apollo Client
- React Router
- Zod for client-side validation

## 14.2 Mandatory screens
### Public
- landing page
- login page

### Commuter
- route search page
- route results page
- parking results page
- lot details drawer or page
- checkout page
- active reservation page
- reservation history page
- notifications page
- profile page

### Operator
- operator dashboard
- lot list page
- lot edit page
- pricing rules page
- availability control page
- metrics page

## 14.3 UX rules
- Route result cards must show ETA, distance, safety score, and explanation in one view.
- Parking search must default to lots near destination, not current location.
- Checkout must be no more than two steps after lot selection.
- Active reservation page must show start time, end time, QR code, and countdown.
- Operator dashboard must prioritize lot availability and reservation count.

## 14.4 State management
Use Apollo cache for server state.
Use React local state for form state.
Do not introduce Redux.

---

# 15. iOS app requirements

## 15.1 Scope
The iOS app exists to showcase mobile capability, not to replace the web app.

## 15.2 Must-have screens
- sign in
- destination search
- route options
- nearby parking list
- active reservation with QR code
- reservation history

## 15.3 Tech
- SwiftUI
- URLSession or Apollo iOS if desired; choose **URLSession with GraphQL HTTP requests** for V1 simplicity
- Keychain for refresh token

## 15.4 Must not include
- operator portal
- complex admin analytics
- map editing tools

---

# 16. Local development setup

Use Docker Compose for local development.

## 16.1 Containers
- postgres
- redis
- rabbitmq
- graphql-gateway
- auth-service
- parking-service
- reservation-service
- payment-service
- route-service
- notification-worker
- mailhog
- prometheus
- grafana

## 16.2 Local environment files
- `.env.shared`
- `.env.web`
- `.env.services`
- `.env.local.override` excluded from git

## 16.3 Seed data
A seed command must create:
- 2 operators
- 8 parking lots across one metro area
- 200 parking spots per lot logically represented through active_spots count and optional spot rows
- 50 incident records
- 10 demo reservations
- 2 operator accounts and 2 commuter accounts

---

# 17. AWS production deployment

## 17.1 AWS services to use
- Amazon EKS for Kubernetes cluster
- Amazon RDS for PostgreSQL
- Amazon ElastiCache for Redis
- Amazon S3 for object storage
- Amazon ECR for container images
- AWS Secrets Manager for secrets
- AWS ALB Ingress Controller for ingress
- CloudWatch for log shipping

## 17.2 Network model
- single VPC
- public subnets for ALB only
- private subnets for EKS nodes, RDS, Redis, RabbitMQ if self-managed
- RDS must not be publicly accessible
- Redis must not be publicly accessible

## 17.3 Kubernetes namespaces
- `saferoute-app`
- `saferoute-observability`

## 17.4 Kubernetes objects
Every service must have:
- Deployment
- Service
- HorizontalPodAutoscaler
- ConfigMap
- Secret reference
- PodDisruptionBudget for core services in production

## 17.5 Replica counts for production-like demo
- graphql-gateway: 2
- auth-service: 2
- parking-service: 2
- reservation-service: 2
- payment-service: 2
- route-service: 2
- operator-service: 2
- notification-worker: 2

## 17.6 Resource requests and limits
All workloads must define resource requests and limits. Do not deploy BestEffort pods.

---

# 18. CI/CD strategy

## 18.1 CI platform
Use **GitHub Actions**.

## 18.2 Required pipelines
### Pull request pipeline
- install dependencies
- lint web and Node services
- run unit tests for JS, Java, Go, Python
- run schema validation
- run Java build
- run Docker image build smoke checks

### Main branch pipeline
- all PR checks
- build and push Docker images to ECR
- apply database migrations to staging
- deploy to staging namespace
- run smoke tests

### Release pipeline
- manual promotion to production
- blue-green or rolling deployment with readiness probes
- post-deploy smoke test

## 18.3 Migration policy
Use **Flyway** for all Java-owned services.
Only one service may own each table’s migrations.
`auth-service` migrations may be implemented with node-pg-migrate or plain SQL. Keep it fixed to **node-pg-migrate**.

---

# 19. Observability strategy

## 19.1 Metrics system
- services expose Prometheus metrics endpoint
- Prometheus scrapes all app services
- Grafana reads from Prometheus

## 19.2 Required metric categories
### Gateway
- request count
- error count
- request duration histogram
- GraphQL resolver duration

### Reservation-service
- hold creation attempts
- hold creation failures
- conflict count
- confirmation count
- expiration count

### Payment-service
- payment intent creation count
- webhook success count
- webhook failure count
- duplicate webhook count

### Parking-service
- nearby search count
- cache hit ratio
- stale availability count

### Route-service
- route fetch latency
- route scoring latency
- external API error count

### Worker
- queue lag
- notification send count
- retry count
- dead-letter count

## 19.3 Logging
- JSON structured logs only
- every log must include requestId or correlationId
- reservation logs must include reservationId when present
- payment logs must include paymentId and providerPaymentIntentId when present

## 19.4 Dashboards
Create exactly these dashboards:
1. User Journey Dashboard
2. Reservation Reliability Dashboard
3. Payment Operations Dashboard
4. Lot Availability Dashboard
5. Route Service Dashboard

## 19.5 Alerts
Create exactly these alerts:
- GraphQL p95 latency > 500 ms for 5 minutes
- reservation hold failure rate > 5% for 5 minutes
- Stripe webhook validation failures > 3 in 10 minutes
- RabbitMQ dead-letter count > 0
- lot availability stale age > 60 seconds for any active lot
- route-service external API errors > threshold

---

# 20. Testing strategy

## 20.1 Unit tests
- GraphQL resolver tests
- auth token issue and refresh tests
- route scoring formula tests
- pricing calculation tests
- reservation overlap tests
- operator permission tests

## 20.2 Integration tests
- Google auth callback mocked flow
- lot search against seeded PostGIS data
- reservation hold under concurrency
- payment webhook confirms reservation exactly once
- expiration worker expires unpaid holds

## 20.3 End-to-end tests
Use Playwright for web.
Mandatory scenarios:
1. sign in
2. search route
3. search parking
4. reserve lot
5. create payment intent
6. simulate webhook success
7. show active reservation
8. cancel reservation

## 20.4 Performance tests
Use k6.
Mandatory scenarios:
- route search burst test
- parking lot nearby search test
- concurrent reservation hold test on same lot and same time window

## 20.5 Coverage goals
- core business logic packages: 80%+
- route scoring package: 90%+
- reservation overlap logic: 90%+

---

# 21. Phased implementation plan

## Phase 0: foundation
Deliverables:
- monorepo created
- docker-compose working
- Postgres and Redis reachable
- Prometheus and Grafana visible locally
- CI pipeline green on empty baseline

## Phase 1: auth and shell
Deliverables:
- Google OAuth working on web
- auth-service issues SafeRoute JWTs
- web app shell with route pages and protected routes
- base GraphQL gateway with `me` query

## Phase 2: route search
Deliverables:
- route-service integrated with Google Maps Routes API
- incidents seeded in Postgres
- route scoring formula implemented
- route results page functional

## Phase 3: parking search
Deliverables:
- PostGIS lot search
- lot detail page
- Redis available_count cache
- nearbyParking GraphQL query implemented

## Phase 4: reservations
Deliverables:
- reservation hold creation
- conflict-safe transaction logic
- hold expiration scheduling
- myReservations query

## Phase 5: payments
Deliverables:
- payment intents
- Stripe webhook verification
- reservation confirmation after webhook
- active reservation page with QR code

## Phase 6: notifications and subscriptions
Deliverables:
- RabbitMQ queues configured
- email and in-app notifications working
- GraphQL subscriptions for reservation updates and lot availability

## Phase 7: operator portal
Deliverables:
- operator login role assignment
- lot management pages
- pricing rules UI
- availability control page
- operator metrics page

## Phase 8: production hardening
Deliverables:
- EKS deployment
- ECR image pipeline
- full dashboards and alerts
- Playwright and k6 suites
- staging and production config separation

---

# 22. Seed data and demo strategy

## 22.1 Demo city
Use one city only for initial demo. Pick **Tempe, Arizona** or **Phoenix metro** and keep it fixed. Use one metro area only.

## 22.2 Lot distribution
Seed 8 lots near universities, downtown, commuter destinations, and transit hubs.
Each lot should have distinct:
- price
- risk tag
- lighting score
- hours

## 22.3 Incident simulation
Seed incidents along two popular corridors so route scoring visibly differs.
At least one route should be the fastest but less safe.
At least one route should be slightly longer but clearly safer.

## 22.4 Demo script
1. Search from home area to office area.
2. Compare route options.
3. Pick safer route.
4. View nearby parking.
5. Reserve lot.
6. Simulate payment success.
7. Show confirmation and QR.
8. Simulate operator reducing availability.
9. Show live subscription update.

---

# 23. Coding and architecture rules

## 23.1 General rules
- services own their domain and DB writes
- no cross-service direct DB access
- all inter-service calls must be authenticated inside cluster or network-restricted
- all writes produce audit logs where relevant
- all state transitions must be explicit and tested

## 23.2 Error handling rules
- internal services return structured JSON errors
- gateway maps service errors into stable GraphQL error codes
- retries allowed only for safe idempotent actions or explicitly idempotent side effects

## 23.3 API contracts
- request and response DTOs must be versioned per service package
- GraphQL schema descriptions are required for all public fields
- schema changes require matching web client updates in same PR when breaking UI assumptions

---

# 24. Acceptance criteria for V1 completion

SafeRoute V1 is considered complete only when all conditions below are true:
- web login works with Google OAuth
- route search returns ranked route options with explanations
- nearby parking search works against seeded lots
- reservation hold can be created and expires after timeout if unpaid
- Stripe payment webhook confirms reservation exactly once
- active reservation page displays QR token and countdown
- operator can modify lot pricing and available count
- all services run locally with Docker Compose
- all services deploy to EKS staging
- Grafana dashboards and critical alerts are present
- Playwright happy-path test passes
- k6 concurrent reservation scenario runs successfully

---

# 25. What not to change when using AI tooling

When feeding this project into AI tools, keep the following fixed:
- keep GraphQL gateway in Node.js and TypeScript
- keep domain services in Java Spring Boot except route-service and notification-worker
- keep route-service in Go
- keep RabbitMQ for background jobs
- keep Postgres as source of truth
- keep Redis only for ephemeral state and caching
- keep Stripe as payment provider
- keep Google OAuth and Google Maps Routes API
- keep EKS deployment target on AWS
- keep deterministic route scoring
- keep lot-level reservation instead of spot-picking UI

Any AI suggestion that changes these foundations should be rejected unless explicitly approved in a later architecture revision.

---

# 26. Resume bullets
1. Architected SafeRoute, a commuter platform that combined route safety scoring, nearby parking discovery, reservation, and payment into a unified web and iOS experience.
2. Built a Node.js and TypeScript GraphQL gateway that composed route, parking, reservation, payment, and operator services into client-optimized APIs and subscriptions.
3. Developed a Go route-scoring service that ranked Google Maps route alternatives using deterministic safety heuristics based on incident density, time-of-day risk, and parking conditions.
4. Designed strongly consistent reservation workflows in Spring Boot and PostgreSQL with overlap checks and row-level locking to prevent double booking under concurrent traffic.
5. Implemented Redis-backed hot availability reads and short-lived reservation hold state to reduce search latency while preserving PostgreSQL as the source of truth.
6. Integrated Stripe payment intents and webhook-driven confirmation flows with idempotent processing to safely handle retries and duplicate events.
7. Added RabbitMQ-based expiration and notification pipelines with quorum queues, retry handling, and dead-letter protection for operational resilience.
8. Built an operator portal for lot metadata, pricing rules, and availability management with role-based access control and audit logging.
9. Containerized the platform with Docker, deployed it to Amazon EKS, and instrumented it with Prometheus and Grafana dashboards for latency, reliability, and queue health.
10. Wrote unit, integration, concurrency, end-to-end, and load tests covering route ranking, lot search, reservation correctness, payment confirmation, and expiration behavior.

---

# 27. Final instruction
Build this system exactly as specified above for the first production-quality version. Do not simplify by collapsing service boundaries unless you are doing a local MVP spike, and do not introduce alternate infrastructure in the main branch. This document is the canonical build path for SafeRoute V1.

