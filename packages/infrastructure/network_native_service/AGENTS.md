最新更新时间：2026-12-27

# network_native_service 维护约束

- Keep this package in the Infrastructure layer. Never depend on any `feature_*`
  package, App Shell, or telemetry implementation.
- Telemetry correlation enters only through the optional `NetworkTracePort`
  interface; callers without telemetry pass `null`.
- `KeyedNetworkIdentityService` requires explicit storage key names from the
  caller. Never hard-code another app's secure-storage keys inside this package.
- Run `flutter analyze --no-pub` and `flutter test --no-pub` after edits.
