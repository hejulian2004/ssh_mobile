最新更新时间：2026-12-27

# Flow Link 维护约束

- Keep `apps/flow_link` strictly scoped to keyboard, mouse, clipboard, edge
  drag-and-drop, and Bluetooth fallback sharing. Never import `ssh_core`,
  `dartssh2`, `feature_terminal`, `feature_connection`, `feature_sftp`,
  `feature_ai`, `feature_rag`, `feature_mcp`, `feature_monitoring`,
  `feature_system_admin`, `feature_playbook`, `feature_webview`,
  `feature_screen_share`, or `realtime_media*`.
- Reuse `desktop_input_sharing` and `network_native_service`; never copy their
  implementations into this app.
- Keep all secure-storage keys under `flow_link_*_v1` and preferences under
  `flow_link.*` so Flow Link coexists safely with `ssh_mobile_full`.
- macOS builds must stay non-sandboxed (`com.apple.security.app-sandbox = false`)
  for `CGEventTap` and Accessibility access.
- Run `flutter pub deps`, `flutter analyze --no-pub`, and
  `flutter test --no-pub` after edits.
