> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# ssh_mobile_ssh

The SSH-only app is a Flutter app that composes only direct TCP SSH. It wires `app_core`, `app_ui`, `connection_core`, `ssh_core`, `feature_connection`, and `feature_terminal`, opening raw TCP sessions via `SshClientFactory`. It creates no `NetworkRuntime` and does not depend on network transport, LAN Share, SFTP, AI, RAG, MCP, or WebView.

`ssh_mobile_full` remains the full composition root and does not borrow implementations from this app.

## Lifecycle

- `SshOnlyAppRuntime` owns the Connection database, credential repository, direct TCP SSH manager, and logger;
- `SshOnlyAppState` is an awaitable, idempotent widget owner; teardown unmounts the page before releasing in order: ViewModel → Terminal Module → SSH → Database → Port → Logger;
- `TerminalModule` exclusively owns `terminal.db`; Connection records live in `connection_core`'s database, and passwords/private keys go only into secure storage;
- Unknown host keys require interactive page confirmation and fail closed when no callback is provided;
- Connections configured with a jump host fail before opening a socket because this app has no jump-host forwarding.

## Validation

```bash
flutter pub deps
flutter analyze
flutter test
```

`flutter pub deps` output must not include `network_transport`, `network_sdk`, `ssh_mobile_network_native`, `feature_lan_share`, `feature_sftp`, or `feature_ai`.

## Coverage Exclusions

The entry points below contain no independent business branches and are not executed by widget tests because they open platform databases, secure storage, or call `runApp`. Exclusions cover only process entry points, never connection, terminal, or host-key behavior.

- `lib/main.dart`: two-line delegation to `SshAppBootstrap.run`, marked with `coverage:ignore` like the Full App entry point.
- `lib/app/ssh_app_bootstrap.dart`: binds `WidgetsFlutterBinding`, calls `SshOnlyAppRuntime.create()`, and runs `runApp`. The Zone logs uncaught errors only when a runtime already exists.
- `SshOnlyAppRuntime.create()`: opens the platform Connection database and Flutter secure storage. `forTesting` covers teardown order and continuation after individual cleanup failures.

## Package contract

- Responsibility: direct TCP SSH connection editing and terminal sessions.
- Non-goals: network transport runtime, LAN, SFTP, monitoring, AI, or the Full App's background SSH service.
- Public API: `SshOnlyAppRuntime`, `SshOnlyTerminalCapability`, and app entry point.
- Dependencies: `app_core`, `app_diagnostics`, `app_ui`, `connection_core`, `ssh_core`, `feature_connection`, `feature_terminal`, `dartssh2`, and Flutter SDK.
- Database: `TerminalModule` owns `terminal.db`; `connection_core` owns the Connection database.
- Lifecycle and resource owner: Runtime owns App Scope; Module owns the terminal database; Route Scope owns page resources. Individual cleanup failures never skip remaining owners.
- Test commands: `flutter pub deps`, `flutter analyze`, `flutter test`.

## Local development diagnostics

Runtime output and agent queries follow the [local diagnostic contract](../../docs/agent/runtime-diagnostics.md).
App composition roots inject `app_diagnostics` through public Core logging contracts; Feature dependencies remain unchanged. Development tools own launched processes and file queries, and are never imported by runtime packages.
