> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# feature_mcp

Provides the local loopback MCP Streamable HTTP Server, tool exposure policy, execution-layer secondary approval queue, protocol self-test, and redacted activity log.

## Boundaries

- `McpModule` exclusively owns `mcp.db`, the activity repository, the approval queue, and the HTTP server.
- Tool execution, settings persistence, and logging are injected via `McpToolRuntimePort`, `McpSettingsPort`, and `McpLoggerPort`; the package never depends on the legacy AI service or shared business databases.
- `approval_required`, target binding, and fail-closed policies on `tools/call` live at the execution layer; the console page only displays and approves/rejects requests.
- Callers may consume only `package:feature_mcp/feature_mcp.dart`.
- Public entry exports pure MCP route metadata; App Shell aggregates descriptions and creates console state at Route Scope without placing widgets, ViewModels, or Module instances in Core.
- `McpSelfTestRunner` owns the `initialize → tools/list` protocol diagnostic and stable result persistence; the server controller injects only a short-lived HTTP transport without duplicating the self-test state machine.

## Lifecycle

`AppRuntime` registers, initializes, and activates `McpModule`; shutdown stops the server before releasing the Module and `mcp.db`. Routes create ViewModels via `McpFeatureScope` and release only their ViewModel on exit. `start/stop/checkPort/close` serialize; `close()` immediately invalidates old generations and waits for late binds and active HTTP listeners to close before closing the approval queue and database.

## Validation

```text
dart format --output=none --set-exit-if-changed lib test
dart analyze
flutter test --no-pub --exclude-tags native-loopback
```

`test/services/mcp/mcp_http_server_native_test.dart` is a real loopback HTTP integration test run in native Linux CI; WSL's Flutter tester excludes that tag. Production servers bind only to `localhost`/`127.0.0.1`.

## Package contract

- Responsibility: local MCP HTTP server, JSON-RPC, tool exposure/call policy, approval queue, activity records, and console UI.
- Non-goals: remote MCP, AI Tool Runtime implementation, shared business databases, or App Shell settings implementation.
- Public API: `package:feature_mcp/feature_mcp.dart`, including `McpModule`, ports, route metadata, and `McpFeatureScope`.
- Dependencies: `app_core`, `app_ui`, Drift, Provider, and Flutter SDK. On Android, `openMcpDatabaseExecutor` stays on the current isolate because `drift_flutter` spawns one worker isolate per database during cold start; filename and location remain unchanged, and other platforms use `drift_flutter`.
- Lifecycle and resource owner: Module owns the database, server, approval queue, and repository; Route Scope owns ViewModels; `AppRuntime` injects settings, logger, and AI Tool Runtime.
- Test commands: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-pub`, `flutter test --no-pub --exclude-tags native-loopback`; native Linux additionally runs `flutter test --tags native-loopback test/services/mcp/mcp_http_server_native_test.dart`.
