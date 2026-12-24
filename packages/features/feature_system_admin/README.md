> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# feature_system_admin

System Administration UI, Route ViewModel, management-command coordination, and safety confirmation flows.

Depends only on `app_core`, `app_ui`, `connection_core`, `ssh_core`, and explicit ports. Connection catalog, SSH admin sessions, monitoring data, SFTP home-directory browsing, copy, and host-key confirmation are injected by App Shell; never creates global SSH/storage or imports `feature_monitoring` implementations directly.

Creates no standalone database. `SystemAdminModule` owns the admin service and closes active sessions and commands on dispose; `SystemAdminViewModel` is Route-scoped.

`FeatureSystemAdminScreen.monitoringConnectionId` is an optional read-only display focus used when navigating from an Android home-screen widget to the existing monitoring page, showing that server's details or a removed-server notice without altering monitoring selection or starting monitoring, admin sessions, or SSH. App routing re-verifies the ID against the Connection directory beforehand.

Admin sessions use immutable `SshTargetBinding` targets and generation-bound dedicated leases; target switches, Route dispose, late connects, or output overflow invalidate old generations and release leases. Dynamic commands pass strictly via argv with passwords written only to bounded stdin; combined stdout/stderr caps at 2 MiB. Reboot and shutdown confirmation tokens bind both target and generation and are consumed atomically once from a bounded TTL registry.

Legacy `apps/ssh_mobile_full/lib/features/system_admin/`, command facades, and old tests have been deleted, leaving only `system_admin_feature_adapters.dart`.

## Package contract

- Responsibility: system administration pages, Route ViewModels, management-command coordination, and safety confirmations.
- Non-goals: monitoring Feature implementation, SSH/connection/SFTP infrastructure, databases, or global App resources.
- Public API: `package:feature_system_admin/feature_system_admin.dart`.
- Dependencies: `app_core`, `app_ui`, `connection_core`, `ssh_core`, and injected admin ports.
- Database: owns no database; live admin snapshots must never introduce `system_admin.db`.
- Lifecycle and resource owner: Route Scope owns `SystemAdminModule` and ViewModels; Module owns admin service, active commands, in-flight connect draining, and dedicated SSH leases; `AppRuntime` owns injected connection, credential, host-key, and SSH infrastructure.
- Test commands: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-pub`, `flutter test --no-pub`.
