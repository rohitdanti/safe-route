# SafeRoute Project Summary

## Overview

SafeRoute is a commuter-focused platform that helps users:

- search for a destination
- compare multiple route options by ETA and safety
- find nearby parking lots near the destination
- reserve a parking spot for a time window
- pay for the reservation
- receive live reservation and lot availability updates

The project also includes an operator portal for parking lot owners to manage lot details, pricing rules, and availability.

---

## What the product is trying to do

This is not meant to be a full navigation app, rideshare app, or large smart-city platform. It is a focused product that combines safer route comparison with parking reservation in one system.

There are two main user groups:

### 1. Commuters
They can:
- sign in with Google
- search routes between origin and destination
- compare 2 to 3 route options
- understand a deterministic safety score and explanation
- view parking lots near the destination
- reserve and pay for a parking slot
- view active and past reservations

### 2. Operators
They can:
- manage one or more parking lots
- update lot metadata
- control pricing rules
- adjust live availability
- review metrics and occupancy-related data

---

## Chosen tech stack

### Frontend
- React
- TypeScript
- Tailwind CSS
- Apollo Client
- React Router
- Zod for validation

### Mobile
- SwiftUI for iOS
- commuter-only mobile experience in V1

### Public API
- GraphQL only
- Node.js + TypeScript GraphQL gateway

### Backend services
- Node.js + TypeScript for the GraphQL gateway and auth service
- Java 21 + Spring Boot + Hibernate for parking, reservation, payment, and operator services
- Go for route scoring
- Python 3.12 for the notification worker

### Data and infrastructure
- PostgreSQL as the source of truth
- PostGIS for geospatial parking search
- Redis for caching and ephemeral state
- RabbitMQ for background jobs and async events
- S3 for object storage
- Docker Compose for local development
- AWS EKS for production deployment
- Prometheus + Grafana for observability

### External integrations
- Google OAuth 2.0 for authentication
- Google Maps Routes API and Places API
- Stripe for payments

---

## How the system will work

### Architecture style
The system follows a gateway-plus-domain-services architecture:

- web app and iOS app talk only to the GraphQL gateway
- the gateway calls internal services over REST
- asynchronous workflows use RabbitMQ
- business data is stored in PostgreSQL
- Redis is used only for fast reads and short-lived state

### Route flow
1. User enters origin and destination.
2. Route service fetches alternatives from Google Maps.
3. Each route is scored using a rule-based safety formula.
4. The user sees ranked route options with ETA, safety score, and explanation.

### Parking flow
1. The system finds parking lots near the destination using PostGIS.
2. Live availability is read from Redis.
3. The user compares lot pricing, lighting score, and risk tag.

### Reservation flow
1. User creates a parking hold for a time window.
2. A 10-minute hold is created.
3. The reservation service prevents double booking using PostgreSQL row-level locking.
4. If payment is not completed in time, the hold expires automatically.

### Payment flow
1. A Stripe payment intent is created.
2. Stripe sends a webhook after payment success.
3. Payment service verifies the webhook.
4. Reservation service confirms the reservation only after verified payment success.
5. A QR code token is issued for the active reservation.

### Notification flow
- RabbitMQ publishes reservation and lot events.
- The Python notification worker sends email and in-app notifications.
- GraphQL subscriptions provide live updates to clients.

---

## Important implementation decisions

These are fixed in the specification and should not be changed for V1:

- GraphQL is the only client-facing API
- PostgreSQL is the authoritative database
- Redis is only for cache and temporary state
- RabbitMQ is the only messaging system
- Stripe is the only payment provider in V1
- Google OAuth is the only login method in V1
- route scoring must be deterministic and explainable
- reservations are lot-level, not spot-picking in the UI
- service boundaries should remain separate

---

## Planned implementation phases

The build plan is clearly broken into phases:

1. Foundation and monorepo setup
2. Authentication and web shell
3. Route search and safety scoring
4. Parking search with PostGIS and Redis caching
5. Reservation holds and concurrency-safe booking
6. Stripe payment integration and webhook confirmation
7. Notifications and live subscriptions
8. Operator portal
9. AWS deployment, observability, testing, and production hardening

---

## Overall understanding

SafeRoute is designed as a production-style distributed system with a strong focus on correctness, clear service ownership, and real-world engineering practices. It is ambitious for a hobby project, but the specification is detailed enough to build it step by step in a structured way.
