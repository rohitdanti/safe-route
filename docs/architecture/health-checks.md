# Health Checks

This document defines the Phase 0 health-check contract that every runnable service in SafeRoute follows.

## Endpoints

Every HTTP service must expose both of these endpoints:

- `GET /internal/health`
- `GET /internal/ready`

## Meaning

- `health` means the process is alive and able to answer requests.
- `ready` means the service is ready to accept traffic.

In Phase 0, both endpoints may return success even if downstream dependencies are not wired yet. That is intentional for initial scaffolding.

## Response Shape

Every service should return the same JSON structure:

```json
{
  "status": "ok",
  "service": "service-name"
}
```

## Current Coverage

The following services already implement the contract:

- `graphql-gateway`
- `auth-service`
- `parking-service`
- `reservation-service`
- `payment-service`
- `operator-service`
- `route-service`

The notification worker does not expose HTTP health endpoints because it is not an HTTP service.