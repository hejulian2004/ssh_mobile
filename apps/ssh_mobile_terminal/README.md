> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# ssh_mobile_terminal

The Terminal-only app is a minimal Flutter app used to validate modular build pruning. It declares and wires only `app_core`, `app_ui`, `connection_core`, `network_transport`, `ssh_core`, and `feature_terminal`, excluding Full App dependencies for AI, RAG, MCP, WebView, LAN Share, and SFTP.

## Lifecycle

- `TerminalAppRuntime` owns Connection, Network, SSH, and Logger App Scope resources;
- `TerminalOnlyAppState` is an awaitable, idempotent widget owner; teardown unmounts the Feature borrower before awaiting the Runtime barrier, and synchronous widget teardown triggers the same release future;
- `TerminalModule` exclusively owns `terminal.db`, released by the Runtime on exit;
- `TerminalFeatureScope` injects only public ports and owns no App Scope resources;
- Unselected Features create no database, initialize no SDK, and register no routes.

This app is a dependency-pruning and lifecycle validation slice. Real SSH connectivity stays owned by the Full App shell; the Terminal-only slice uses a safe empty capability showing a disconnected state rather than duplicating a second SSH owner.

## Validation

```bash
flutter pub deps
flutter analyze
flutter test
```

`flutter pub deps` output must not include `feature_ai`, `feature_rag`, `feature_mcp`, `feature_webview`, `feature_lan_share`, or `feature_sftp`.

## Package contract

- Responsibility: validate dependency pruning and lifecycle composition for a minimal Terminal app shell.
- Non-goals: Full App business logic, real SSH compatibility implementation, or initialization of unselected Features.
- Public API: `TerminalAppRuntime`, `TerminalFeatureScope`, and app bootstrap entry point.
- Dependencies: `app_core`, `app_diagnostics`, `app_ui`, `connection_core`, `network_transport`, `ssh_core`, `feature_terminal`, and Flutter SDK. The Connection editor Feature is excluded; connection data is injected through `connection_core`'s public contract.
- Database: only `TerminalModule` owns `terminal.db`.
- Lifecycle and resource owner: Runtime owns App Scope; Module owns the database; Route Scope owns ViewModels and page resources. Individual cleanup failures still release remaining owners before rethrowing the first error.
- Test commands: `flutter pub deps`, `flutter analyze`, `flutter test`.

## Local development diagnostics

Runtime output and agent queries follow the [local diagnostic contract](../../docs/agent/runtime-diagnostics.md).
App composition roots inject `app_diagnostics` through public Core logging contracts; Feature dependencies remain unchanged. Development tools own launched processes and file queries, and are never imported by runtime packages.
