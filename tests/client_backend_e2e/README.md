> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# Client—Relay Backend E2E

This directory is the test asset entry point for clients talking to a real Go Relay backend. Tests are orchestrated by `scripts/bash/e2e/client_backend_e2e.sh`, which by default creates a temporary Compose project, temporary environment file, and temporary credentials on WSL/Linux, and removes containers, volumes, and temporary directories via `trap` on exit.

The temporary Compose environment generates independent random credentials for Relay MySQL/Redis, Analytics MySQL/Redis, and telemetry auth while keeping DSNs/URLs aligned with container passwords; production fail-fast checks therefore never allow the memory or mysql matrix to run with default passwords. Credentials exist only in the temporary directory and are removed when the script exits.

Tests never write to `relay/.env` and never store device private keys, enrollment tokens, or credentials in the repository. To reuse an external test deployment, set both `CLIENT_BACKEND_E2E_BASE_URL` and `RELAY_ENROLLMENT_TOKEN`; the script skips Compose startup while still executing Caddy routing, Dart bootstrap, and Rust control/data-plane checks.

Levels:

- `smoke`: daily fast check covering enrollment/refresh, dual-client v2 control plane, reservation data plane, ACK/close, and `/v2` Caddy routing.
- `strict`: short-TTL credential expiry → refresh → reconnect, restarting Caddy/Relay afterward to verify routing and health recovery. By default, isolated Compose also starts Relay MySQL/Redis, revokes the device through the Admin API, and asserts both connections close. Setting `CLIENT_BACKEND_E2E_STORAGE=mysql` selects the MySQL/Redis persistence path; Analytics MySQL/Redis remain under the `storage` profile. HTTPS/WSS is explicitly enabled by the release environment's trusted-CA matrix and never silently fakes a pass when dependencies are absent.

Storage profile example:

```sh
CLIENT_BACKEND_E2E_STORAGE=mysql bash scripts/bash/e2e/client_backend_e2e.sh strict
```

When reusing an external deployment, strict revocation scenarios also require both `CLIENT_BACKEND_E2E_ADMIN_USER` and `CLIENT_BACKEND_E2E_ADMIN_PASSWORD`; when only device tokens are provided, the script skips admin revocation and explicitly logs why.

For external HTTPS/WSS verification, also set `CLIENT_BACKEND_E2E_CA_FILE`. Rust bootstrap HTTP passes this CA file to curl; Dart and the control/data-plane SDK still require the CA to be installed in the WSL/Linux system trust store. Otherwise the script fails instead of skipping TLS verification. Local Compose defaults to HTTP loopback to avoid treating self-signed certificates as trusted release evidence.

Component contract tests and local Rust in-memory integration tests remain owned by their respective gates; this directory carries only cross-process real client—Go Relay tests. `AuthenticatedApiClient`'s legacy `/v1/peers`/`connect` methods have no Relay v2 endpoint and remain contract-tested as a future cleanup item.

The Rust E2E target stays ignored during ordinary `cargo test --workspace` runs so it does not fire without a temporary Compose environment; the unified entry point runs it explicitly with `--ignored`.

Post-deployment online verification does not use this directory's local Compose lifecycle; use the separate [`online-e2e`](../online_e2e/README.md) module, which requires an explicit target, admin credentials, and confirmation flag, and revokes only test devices carrying the current run prefix.
