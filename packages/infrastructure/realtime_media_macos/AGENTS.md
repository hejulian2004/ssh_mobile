Last updated: 2026-12-30

# realtime_media_macos maintenance contract

## Scope

- Own the macOS platform adapter for the public `realtime_media` lifecycle
  contract (v1: single application window send-only).
- Keep `ScreenCaptureKit`, `VideoToolbox` H.264 encoding, Annex-B packing, and
  `ssh_net_realtime_media_owner_push_h264` ingress strictly native-owned.
- Carry only bounded identity/source metadata, lifecycle commands, and
  payload-free statistics over `ssh_mobile/realtime_media/macos`.
- Resolve `libnetwork_ffi.dylib` strictly from already-loaded process images
  (`RTLD_NOLOAD` / `RTLD_DEFAULT`) so the plugin shares the exact same Rust
  `NetworkRuntime` instance as `ssh_mobile_network_native`.

## Forbidden changes

- Do not expose raw or encoded frames, native pointers, or pixel buffers to Dart.
- Do not default-select a window or silently fall back to another window when a
  selected window closes or its identity changes.
- Do not add remote input injection, private macOS APIs, virtual display
  creation, or new network/signaling paths here.
- Do not move endpoint/session ownership out of `realtime_media` or the App
  Shell's injected native endpoint backend.

## Validation

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
```
