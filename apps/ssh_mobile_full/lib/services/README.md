> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# App Shell Services Classification

`lib/services/` is no longer the destination for new business Feature implementations. After Step 24, the files retained here are strictly App Scope infrastructure, App adapters, or compatibility bridges still used by legacy App call sites; new business code belongs behind the public entry points of `packages/features/`, `packages/core/`, or `packages/infrastructure/`.

Per-module reference baselines, gate status, retained App Shell adapters, and removal conditions for compatibility entry points are recorded in [`docs/architecture/COMPATIBILITY_MIGRATION_INVENTORY.md`](../../../../docs/architecture/COMPATIBILITY_MIGRATION_INVENTORY.md). Legacy Feature/business entry points for Connection, Terminal, SFTP, Monitoring, System Admin, LAN Share, Playbook, RAG, and Network have reached zero references; the remaining files are explicitly registered App Scope backends or adapter boundaries.

## Categories and Owners

- App Scope infrastructure: `app_bootstrap_coordinator.dart`, `app_settings.dart` and `app_strings.dart`, `background_service.dart`, `conditional_app_lifecycle_coordinator.dart`, `display_mode_service.dart`, `native_memory_service.dart`, `shortcut_command_service.dart`, plus `app_log_*`, `app_log_database/**`, and `telemetry/**`. Owned and released by `AppRuntime` or the App Shell; `AppLogDatabase` is the isolated `app_logs` diagnostic database. `AppCrashTelemetryBridge` owns only process-level error-handler wrapping, and `TelemetryLogSink` independently borrows `TelemetryClient`; both flush asynchronously after durable local SQLite writes without altering `AppLogDatabase` ownership. `AppLogService.databaseOpen` and `activeTimerCount` are read-only lifecycle diagnostics.
- App capability adapters: `ai_storage_adapter.dart` and `ai_storage/**`, `client_system_tool_service.dart`, `client_health_advisor.dart`, `server_catalog_service.dart`, `server_diagnostics_service.dart`, `connection_target_binding.dart`, `remote_target_scope.dart`, `remote_command_decoder.dart`, `terminal_session_metadata_store.dart`, `sftp_backend_adapters.dart`, `sftp_io_backend_adapters.dart`, and `network_sdk_adapters.dart`. They adapt App-owned repositories, secure storage, SSH, or logging into Feature Ports without owning Feature databases.
- Retained protocol/infrastructure backends: `ssh_service.dart` and `ssh/**`, `sftp_service.dart` and `sftp/**`, `sftp_path_history_store.dart`, `server_diagnostics_service.dart`, `server_status_probe.dart`, `terminal_history_service*.dart`, plus the registered Network Protocol V2 codec/service/identity files in `network/**`. They are not Feature UI or business owners and may be consumed only by App Shell adapters and composition tests; legacy business facades for Playbook, RAG, Monitoring, System Admin, LAN Share, and Network Relay have been removed. Session, lease, pool-idle timer, and background-subscription counts on `SshService` are read-only diagnostics.
- Legacy protocol adaptation: `network/**`. LAN Feature owns its implementation and Module; `network/**` hosts only the App Scope Network Protocol V2 call surface. `network_service.dart` keeps only the `NetworkService` compatibility entry point and composition root, while command coordination, event routing, runtime lifecycle, peer, relay, route projection, and transfer are split across adjacent `network_service_*` parts. `network_transport` owns the Runtime/Handle facade without duplicating TCP/UDP/QUIC/WebShare protocols.
- SSH foreground/background paths share an attempt owner and per-session generation outside the session registry: failed or superseded sockets, clients, shells, and runtimes release in reverse order. App Scope shutdown awaits connect, reconnect, background event subscriptions, the Session Pool, and the native stream connector so late callbacks cannot re-register resources.
- `BackgroundServiceLifecycle` serializes foreground-service start/stop and power-lock ownership: if native `startService` returns `false` or throws, acquired locks release immediately; `stop` continues releasing remaining resources even if ACK, subscription, or another step fails.
- Internal split files: files referenced via `part of` or conditional exports are not standalone services and must be maintained with their owning library rather than deleted as "unreferenced".

## Step 24 Cleanup Results

The following three legacy Feature export entry points had zero references across production code and tests and have been deleted:

- `agent_model_profile.dart`
- `llm_provider/llm_api_format.dart`
- `multi_agent_coordinator.dart`

`tool_secret_policy.dart` is still imported via relative path by legacy App services, so it stays as a compatibility export from `feature_ai`; it does not own the security policy implementation.

Subsequent changes must pass the corresponding public Contract/Capability and compatibility-inventory guards; do not restore deleted Feature facades or introduce `packages/core/common_services/`.
