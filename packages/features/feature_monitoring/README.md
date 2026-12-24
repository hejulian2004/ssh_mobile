> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# feature_monitoring

Real-time server monitoring Feature package, including Linux/Windows sample parsing, health scoring, alerts, port/process/service queries, and monitoring tool adapters.

## Boundaries

- `lib/src/domain`: monitoring models, parsers, and App/SSH ports;
- `lib/src/application`: monitoring service, Module, ViewModel, and tool adapters;
- Read-only SSH commands pass through the port wrapped in `MonitoringSshCommand` carrying command, timeout, unknown host-key callback, and low priority, with connection ID and approval target snapshot as separate parameters. App adapters reject non-`low` priorities.
- `MonitoringService` orchestrates selection, timers, low-priority SSH probes, and platform routing; internal `MonitoringSampleStore` owns the bounded history/health view, and `MonitoringAlertEvaluator` owns thresholds, 5-minute deduplication, and alert caps;
- Every explicit start freezes the chosen connection's `SshTargetBinding` and creates a new run epoch; after stop, restart, or removal, late successes, errors, retries, and cleanups from prior epochs must not mutate the active epoch;
- Creates no `monitoring.db`; live samples remain solely in an in-memory window;
- Depends on no unified storage facade, `SshService`, `AppSettings`, or other Feature implementations.

App Shell adapts SSH, connection catalog, logging, and background services to public ports. Legacy `performance_monitor_service.dart` and `lib/features/performance/` have been removed; `apps/ssh_mobile_full/lib/services/server_status_probe.dart` keeps only compatibility exports for public probe types.

## Package contract

- Responsibility: real-time sampling, parsing, health scoring, alerts, port/process/service queries, and monitoring ports.
- Non-goals: persistent monitoring database, SSH/connection-catalog implementations, global timers, or other Feature logic.
- Public API: `package:feature_monitoring/feature_monitoring.dart`.
- Dependencies: `app_core`, `connection_core`, `ssh_core`, and Flutter SDK; shared UI is supplied by App Shell or callers without introducing `app_ui`.
- Database: owns no `monitoring.db`; historical samples stay in a bounded in-memory window.
- Lifecycle and resource owner: `AppRuntime` owns `MonitoringModule`; Module/Service own sampling timers and subscriptions; Sample Store/Alert Evaluator own memory state only. Module stops and releases runtime resources on deactivate/dispose.
- Test commands: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-pub`, `flutter test --no-pub`.
