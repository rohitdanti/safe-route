# Phase 1 Breakdown

This document breaks down Phase 1 into small, sequential steps with detailed instructions for what to do, why it matters, and how to verify each part before moving forward.

Phase 1 is the auth and app shell phase. The goal is not to build parking search, reservations, or payments yet. The goal is to have Google OAuth working end to end, SafeRoute JWTs issued and verified, the React web app scaffolded with protected routes, and the GraphQL gateway serving a real `me` query.

Treat Phase 1 as a sequence of small, verifiable tasks. Do them in order.

---

## Goal

By the end of Phase 1, you should have:

1. Auth-service with working database migrations and three routes
2. Google OAuth code exchange producing a SafeRoute RS256 JWT
3. Refresh token stored hashed in Postgres and rotatable
4. A JWKS endpoint so the gateway can verify tokens without calling auth-service at runtime
5. Apollo Server 4 in the GraphQL gateway with JWT middleware and a `me` resolver
6. An initial GraphQL schema with `User`, `me`, and `loginWithGoogle`
7. A React web app (Vite + TypeScript + Tailwind + Apollo + React Router) with all placeholder pages
8. Google OAuth login working in the browser and storing the access token in memory
9. The user's name visible in the nav bar when logged in
10. Auth-service added to Docker Compose
11. CI pipeline still green

---

## Step 1: Add auth-service dependencies

Before writing any logic, add the libraries auth-service needs.

Install runtime dependencies:

```
jose           — JWT signing and verification (RS256)
pg             — PostgreSQL client
node-pg-migrate — SQL-based migration runner
bcrypt         — refresh token hashing
uuid           — UUID generation
```

Install dev dependencies:

```
@types/pg
@types/bcrypt
@types/uuid
```

Do not add Prisma, TypeORM, or any ORM. Auth-service uses raw SQL via `pg`.

What this solves:

- locks in exact library choices aligned with the spec
- `jose` is the spec-mandated choice for JWT handling on Node services

Success check:

- `pnpm install` at the repo root succeeds with no resolution errors

---

## Step 2: Configure environment variables for auth-service

Auth-service needs these environment variables:

```
DATABASE_URL            — postgres connection string
GOOGLE_CLIENT_ID        — from Google Cloud Console
GOOGLE_CLIENT_SECRET    — from Google Cloud Console
ALLOWED_REDIRECT_URIS   — comma-separated list of valid redirect URIs
JWT_PRIVATE_KEY         — RS256 private key in PEM format (base64-encoded in env)
JWT_PUBLIC_KEY          — RS256 public key in PEM format (base64-encoded in env)
PORT                    — defaults to 4001
```

How to generate the RS256 key pair locally:

```bash
openssl genrsa -out private.pem 2048
openssl rsa -in private.pem -pubout -out public.pem
```

Then base64-encode each for storage in the env file:

```bash
base64 -i private.pem
base64 -i public.pem
```

Create `services/auth-service/.env` (already in `.gitignore`) with these values populated. Never commit real keys.

Create `services/auth-service/src/config.ts` that reads and validates every environment variable at startup. If a required variable is missing, throw with a clear message and exit.

What this solves:

- prevents the service from starting in a silently broken state
- centralizes all config in one place for future phases

Success check:

- starting auth-service with a missing env variable prints a clear error and exits with code 1
- starting with all variables present proceeds to the next startup step

---

## Step 3: Create the database migrations for auth-service

Auth-service uses `node-pg-migrate`. Create a `migrations/` folder in `services/auth-service/`.

Add a `migrate` script to auth-service `package.json`:

```json
"migrate": "node-pg-migrate up"
```

Add a `migrate:create` script for generating new migration files.

Migration 001 — `create_users`

```sql
CREATE TABLE users (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email       VARCHAR(255) UNIQUE NOT NULL,
  full_name   VARCHAR(255) NOT NULL,
  role        VARCHAR(32) NOT NULL DEFAULT 'commuter',
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_users_email ON users (email);
```

Migration 002 — `create_oauth_accounts`

```sql
CREATE TABLE oauth_accounts (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id           UUID NOT NULL REFERENCES users(id),
  provider          VARCHAR(32) NOT NULL,
  provider_user_id  VARCHAR(255) NOT NULL,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (provider, provider_user_id)
);

CREATE INDEX idx_oauth_accounts_provider ON oauth_accounts (provider, provider_user_id);
```

Migration 003 — `create_refresh_tokens`

```sql
CREATE TABLE refresh_tokens (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     UUID NOT NULL REFERENCES users(id),
  token_hash  VARCHAR(255) NOT NULL,
  expires_at  TIMESTAMPTZ NOT NULL,
  revoked_at  TIMESTAMPTZ NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_refresh_tokens_user_id ON refresh_tokens (user_id);
```

Column rules from spec:

- `email` must be lowercase — enforce this in application code, not just at the DB layer
- `role` default is `commuter`; valid values are `commuter`, `operator`, `admin`
- `token_hash` stores the bcrypt hash of the raw refresh token, never the raw token itself

What this solves:

- establishes the three tables Phase 1 auth depends on
- gives future phases a user identity to join against

Success check:

- `pnpm migrate` runs against local Postgres with no errors
- `\d users`, `\d oauth_accounts`, `\d refresh_tokens` in psql show the correct schema

---

## Step 4: Implement the auth-service database layer

Create `services/auth-service/src/db/` with:

- `pool.ts` — creates and exports a `pg.Pool` using `DATABASE_URL` from config
- `users.ts` — query helpers: `findUserByEmail`, `createUser`, `updateUserUpdatedAt`
- `oauthAccounts.ts` — query helpers: `findOAuthAccount`, `upsertOAuthAccount`
- `refreshTokens.ts` — query helpers: `createRefreshToken`, `findRefreshTokenByHash`, `revokeRefreshToken`

Keep functions small and focused. Each should accept typed parameters and return typed results. Use parameterized queries only — no string interpolation of user-supplied values.

What this solves:

- isolates all DB access behind a thin layer
- parameterized queries prevent SQL injection

Success check:

- TypeScript compiles without errors
- no string interpolation of user input in any SQL query

---

## Step 5: Implement `POST /v1/auth/google/callback`

This is the core auth-service route. It receives the OAuth code from the frontend and produces SafeRoute tokens.

Create `services/auth-service/src/routes/auth.ts`.

Full handler logic:

1. Parse request body: `{ code: string, redirectUri: string }`.
2. Validate `redirectUri` is in the `ALLOWED_REDIRECT_URIS` list. If not, return 400 immediately.
3. Exchange `code` for Google tokens:
   - POST to `https://oauth2.googleapis.com/token` with `code`, `redirect_uri`, `client_id`, `client_secret`, `grant_type: authorization_code`
   - Parse the response to get `id_token` and `access_token`
4. Fetch Google user profile from `https://www.googleapis.com/oauth2/v3/userinfo` using the Google access token.
   - Extract: `sub` (Google's user ID), `email`, `name`
5. Upsert user:
   - If a user with this email exists, update `updated_at`
   - If not, insert a new user with `role = 'commuter'`
6. Upsert oauth_account keyed on `(provider = 'google', provider_user_id = sub)`.
7. Issue SafeRoute access token:
   - Algorithm: RS256
   - Load private key from `JWT_PRIVATE_KEY` env var
   - Claims: `sub` (user.id), `email`, `role`, `jti` (UUID v4), `iss` (e.g. `saferoute-auth`), `iat`, `exp` (NOW + 15 minutes)
   - Sign using `jose`
8. Issue refresh token:
   - Generate a cryptographically random 32-byte string: `crypto.randomBytes(32).toString('hex')`
   - Hash it with bcrypt (rounds: 12)
   - Insert into `refresh_tokens` with `expires_at = NOW() + 30 days`
9. Return:
   ```json
   {
     "accessToken": "<jwt>",
     "refreshToken": "<raw token — sent to client once, never stored raw>",
     "user": { "id": "...", "email": "...", "fullName": "...", "role": "..." }
   }
   ```

Security rules:

- Never log the raw refresh token
- Never log the Google access token or id_token
- Always validate `redirectUri` before doing anything else
- Use `fetch` with explicit timeouts when calling Google endpoints

What this solves:

- the core login flow — users can now sign in and receive SafeRoute tokens

Success check:

- sending a real OAuth `code` returns a valid JWT and opaque refresh token
- JWT claims include `sub`, `email`, `role`, `jti`
- a row appears in `refresh_tokens` with a bcrypt hash, not a raw token

---

## Step 6: Implement `POST /v1/auth/refresh`

This endpoint lets the frontend renew an access token without forcing a re-login.

Handler logic:

1. Parse request body: `{ refreshToken: string }`.
2. Look up `refresh_tokens` rows for the user — you need to compare the raw token against stored hashes.
   - Because bcrypt compare requires the plaintext, you cannot query by hash directly. Instead:
     - Accept a `userId` claim from a lightweight lookup or require the client to pass the (non-sensitive) user ID alongside the refresh token.
     - Alternatively, store the first 8 characters of the raw token in a separate unindexed `token_prefix` column to narrow the lookup, then bcrypt compare against all rows with that prefix.
     - Simplest approach for Phase 1: require the client to pass `{ refreshToken }` and look up all unexpired, non-revoked tokens for the user (identified by decoding the expired access token's `sub` claim, or pass `userId` from the cookie). Pick the approach that fits your cookie shape.
3. Verify the found token: not expired (`expires_at > NOW()`), not revoked (`revoked_at IS NULL`).
4. Revoke the old token (set `revoked_at = NOW()`) — rotate the refresh token on every use.
5. Issue a new access token (same logic as Step 5).
6. Issue a new refresh token (same logic as Step 5).
7. Return same response shape as `/v1/auth/google/callback`.

What this solves:

- allows 15-minute access tokens without forcing re-login every 15 minutes

Success check:

- `POST /v1/auth/refresh` with a valid refresh token returns a new access token
- the old refresh token is marked revoked in the database
- a new refresh token row appears

---

## Step 7: Implement `GET /v1/auth/.well-known/jwks.json`

The GraphQL gateway needs to verify JWTs without calling auth-service on every request. This endpoint exposes the public key in standard JWKS format.

Handler logic:

1. Load `JWT_PUBLIC_KEY` from config.
2. Import the key using `jose`'s `importSPKI`.
3. Export it as a JWK using `jose`'s `exportJWK`.
4. Wrap in `{ keys: [...] }`.
5. Return with `Content-Type: application/json` and a `Cache-Control: public, max-age=3600` header.

What this solves:

- lets the gateway cache the public key locally and verify tokens without auth-service being in the request path

Success check:

- `curl http://localhost:4001/v1/auth/.well-known/jwks.json` returns a valid JWKS document
- the gateway can use the returned key to verify a JWT issued by auth-service

---

## Step 8: Wire auth routes into the app

Update `services/auth-service/src/app.ts`:

- Mount the auth router at `/v1/auth`
- Keep health router at `/internal`

Final route surface for auth-service:

```
GET  /internal/health
GET  /internal/ready
POST /v1/auth/google/callback
POST /v1/auth/refresh
GET  /v1/auth/.well-known/jwks.json
```

What this solves:

- confirms the service is fully wired before the gateway integration

Success check:

- `curl http://localhost:4001/v1/auth/.well-known/jwks.json` works
- `curl -X POST http://localhost:4001/v1/auth/google/callback` with missing body returns a structured 400

---

## Step 9: Write the GraphQL schema

Update `packages/graphql-schema/src/index.ts` (or add `schema.graphql` if your setup prefers SDL files) with the Phase 1 types.

The schema for Phase 1:

```graphql
type User {
  id: ID!
  email: String!
  fullName: String!
  role: String!
}

type AuthPayload {
  accessToken: String!
  user: User!
}

type Query {
  me: User!
}

type Mutation {
  loginWithGoogle(code: String!, redirectUri: String!): AuthPayload!
}
```

Rules:

- `me` requires a valid JWT in the `Authorization` header
- `loginWithGoogle` is the only unauthenticated mutation
- Do not add `refreshToken` as a field in `AuthPayload` — the refresh token goes to an HTTP-only cookie set by auth-service directly, not through the GraphQL response body

What this solves:

- defines the client contract for Phase 1

Success check:

- the schema compiles without errors
- the package builds cleanly in the workspace

---

## Step 10: Add Apollo Server 4 to the GraphQL gateway

Install dependencies in `services/graphql-gateway`:

```
@apollo/server
graphql
jose
node-fetch or undici (for calling auth-service)
@saferoute/graphql-schema (workspace dependency)
```

Update `services/graphql-gateway/src/app.ts`:

1. Create Apollo Server with the Phase 1 schema and resolvers.
2. Apply `expressMiddleware` from `@apollo/server/express4` to the Express app at `/graphql`.
3. Add CORS and body parsing before the Apollo middleware.

Create `services/graphql-gateway/src/context.ts`:

- Extract the `Authorization: Bearer <token>` header
- Verify the JWT using the auth-service public key (fetched from JWKS endpoint, then cached locally — do not call the JWKS endpoint on every request)
- Attach `{ user: { id, email, role } }` to the Apollo context if valid
- Attach `{ user: null }` if no token or invalid token — do not throw here
- Resolvers that require auth will throw themselves

Create `services/graphql-gateway/src/resolvers/`:

- `query/me.ts` — read `context.user`; if null, throw `GraphQLError` with `extensions.code = 'UNAUTHENTICATED'`; if present, return it
- `mutation/loginWithGoogle.ts` — forward `code` and `redirectUri` to auth-service `POST /v1/auth/google/callback`; return `{ accessToken, user }`

How JWKS caching should work:

- On first JWT verification, fetch the JWKS from `http://auth-service:4001/v1/auth/.well-known/jwks.json` (in Docker Compose) or `http://localhost:4001` locally
- Parse and store the key in memory with a timestamp
- Re-fetch if the cached key is older than 1 hour or if verification fails with a key-related error

What this solves:

- the gateway can now authenticate users and serve the `me` query
- the gateway never calls auth-service in the hot path for verified requests

Success check:

- `curl -X POST http://localhost:4000/graphql -H 'Content-Type: application/json' -d '{"query":"{ me { id email } }"}'` with a valid token returns user data
- the same request without a token returns `UNAUTHENTICATED`
- `loginWithGoogle` mutation correctly forwards to auth-service

---

## Step 11: Scaffold the React web app

Bootstrap from the repo root:

```bash
cd apps/web
pnpm create vite . --template react-ts
```

Then install:

```
tailwindcss
@tailwindcss/vite
@apollo/client
graphql
react-router
zod
```

Configure Tailwind in `vite.config.ts` using the Tailwind Vite plugin (Tailwind v4 style).

Configure Apollo Client in `apps/web/src/lib/apollo.ts`:

```ts
import { ApolloClient, InMemoryCache, createHttpLink } from '@apollo/client';

const httpLink = createHttpLink({
  uri: import.meta.env.VITE_GRAPHQL_URL ?? 'http://localhost:4000/graphql',
  credentials: 'include',  // needed for HTTP-only cookie to be sent with refresh requests
});

export const apolloClient = new ApolloClient({
  link: httpLink,
  cache: new InMemoryCache(),
});
```

Create `apps/web/.env.local` (gitignored) with:

```
VITE_GRAPHQL_URL=http://localhost:4000/graphql
VITE_GOOGLE_CLIENT_ID=<your Google client id>
VITE_GOOGLE_REDIRECT_URI=http://localhost:5173/auth/callback
```

What this solves:

- establishes the web app as a real package in the workspace

Success check:

- `pnpm dev` in `apps/web` starts the Vite dev server with no errors
- the app loads in the browser at `http://localhost:5173`

---

## Step 12: Set up React Router and page scaffolding

Create `apps/web/src/router.tsx` using React Router v7.

Required routes (placeholder pages with a title are sufficient now):

```
/                       — Landing page
/login                  — Login page
/auth/callback          — OAuth callback handler (not a rendered page, just a handler component)

/app                    — Protected layout (redirects to /login if no access token in memory)
/app/routes             — Route search page
/app/parking            — Parking results page
/app/checkout           — Checkout page
/app/reservation        — Active reservation page
/app/history            — Reservation history page
/app/notifications      — Notifications page
/app/profile            — Profile page

/operator               — Operator layout
/operator/lots          — Lot list page
```

Create `apps/web/src/context/auth.tsx`:

- Provides `{ accessToken, user, login, logout }` via React context
- `accessToken` lives in memory only (a `useRef` or state value — never localStorage)
- `login(accessToken, user)` stores both in memory
- `logout()` clears both and redirects to `/login`

Create `apps/web/src/components/ProtectedRoute.tsx`:

- Checks `accessToken` from auth context
- If null, redirects to `/login` with the original path in state for post-login redirect

Create `apps/web/src/components/OperatorRoute.tsx`:

- Checks `user.role === 'operator'`
- If not, redirects to `/app/routes`

What this solves:

- gives every future phase a fixed place to add pages
- establishes the auth guard pattern before any protected feature is built

Success check:

- navigating to `/app/routes` without being logged in redirects to `/login`
- navigating to `/login` when already logged in does not redirect back to itself

---

## Step 13: Build the login page and OAuth callback

### Login page (`apps/web/src/pages/Login.tsx`)

- Shows the SafeRoute logo/title and a "Sign in with Google" button
- The button constructs the Google OAuth authorization URL:
  ```
  https://accounts.google.com/o/oauth2/v2/auth
    ?client_id=VITE_GOOGLE_CLIENT_ID
    &redirect_uri=VITE_GOOGLE_REDIRECT_URI
    &response_type=code
    &scope=openid email profile
    &access_type=offline
    &prompt=consent
  ```
- On click, redirect the browser to that URL (`window.location.href = url`)

### OAuth callback handler (`apps/web/src/pages/AuthCallback.tsx`)

This component runs when Google redirects back with `?code=...`.

Logic:

1. Read `code` from `useSearchParams()`.
2. If no code, redirect to `/login`.
3. Call the `loginWithGoogle` mutation passing `code` and `VITE_GOOGLE_REDIRECT_URI`.
4. On success:
   - Call `login(accessToken, user)` from auth context to store in memory
   - Redirect to `/app/routes`
5. On error: show an error message and a "Try again" link to `/login`.

Show a loading spinner while the mutation is in flight.

What this solves:

- completes the full OAuth loop in the browser

Success check:

- clicking "Sign in with Google" opens the Google consent screen
- completing sign-in redirects to `/app/routes`
- the user's name is visible in the nav bar

---

## Step 14: Add the `me` query to the app shell nav bar

Create `apps/web/src/components/AppNav.tsx`:

- Fires the `me` query once on mount (or use Apollo's `useQuery` — it will be a cache hit after login)
- Displays the user's `fullName` in the top right
- Has a "Sign out" button that calls `logout()` from auth context

Mount `AppNav` in the `/app` protected layout component.

What this solves:

- confirms the full round-trip: login -> JWT stored in memory -> me query -> user data displayed

Success check:

- after login, the user's full name appears in the nav bar
- refreshing the page returns to `/login` (because access token is memory-only and not persisted)
- the "Sign out" button returns the user to `/login`

---

## Step 15: Add auth-service to Docker Compose

Update `infra/docker/docker-compose.yml` to add the `auth-service` container.

```yaml
auth-service:
  build:
    context: ../../services/auth-service
    dockerfile: Dockerfile
  container_name: saferoute-auth-service
  environment:
    PORT: 4001
    DATABASE_URL: postgres://${POSTGRES_USER}:${POSTGRES_PASSWORD}@postgres:5432/${POSTGRES_DB}
    GOOGLE_CLIENT_ID: ${GOOGLE_CLIENT_ID}
    GOOGLE_CLIENT_SECRET: ${GOOGLE_CLIENT_SECRET}
    ALLOWED_REDIRECT_URIS: ${ALLOWED_REDIRECT_URIS}
    JWT_PRIVATE_KEY: ${JWT_PRIVATE_KEY}
    JWT_PUBLIC_KEY: ${JWT_PUBLIC_KEY}
  ports:
    - "4001:4001"
  depends_on:
    postgres:
      condition: service_healthy
```

Create `services/auth-service/Dockerfile`:

```dockerfile
FROM node:22-alpine AS builder
WORKDIR /app
COPY package.json pnpm-lock.yaml* ./
RUN corepack enable && pnpm install --frozen-lockfile
COPY . .
RUN pnpm build

FROM node:22-alpine
WORKDIR /app
COPY --from=builder /app/dist ./dist
COPY --from=builder /app/node_modules ./node_modules
COPY --from=builder /app/package.json ./
EXPOSE 4001
CMD ["node", "dist/server.js"]
```

Add the new env vars to `.env.shared`:

```
GOOGLE_CLIENT_ID=
GOOGLE_CLIENT_SECRET=
ALLOWED_REDIRECT_URIS=http://localhost:5173/auth/callback
JWT_PRIVATE_KEY=
JWT_PUBLIC_KEY=
```

What this solves:

- auth-service can now start as part of `docker compose up`
- other containers can reach it at `http://auth-service:4001` on the Compose network

Success check:

- `docker compose up auth-service` starts without crash loops
- `curl http://localhost:4001/internal/health` returns 200
- `curl http://localhost:4001/v1/auth/.well-known/jwks.json` returns the JWKS document

---

## Step 16: Verify the full Phase 1 baseline

Run through every check before calling Phase 1 complete.

### Auth-service checks

```bash
# Health
curl http://localhost:4001/internal/health

# JWKS
curl http://localhost:4001/v1/auth/.well-known/jwks.json

# Refresh with invalid token returns 401
curl -X POST http://localhost:4001/v1/auth/refresh \
  -H 'Content-Type: application/json' \
  -d '{"refreshToken":"invalid"}'
```

### Gateway checks

```bash
# me without token returns UNAUTHENTICATED
curl -X POST http://localhost:4000/graphql \
  -H 'Content-Type: application/json' \
  -d '{"query":"{ me { id email } }"}'

# me with valid token returns user
curl -X POST http://localhost:4000/graphql \
  -H 'Content-Type: application/json' \
  -H 'Authorization: Bearer <your_token>' \
  -d '{"query":"{ me { id email fullName role } }"}'

# Invalid JWT returns UNAUTHENTICATED
curl -X POST http://localhost:4000/graphql \
  -H 'Content-Type: application/json' \
  -H 'Authorization: Bearer invalid.token.here' \
  -d '{"query":"{ me { id email } }"}'
```

### Browser checks

1. Open `http://localhost:5173`
2. Click "Sign in with Google" — you should reach Google's consent screen
3. Complete sign-in — you should land on `/app/routes` with your name in the nav bar
4. Hard refresh the page — you should be sent back to `/login`
5. Log in again, then click "Sign out" — you should return to `/login`

### Database checks

```sql
-- After one login:
SELECT * FROM users;
SELECT * FROM oauth_accounts;
SELECT * FROM refresh_tokens;

-- No raw tokens should exist in refresh_tokens.token_hash
-- The hash should start with $2b$ (bcrypt)
```

### CI check

```bash
pnpm install --frozen-lockfile
pnpm turbo run build
pnpm turbo run lint
```

All three must pass.

---

## Recommended Working Order

1. Add auth-service dependencies (Step 1)
2. Configure environment variables and config.ts (Step 2)
3. Write and run database migrations (Step 3)
4. Write the database layer (Step 4)
5. Implement `/v1/auth/google/callback` (Step 5)
6. Implement `/v1/auth/refresh` (Step 6)
7. Implement `/.well-known/jwks.json` (Step 7)
8. Wire routes into app.ts (Step 8)
9. Write the GraphQL schema (Step 9)
10. Add Apollo Server and JWT middleware to the gateway (Step 10)
11. Scaffold the React web app (Step 11)
12. Set up React Router and page scaffolding (Step 12)
13. Build the login page and OAuth callback (Step 13)
14. Add `me` query to the nav bar (Step 14)
15. Add auth-service to Docker Compose (Step 15)
16. Run full verification (Step 16)

---

## Mistakes To Avoid

1. Storing the raw refresh token anywhere — only the bcrypt hash goes to the database
2. Putting the access token in localStorage — memory only
3. Calling the JWKS endpoint on every GraphQL request — cache the key
4. Skipping `redirectUri` validation in the callback route — this is a required security control
5. Logging Google tokens or raw refresh tokens at any log level
6. Letting the gateway throw a 500 for missing auth — return `UNAUTHENTICATED` from the resolver
7. Adding the `refreshToken` to the GraphQL `AuthPayload` type — it goes in an HTTP-only cookie only

---

## Definition Of Done

Phase 1 is done when:

1. All three auth-service routes work: callback, refresh, and JWKS
2. Access tokens are RS256 JWTs with the correct claims
3. Refresh tokens are stored hashed in Postgres and rotate on every use
4. The gateway verifies JWTs and serves the `me` query
5. `loginWithGoogle` mutation forwards to auth-service and returns an access token
6. The React app scaffolds all required pages
7. Google OAuth login works end to end in the browser
8. The user's name appears in the nav bar after login
9. Accessing `/app` without a token redirects to `/login`
10. Auth-service is wired into Docker Compose
11. `pnpm build` and `pnpm lint` are green
