> Last updated: 2026-12-24

# Backend Overview

`relay/` is a Git submodule (`hejulian2004/ssh_mobile_relay`) hosting the
standalone Go backend services deployed by root Compose
(`compose.yaml` and optional `compose.agent.yaml`; Go `-race` tests, 90%
coverage, and Docker builds run in that repository, while `ssh_mobile` verifies
vendor parity and cross-repo contracts/E2E):

- Relay (`cmd/relay`, `internal/relay`): V2 enrollment/refresh, `/v2/control`,
  `/v2/relay/*`, `POST /v2/turn/credentials`, device lifecycle/credentials/presence,
  durable MySQL/Redis state, and authenticated `/internal/v2/*` management.
- Admin (`cmd/admin`, `internal/admin`): administrator auth, optional Redis
  session store via `ADMIN_SESSION_REDIS_URL` (default single-replica
  in-memory; fail-closed when configured), rate limit, `/healthz`,
  `/api/admin/v1/*` (including Cloud Agent management routes under
  `/api/admin/v1/agent/*`); calls Relay through `RelayManagementClient` over
  `/internal/v2/*` and does not own Relay device/live-state DB or signing keys.
- Telemetry (`internal/telemetry`) is a logical module inside Admin, not a third
  service. It owns device enrollment/auth/ingestion/policy (`/api/v1/telemetry/*`),
  admin overview/events/diagnostics/settings (`/api/admin/v1/telemetry/*`),
  isolated Analytics MySQL (authoritative for diagnostics reads), optional Redis
  write-side ingest buffer/health ping, and permanent ingest receipts.
- Cloud Agent services: extracted to the `cloud_agent/` Git submodule
  (`hejulian2004/ssh_mobile_cloud_agent`: `cmd/agent-gateway`,
  `cmd/sandbox-orchestrator`, `internal/agentgw`, `internal/sandbox`, and
  `agent_sandbox_server/`), overlaid via `compose.agent.yaml`,
  `deploy/compute-node/compose.yaml`, and Caddy `/v3/agent/*`. Admin keeps only
  the `internal/admin/agent.go` HTTP reverse proxy (`ADMIN_AGENT_GATEWAY_URL`).
  `cmd/relay-v2-descriptor-check` is a contract-verification utility. Local Go
  diagnostics use `internal/diagnostics`.

Canonical operations/API: [Relay README](../../relay/README.md),
[Compose](../../compose.yaml), [Caddy](../../Caddyfile), [current state](current-state.md),
[telemetry design](../../docs/数据埋点架构.md), [ADR-033](../../docs/adr/ADR-033-telemetry-data-tracking-architecture.md),
[Bootstrap V2 contract](../../protocol/RELAY_BOOTSTRAP_V2_CONTRACT.md), and
[Relay V2 wire contract](../../protocol/RELAY_V2_CONTRACT.md).
