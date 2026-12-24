> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# app_notifications

Android and Windows system-notification infrastructure package. Full App and Network App share the same once-per-process plugin initialization; Features never depend on this package.

## Dependency Boundaries

Depends solely on Flutter and `flutter_local_notifications`. Never depends on any Feature and never reads chat bodies, file paths, or credentials. Notification text comes from `notificationCopy`; caller-supplied body text is ignored.

## Lifecycle

Each process initializes once through `AppNotificationCenter.shared`: Full App uses `Hejulian.SSHMobile`, and Network App uses `Hejulian.SSHMobile.Network`. `present` never picks an identity itself; hosts must call `ensureInitialized` with their own identity first.

Android messages use `ssh_mobile_messages` and file requests use `ssh_mobile_transfer_requests`. SSH foreground service channel `ssh_mobile_foreground` and client-tools channel `ssh_mobile_client_tools` stay owned by their respective owners; their importance must not be overwritten.

Click payloads contain only version, type, peer ID, and business ID. When navigation is not ready, only the latest click is retained. Permission or plugin failures emit one redacted diagnostic and return failure.

## Package contract

- Responsibility: system notification initialization, channels, redacted copy, stable notification IDs, and click queue.
- Non-goals: LAN message transport, file approval, screen-share acceptance, or delivery after the OS kills the app.
- Public API: `package:app_notifications/app_notifications.dart`.
- Dependencies: Flutter SDK and `flutter_local_notifications`.
- Database: none.
- Lifecycle and resource owner: App composition root owns `SystemNotificationScope` and initializes the shared center once per process.

## Validation

`dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test --coverage`.
