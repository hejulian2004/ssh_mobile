> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# feature_developer

Feature package for Developer Log, Developer Panel, and diagnostics screens.

## Boundaries

- Depends solely on `DeveloperLogPort`, `DeveloperSettingsPort`, and `DeveloperDiagnosticsPort` — never importing App Shell, legacy `lib/services`, or another Feature's `src/`.
- The log database, SSH, RAG, MCP, monitoring, and platform memory reads stay owned by `AppRuntime` and its adapters; Developer reads redacted snapshots only and never controls those resources.
- `DeveloperDiagnosticsSnapshot` reports module init/activation states, SSH sessions and leases, the `NetworkRuntime` native handle, known database open states, and instrumented timer/subscription counts. It explicitly reflects owner-observable resources rather than enumerating uninstrumented timers/streams across isolates.
- `DeveloperPanelViewModel` exclusively owns route-level frame-timing callbacks and memory polling timers, removing listeners and cancelling timers on `dispose()`.
- Telemetry diagnostics actions distinguish replaying pending/synced records verbatim from explicitly retrying rejected records via a separate Port method.
- Callers may consume only `package:feature_developer/feature_developer.dart`.

## Lifecycle and Injection

App Shell creates and registers the three Port adapters. The log screen's ViewModel is Route-created; the floating panel creates its own ViewModel when enabled and disposes it when disabled or when the host tears down.

## Validation

```text
dart format --output=none --set-exit-if-changed lib test
dart analyze
flutter test
```

## Package contract

- Responsibility: Developer Log, Developer Panel, lifecycle diagnostic models, and presentation pages.
- Non-goals: creating or controlling logs, SSH, RAG, MCP, monitoring, databases, or platform memory resources.
- Public API: `package:feature_developer/feature_developer.dart`, including the three ports, snapshot models, ViewModels, and panel widgets.
- Dependencies: `app_core`, `app_ui`, Provider, and Flutter SDK.
- Database: owns no database; displays redacted open-state snapshots injected by `AppRuntime`.
- Lifecycle and resource owner: `AppRuntime` owns adapters; Route/Panel ViewModels own frame callbacks, listeners, memory polling timers, and controllers, released in `dispose()`.
- Test commands: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-pub`, `flutter test --no-pub`.
