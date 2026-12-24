> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# online-e2e

`online-e2e` is the post-deployment online integration test suite targeting a live `Caddy → Relay/Admin → Analytics` stack. It never starts local Compose and is never invoked automatically by daily `full_test.sh` or `.github/workflows/flutter.yml`.

## Coverage Scope

- Caddy: Front root page, Relay `/healthz`, V2/Telemetry/Admin routes, public blocking of legacy `/v1` and `/internal`, and unauthenticated JSON failure boundaries.
- Relay Bootstrap: malformed requests, invalid token, wrong protocol version, successful enrollment, duplicate-identity public-key conflict, same-key re-enrollment, successful refresh, bad refresh signature, expired proof, nonce replay, and unknown device.
- Admin: anonymous session, protected routes, malformed/wrong/valid login, HttpOnly/Secure session cookie, overview, devices, enrollment-token query, Origin and Content-Type protections, unknown-device revoke, valid revoke, repeated revoke, and logout.
- Telemetry: policy, unregistered/bad proof, proof-bound enroll, duplicate enroll, explicit rotate, old/new secret, invalid bearer, device binding, empty batch, accepted/rejected/duplicate ACK, identity mismatch, body/batch limits, and overview/events/diagnostics/settings queries.
- Real clients: delegates to the existing Rust/Dart live E2E suites covering dual control planes, discovery/resolve, connectivity offer/answer, Realtime signal, reservation, wrong role, opaque data, ACK, close propagation, and Admin revocation of active control/data sockets.

Irreversible or user-disrupting operations (such as rotating a production enrollment token, triggering login lockouts, or restarting live Relay) are skipped by default and covered by Relay/Admin unit and contract tests. Online `online-e2e` performs only disposable test-device revocation and necessary Telemetry writes.

## Running on Linux/WSL

Explicit confirmation is required because temporary devices and Telemetry rows prefixed with `online-e2e-<run-id>-` are created:

```bash
ONLINE_E2E_CONFIRM=RUN \
ONLINE_E2E_BASE_URL=https://relay.example.com \
RELAY_ENROLLMENT_TOKEN='read-from-deployment-secret' \
ONLINE_E2E_ADMIN_USER='admin-username' \
ONLINE_E2E_ADMIN_PASSWORD='read-from-deployment-secret' \
bash scripts/bash/e2e/online_e2e.sh full
```

Optional `ONLINE_E2E_RUN_ID` accepts only ASCII letters, digits, `_`, and `-`, up to 24 characters so prefixed Telemetry `eventId` values stay within the 64-byte contract.

For self-signed test environments, additionally set `ONLINE_E2E_CA_FILE` for Go/Rust HTTP clients; Dart bootstrap still requires the certificate to be trusted by the OS. Set `ONLINE_E2E_ALLOW_LOCAL=1` only for explicitly isolated loopback deployments. At the end of a run, the script revokes the run's devices via the Admin API; Telemetry events remain as audit evidence filterable by run prefix on the Events page.

## Windows and Android

Native Windows PowerShell 7 uses the paired entry point:

```powershell
$env:ONLINE_E2E_CONFIRM = 'RUN'
$env:ONLINE_E2E_BASE_URL = 'https://relay.example.com'
$env:RELAY_ENROLLMENT_TOKEN = 'read-from-deployment-secret'
$env:ONLINE_E2E_ADMIN_USER = 'admin-username'
$env:ONLINE_E2E_ADMIN_PASSWORD = 'read-from-deployment-secret'
pwsh .\scripts\powershell\e2e\online_e2e.ps1 full
```

Windows commands must run in an independent `E:\coding\ssh_mobile` checkout; sync with WSL only via Git rather than copying or sharing files. If triggering Windows tests from WSL, invoke native `pwsh.exe` over interop and point scripts, temp directories, Flutter/Dart, Rust/MSVC, Android/Gradle, Cargo/Pub caches, and build outputs exclusively at Windows-side paths.

This entry point exercises real Dart/Rust client logic on the Windows host. Extending the same scenarios into Windows release-package or Android APK UI/device tests requires an available Windows runner or Android emulator/ADB driven against the packaged app. `relay_bootstrap_e2e_test.dart` is a Dart integration slice and does not install an APK or drive UI, so missing devices must be reported as an environment gap rather than a synthetic pass.
