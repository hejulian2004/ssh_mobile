> Last updated: 2026-12-27

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# Flow Link (`apps/flow_link`)

Standalone desktop keyboard & mouse sharing app for macOS, Windows, and Linux
(X11 M1). It reuses LAN Control V2 discovery, bidirectional PIN pairing, TLS
pinning, application E2EE, and the shared Rust `ssh_net_input_*` C ABI so it
interoperates directly with both `Flow Link` peers and `apps/ssh_mobile_full`.

All SSH, terminal, connection manager, SFTP, AI, RAG, MCP, monitoring,
WebView, Web Share, chat, and screen-share features are excluded.

## Package contract

- Responsibility: composition root and minimal desktop console for Flow Link
  (paired/nearby device list, bidirectional PIN pairing, `CollaborationPage`,
  tray keep-alive, and isolated settings).
- Non-goals: SSH, terminals, chat, file manager, Web Share, QR scanning,
  screen sharing, AI, or sharing secure-storage keys with `ssh_mobile_full`.
- Public API: `InputAppRuntime` and app entry point (`lib/main.dart`).
- Dependencies: `app_core`, `app_diagnostics`, `app_ui`,
  `desktop_input_sharing`, `feature_device_collaboration`, `feature_lan_share`,
  `network_native_service`, `network_sdk`, `network_transport`.
- Database: `LanShareModule` owns Flow Link's isolated `lan_share.db`;
  production open failures never fall back to memory.
- Storage isolation: `flow_link_*_v1` secure-storage keys and `flow_link.*`
  preference keys, disjoint from `ssh_mobile_full` and `ssh_mobile_network`.
- Lifecycle owner: `InputAppRuntime` owns logger, `NetworkRuntime`,
  `NetworkFacade`, `LanShareModule`, and `InputAppCollaborationAdapter`;
  closing the window hides it to the tray while quitting releases owners in
  reverse creation order.
- Validation: `flutter pub deps`, `flutter analyze --no-pub`,
  `flutter test --no-pub`.
