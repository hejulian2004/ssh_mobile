> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# app_core

`app_core` provides the minimal shared application-level contracts:

- `OperationCancellation` is created by the initiator of an async operation. `run` propagates the cancellation signal in its own Zone and returns `null` when potentially cancelled (`isCancelled`). Lower layers register `onCancel` only for resources owned by that operation, clearing cleanup bindings on normal completion.
- Lifecycle: `Disposable`, `Activatable`, `DisposableBag`;
- Modules: `AppModule`, `ModuleDescriptor`, `ModuleRegistry`;
- Logging: `AppLogger`, `ScopedLogger`, `AppLoggerImpl`, `LogRecord`, `LogLevel`, bounded `LogBuffer`, and disposable `LogSink`;
- Capabilities: typed `CapabilityRegistry` for registration and lookup.
- Telemetry: `TelemetryEvents`, `TelemetryErrorCodes`, and typed `TelemetryClient.record(event: ...)` generated from `contracts/telemetry/*.yaml`. `TelemetryTransport.authenticateDevice` honors the server-returned `expiresIn`, completing one-time enrollment through the App-injected Relay identity provider when no local telemetry secret exists. `TelemetryLogSink` forwards only explicitly allowlisted structured error/critical records, and `TelemetryRedactor` applies schema allowlisting and fail-closed redaction before local persistence. `TelemetryClient` owns periodic flush, retry, and policy-refresh timers, accepting injected `TelemetryTimerFactory`, clock, and random for deterministic tests without wall-clock waits. After durable inserts it maintains bounded capacity at a controlled cadence; `replayAllLocalRecords()` replays only pending/synced, while `retryRejectedRecords()` handles rejected records separately without re-queueing transient failures into automatic pending retries. Duplicate `eventId` explicitly fails durable insert. Storage health snapshots expose oldest pending/rejected ages and `overflowCount`. Recording starts disabled until the App Shell confirms valid Relay enrollment via `setTelemetryEnabled`.

This package has zero dependency on Flutter UI, SSH, Drift, or any Feature. It defines boundaries and lightweight mechanisms only; concrete platform logging implementations are injected by `AppRuntime` or the App layer. `LogBuffer` retains the latest 2000 records by default; `AppLoggerImpl.dispose()` closes its sinks without owning `ScopedLogger` release. `ModuleRegistry` stores static descriptors only and never caches heavy module runtimes.

## Validation

```bash
dart analyze .
flutter test
```

## Package contract

- Responsibility: shared lifecycle, module, logging, and capability contracts plus lightweight implementations.
- Non-goals: Flutter UI, SSH, networking, databases, platform adapters, or Feature business logic.
- Public API: `package:app_core/app_core.dart`.
- Dependencies: Dart SDK only in production; `flutter_test` and lint tools for tests.
- Database: owns no database and stores no business data.
- Lifecycle and resource owner: `Registry`/`Capability` own no runtime resources; creators call `dispose/close/cancel/release`, and `AppRuntime` owns the App Scope Logger.
- Test commands: `dart analyze .`, `flutter test`.
