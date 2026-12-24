> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# feature_terminal

Opening a new window from the terminal page or window list can be cancelled mid-connect without switching windows or disrupting existing sessions.

Standalone Feature package for the Terminal Pilot.

## Boundaries

- `lib/src/domain`: terminal models, repositories, and App/Infrastructure ports;
- `lib/src/data`: Terminal-exclusive Drift `terminal.db`;
- `lib/src/application`: Module and route-level ViewModels;
- `lib/src/presentation`: terminal screens and dedicated widgets reading only this package's ViewModels and `app_ui` (never importing `ssh_core`).

`TerminalFeatureScope` is the Feature-owned Provider composition boundary. App Shell injects App Scope `SshSessionManager`, Terminal ports, and history repositories; the Scope owns none of them and never closes App or Module owners. The Terminal-only app reuses this public scope without depending directly on Provider wiring.

Terminal never depends directly on unified storage facades, `AppSettings`, `SshService`, or other Features; App provides compatibility adapters via public ports. Legacy App paths keep export bridges during migration. `feature_terminal.dart` exposes pure route metadata while pages and ViewModels stay Route-scoped.

Terminal metadata lives in `TerminalModule`'s exclusive `terminal.db`; encrypted raw output history also lives in this package using App Shell-injected data-protection and logging ports. App composition keeps only an explicit terminal-metadata compatibility adapter rather than dual-writing via a unified storage facade.

Live output during history load and render backpressure queues both use tail-retaining UTF-16-safe bounded buffers so even oversized events cannot exceed 200,000 characters. Legacy plaintext history streams encrypted in 32 KiB char chunks to a same-filesystem temp file and atomically replaces the original only after flush completes.

## Lifecycle

`TerminalModule` opens and closes `terminal.db`. Route Scope owns page ViewModels, controllers, subscriptions, and timers without closing the App Scope SSH Manager.

Module init and teardown serialize by generation; once teardown starts, late initializers close their local database without republishing repositories, restoring active state, or reviving a disposed Module.

## Package contract

- Responsibility: terminal UI, interactive ViewModels, history repository, `terminal.db`, and Feature scope.
- Non-goals: creating/closing App Scope SSH Manager, unified storage facades, or other Feature implementations.
- Public API: `package:feature_terminal/feature_terminal.dart`, including `TerminalFeatureScope` and route metadata.
- Dependencies: `app_core`, `app_ui`, `ssh_core`, Drift, Provider, xterm, and direct terminal UI plugins.
- Database: `TerminalModule` owns `terminal.db`; raw output history follows the injected protection port.
- Lifecycle and resource owner: Module owns DB/repository; Route Scope owns ViewModels, controllers, timers, and subscriptions; `AppRuntime` owns SSH Manager.
- Test commands: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-pub`, `flutter test --no-pub`.
