> Last updated: 2026-12-23

# SSH Mobile Control, Relay, and Admin Backend Services

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

This module hosts the standalone Go services for SSH Mobile (`cmd/`):

1. **Relay Backend** (`cmd/relay`, `internal/relay`):
   - Handles device bootstrap (V2 only: `POST /v2/devices/enroll`, `POST /v2/devices/refresh`).
   - Manages the long-lived protobuf V2 control plane (`GET /v2/control`) and reservation-scoped opaque data plane (`GET /v2/relay/{reservation_id}`).
   - Sole owner of device lifecycle, cryptographic credentials, presence, and durable MySQL/Redis storage.
   - Exposes authenticated internal management endpoints (`/internal/v2/*`) protected by `RELAY_INTERNAL_TOKEN`.

2. **Admin Backend** (`cmd/admin`, `internal/admin`):
   - Handles administrator authentication, session storage (in-memory by default; Redis-backed with SHA-256 token digests and fail-closed `503` behavior when `ADMIN_SESSION_REDIS_URL` is set), and rate limiting.
   - Serves the public Admin REST API (`/api/admin/v1/*`) consumed by the React console in `front/`.
   - Communicates with Relay via `RelayManagementClient` over private HTTP (`/internal/v2/*`).
   - Holds no Relay device database, live-state Redis, or device credential keys.
     When telemetry is enabled, this process uses the isolated Analytics MySQL
     store and optional Redis ingest buffer through `internal/telemetry`; those
     are not Relay state.

3. **Cloud Agent Services** (`cmd/agent-gateway`, `internal/agentgw`, `cmd/sandbox-orchestrator`, `internal/sandbox`):
   - Overlaid via `compose.agent.yaml` and Caddy `/v3/agent/*`. See [`apps/agent_sandbox_server/README.md`](../apps/agent_sandbox_server/README.md) for deployment and environment variables.
   - `cmd/relay-v2-descriptor-check` is a contract-verification utility, not a deployed service.

The React + Vite + TypeScript administration console is in `../front/` and is served as static assets by the `front` Compose service behind Caddy.

## Endpoints

### Relay Public Endpoints
- `GET /healthz` — Service liveness probe (returns 204 No Content).
- `POST /v2/devices/enroll` — Device enrollment with `protocol_version=2`.
- `POST /v2/devices/refresh` — Device credential refresh with Ed25519 signature proof over V2 transcript.
- `POST /v2/turn/credentials` — Device-authenticated, short-lived coturn REST credential; the shared secret remains server-only.
- `GET /v2/control` — Long-lived WebSocket control plane (`RelayFrame` protobuf).
- `GET /v2/relay/{reservation_id}` — Reservation-scoped WebSocket data plane (`RelayDataFrame` protobuf).

There is no `/v1/connect` route; only the V2 control and relay data routes are supported.

### Relay Internal Endpoints (`Authorization: Bearer <RELAY_INTERNAL_TOKEN>`)
- `GET /internal/v2/status` — Point-in-time runtime snapshot (goroutines, memory, active transfers, device count).
- `GET /internal/v2/devices` — List of enrolled devices with presence status.
- `POST /internal/v2/devices/{deviceId}/revoke` — Authoritative device revocation across storage and sockets.
- `GET /internal/v2/access/enrollment-token` — Active enrollment token.
- `POST /internal/v2/access/enrollment-token/rotate` — Rotates enrollment token (memory mode).
- `POST /internal/v2/telemetry/attest` — Attests an existing Relay device proof for Admin telemetry; returns no secret and writes no Analytics state.

### Admin Public Endpoints (`/api/admin/v1/*`)
- `GET /healthz` — Admin process liveness probe independent of Relay (returns 204 No Content).
- `POST /api/admin/v1/auth/login` — Administrator login (sets HttpOnly session cookie).
- `POST /api/admin/v1/auth/logout` — Administrator logout (clears session).
- `GET /api/admin/v1/auth/session` — Session authentication check.
- `GET /api/admin/v1/overview` — Relay status overview.
- `GET /api/admin/v1/devices` — Device listing and presence.
- `POST /api/admin/v1/devices/{deviceId}/revoke` — Revoke a device.
- `GET /api/admin/v1/access/enrollment-token` — View enrollment token.
- `POST /api/admin/v1/access/enrollment-token/rotate` — Rotate enrollment token (memory mode; returns 409 in `mysql` mode).
- `GET /api/admin/v1/agent/accounts`, `GET /api/admin/v1/agent/sandboxes`, `GET /api/admin/v1/agent/retention` — Inspect Cloud Agent accounts, sandboxes, and retention policy.
- `POST /api/admin/v1/agent/retention`, `POST /api/admin/v1/agent/accounts/{account}/{policy,stop,destroy}` — Manage Cloud Agent retention, egress policy, and sandbox lifecycle.
- `GET /api/admin/v1/telemetry/overview` — Telemetry overview metrics and error distribution.
  `businessOperationSuccessRate` counts Catalog-declared terminal business outcomes
  regardless of `recordType`; `coreOperationSuccessRate` is a deprecated compatibility alias.
  `eventsTrend` is Analytics-only and uses UTC hourly buckets for `""`/`1h`/`1d`/`24h`, and UTC daily buckets for
  other ranges (including `7d`/`30d`/`all`). A zero metric denominator means no data, not a 0% or 100% result.
- `GET /api/admin/v1/telemetry/events` — Filterable telemetry event explorer.
- `GET /api/admin/v1/telemetry/diagnostics` — Diagnostic feed always queried from authoritative MySQL (returns `"mysql"`; Redis is health-checked only and no longer stores unused diagnostic copies).
- `GET /api/admin/v1/telemetry/settings` — Read dynamic policy and retention settings.
- `PUT /api/admin/v1/telemetry/settings` — Update dynamic policy and retention settings.

### Telemetry Public Endpoints (`/api/v1/telemetry/*`)
- `POST /api/v1/telemetry/enroll` — Device proof-of-possession enrollment; returns a one-time telemetry secret and stores only its hash.
- `POST /api/v1/telemetry/enroll/rotate` — Explicit credential rotation bound to a fresh Relay proof.
- `POST /api/v1/telemetry/auth` — Client device authentication and short-lived token issuance.
- `GET /api/v1/telemetry/policy` — Fetch active dynamic upload policy.
- `POST /api/v1/telemetry/ingest` — Ingest batch events/diagnostics authenticated with `Authorization: Bearer <token>` (HMAC-signed token from `/auth`) bound to `X-Device-Id`, with durable idempotent receipts.

Telemetry ingest is bounded for the supported 2C4G deployment: request bodies
are limited to 1 MiB, batches to 100 records, and at most four database writer
operations run concurrently by default (the writer limit is clamped to 4–8).
Authenticated devices use bounded token-bucket admission with TTL cleanup; the
bucket key is the device identity bound by the verified bearer token, never a
body-supplied identity. A full writer gate or exhausted device bucket returns
`429 Too Many Requests` with a bounded integer `Retry-After` header and a
structured `INGEST_OVERLOADED` or `INGEST_RATE_LIMITED` error. Body and batch
limits return `413 Request Entity Too Large` before persistence. Optional
`TELEMETRY_MAX_*`, `TELEMETRY_RATE_LIMIT_*`, and
`TELEMETRY_RETRY_AFTER_SECONDS` variables tune these limits within their hard
bounds; see `.env.example`.

## Deployment

Deploy using the root Docker Compose file:

```sh
# Run from the repository root.
cp .env.example .env
# Replace every replace-with-* placeholder before starting the stack. Relay
# defaults to durable MySQL + Redis; keep RELAY_DATABASE_URL/RELAY_REDIS_URL in
# sync with the Relay storage credentials and keep RELAY_CREDENTIAL_KEY stable
# across restarts. TELEMETRY_MYSQL_DSN and TELEMETRY_REDIS_URL must use the same
# generated credentials as ANALYTICS_MYSQL_PASSWORD and ANALYTICS_REDIS_PASSWORD.
# Compose fails fast instead of selecting a predictable storage or secret default.

# Start services, durable Relay storage, and the Analytics storage profile.
docker compose --env-file .env --profile storage up -d --build
```

Compose requires the Relay storage inputs (`RELAY_DATABASE_URL`,
`RELAY_REDIS_URL`, `RELAY_REDIS_PASSWORD`, `MYSQL_ROOT_PASSWORD`, and
`MYSQL_PASSWORD`) as well as the six Analytics/Telemetry inputs
(`TELEMETRY_MYSQL_DSN`, `TELEMETRY_REDIS_URL`, `TELEMETRY_AUTH_SECRET`,
`ANALYTICS_MYSQL_PASSWORD`, `ANALYTICS_MYSQL_ROOT_PASSWORD`, and
`ANALYTICS_REDIS_PASSWORD`). In root `.env.example`, replace every
`replace-with-*` placeholder (including `RELAY_REDIS_PASSWORD`, at least 16
characters) before startup; `relay/.env.example` intentionally leaves Relay
runtime secrets (`RELAY_ENROLLMENT_TOKEN`, `RELAY_CREDENTIAL_KEY`,
`RELAY_INTERNAL_TOKEN`, `RELAY_REDIS_PASSWORD`) empty, enforced by
`TestEnvironmentExampleLeavesRuntimeSecretsUnset`. `admin-api` declares
`analytics-mysql` (`profiles: ["storage"]`) as a required dependency
(`analytics-redis` is started by the same profile without blocking `admin-api`
startup), so `--profile storage` is required when starting the full stack.
Optional Relay runtime variables include `RELAY_SERVER_HEARTBEAT_INTERVAL`
(default `20s`), `RELAY_SERVER_HEARTBEAT_MISSES` (default `2`),
`RELAY_TURN_URL`, `RELAY_TURN_SHARED_SECRET`, and `RELAY_TURN_CREDENTIAL_TTL`
(default `5m`). Optional `ADMIN_SESSION_REDIS_URL` enables Redis-backed Admin
sessions (empty keeps process-memory sessions). Cloud Agent variables
(`AGENT_*`, `ADMIN_AGENT_GATEWAY_URL`, `ORCHESTRATOR_*`, `SANDBOX_*`) are
documented in [`compose.agent.yaml`](../compose.agent.yaml) and
[`apps/agent_sandbox_server/README.md`](../apps/agent_sandbox_server/README.md).

## Local development diagnostics

Go backend services emit structured local development diagnostics through
`internal/diagnostics`, following the [local diagnostic contract](../docs/agent/runtime-diagnostics.md).
Development query/process tools stay outside runtime binaries.