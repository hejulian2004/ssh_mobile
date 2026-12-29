> Last updated: 2026-12-27

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# desktop_input_sharing

Shared Flutter desktop plugin and UI-neutral Dart runtime for keyboard & mouse
sharing across macOS, Windows, and Linux (X11 M1).

Both `apps/ssh_mobile_full` and `apps/ssh_mobile_input` consume this package
through its public entry point while adapting its DTOs to
`feature_device_collaboration` and `feature_lan_share` inside their own App
Shell.

## Platform support

- **macOS**: `CGEventTap` capture/injection, display arrangement, pasteboard
  text/image/file sync, lazy drag promises, IOBluetooth RFCOMM fallback, and
  menu-bar tray keep-alive (requires non-sandboxed host app).
- **Windows**: Raw input/hook capture & `SendInput` injection, clipboard, edge
  drag-and-drop file promises, Bluetooth RFCOMM fallback, and system tray
  keep-alive via `TopLevelWindowProcDelegate`.
- **Linux (X11 M1)**: `XInput2`/`XTest` capture and injection, `XRandR`
  display enumeration, GTK clipboard (text/image/file URI list), and
  AppIndicator tray icon behind a clean `LinuxInputBackend` interface (reserved
  for a future Wayland backend). M2 adds XDND file promises and BlueZ RFCOMM.

## Package contract

- Responsibility: native desktop input capture/injection/clipboard/drag/tray
  plugin plus UI-neutral grant storage, coordination, keep-alive, clipboard
  sync, and bounded local timing journal.
- Non-goals: LAN discovery, PIN pairing, trust store, UI pages, or Feature
  dependencies.
- Public API: `package:desktop_input_sharing/desktop_input_sharing.dart`.
- Dependencies: `app_diagnostics`, `network_transport`, `flutter`,
  `flutter_secure_storage`, `shared_preferences`, `path`, `path_provider`.
- Database: none. Authorization grants live in caller-keyed secure storage.
- Lifecycle and resource owner: callers own `InputSharingCoordinator` and
  `DesktopInputSharingClipboard` and call `close()` during App shutdown.
- Test commands: `flutter analyze --no-pub`, `flutter test --no-pub`.
