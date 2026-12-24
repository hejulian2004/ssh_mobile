> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# SSH Mobile Relay Admin & Observability Console

This directory contains the standalone React + Vite + TypeScript administration
console for SSH Mobile Relay and the Telemetry & Observability suite. It owns the browser UI only; the Go service in
`../relay/` owns authentication, device enrollment, optional Relay MySQL/Redis
state, Relay sessions, isolated Analytics telemetry storage, and the v2
control/data WebSocket protocol.

## Architecture and Governance

- Workspace constraints: [`AGENTS.md`](AGENTS.md)
- Complete UI architecture and Design System: [`../docs/architecture/FRONT_ADMIN_UI_ARCHITECTURE.md`](../docs/architecture/FRONT_ADMIN_UI_ARCHITECTURE.md)
- Memory reference: [`../memory_docs/front/overview.md`](../memory_docs/front/overview.md)
- UI baseline entry points:
  - Primitives: `src/components/ui.tsx`
  - Style rules: `src/styles.css`
  - Shell and navigation: `src/layout/app-shell.tsx`

## Directory Ownership

```text
diagnostics-plugin.ts # Vite dev-server local diagnostic endpoint plugin
src/
├── api/             # Typed API adapters (incl. cloud-agent.ts) and HTTP error normalization
├── app-copy.ts      # Shared shell/navigation copy
├── components/      # Generic cross-feature Admin UI primitives
├── diagnostics/     # Opt-in browser diagnostic reporting adapter
├── features/        # Feature pages and feature-scoped components
│   ├── access/      # Enrollment Token management and rotation
│   ├── auth/        # Administrator login gate
│   ├── cloud-agent/ # Cloud Agent accounts, sandboxes, egress policy, and retention
│   ├── devices/     # Device catalog, presence, and revocation
│   ├── overview/    # Relay runtime metrics and signal rail
│   └── telemetry/   # Observability dashboard, explorer, logs, and settings
├── generated/       # Generated telemetry catalog artifacts
├── hooks/           # TanStack Query hooks, query keys, and cache policies
├── layout/          # AppShell, persistent navigation, and session header
├── schemas/         # Zod runtime validation DTO contracts
├── style-tokens.css # Semantic CSS custom properties and typography/radius tokens
├── styles.css       # Shared layout and component styles
├── test/            # Vitest setup helpers
└── utils/           # Time, duration, and string formatters
tests/               # Feature and integration tests
```

## Development

```sh
cp .env.example .env
npm ci
npm run dev
```

Vite reads `FRONT_DEV_PORT`, `RELAY_DEV_API_ORIGIN`, and
`ADMIN_DEV_API_ORIGIN` (defaulting to `RELAY_DEV_API_ORIGIN`) from `.env`, then
proxies `/api/admin/v1` to `ADMIN_DEV_API_ORIGIN` and `/healthz` and `/v2` to
`RELAY_DEV_API_ORIGIN`. `/api/v1` is not proxied by Vite. Production
requests use relative paths through Caddy, so the browser keeps the
HttpOnly administrator session same-origin.

The browser API is versioned under `/api/admin/v1`. Overview and Devices use
separate response DTOs; the Overview endpoint is polled every 3 seconds,
while the device list refreshes every 15 seconds. Cloud Agent (`/cloud-agent`)
polls accounts and sandboxes every 15 seconds. The Telemetry Suite provides:
- Telemetry Overview (`/api/admin/v1/telemetry/overview`): polled every 5 seconds; ingest metrics, error counts, and
  receivedAt trends (UTC hourly for `""`/`1h`/`1d`/`24h`, UTC daily for other ranges including `7d`/`30d`/`all`). Business and
  error-free-session rates use explicit denominators; a zero denominator renders `No data`.
- Event Explorer (`/api/admin/v1/telemetry/events`): filterable event log with property viewer.
- Diagnostic Stream (`/api/admin/v1/telemetry/diagnostics`): polled every 5 seconds; the backend currently always queries authoritative MySQL (returning `"mysql"`).
- Policy & Retention Settings (`/api/admin/v1/telemetry/settings`): dynamic policy configuration and retention policies.

The legacy `/api/*` dashboard routes are intentionally not supported.

## Validation

```sh
npm run dev
npm run typecheck
npm run typecheck:tests
npm run lint
npm run test
npm run test:run
npm run test:coverage
npm run build
npm run preview
```

`npm run test:coverage` enforces the 90% Vitest coverage threshold configured in `vite.config.ts`.

From the repository root, run `bash scripts/bash/contracts/admin_api_contract.sh` to replay
responses emitted by the real Go administrator handlers through the production
Front request client and Zod schemas. The fixture is generated in a private
temporary directory for each run, redacts credentials, and is never committed.

The Docker image is built by `Dockerfile` and serves the Vite output through
Nginx. Do not store administrator sessions or Enrollment Tokens in browser
storage or URLs.

## Local development diagnostics

Front emits opt-in local development diagnostics through `src/diagnostics/`
paired with `diagnostics-plugin.ts` (enabled by `VITE_SSH_MOBILE_LOG_RUN_ID`),
following the [local diagnostic contract](../docs/agent/runtime-diagnostics.md).
Development query/process tools stay outside runtime bundles.