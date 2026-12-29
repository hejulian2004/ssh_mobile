最新更新时间：2026-12-27

# desktop_input_sharing 维护约束

- Keep this package in the Infrastructure layer. Never depend on any `feature_*`
  package (`feature_device_collaboration`, `feature_lan_share`, etc.).
- Keep tray labels and storage keys parameterized through
  `InputSharingAppIdentity` and `DesktopInputSharingGrantStore`. Never hard-code
  one app's identity into shared defaults for another app.
- Never log raw keystrokes, clipboard payloads, drag paths, pairing secrets, or
  Bluetooth addresses/codes.
- Run `flutter analyze --no-pub` and `flutter test --no-pub` after Dart edits.
