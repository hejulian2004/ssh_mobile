> Last updated: 2026-12-30

# realtime_media_macos

`realtime_media_macos` is the macOS-owned adapter for the public
`realtime_media` endpoint lifecycle. In v1 it implements unidirectional
single-window capture on macOS (Mac → Windows watch-only):

- User-selected single application window enumeration via `ScreenCaptureKit`
  (`SCShareableContent`), bound to a generation-scoped opaque source token
  (`win:<catalogGen>:<windowID>`) with exact `(windowID, pid)` validation.
- Native `SCStream` capture targeting up to 2K (2560×1440) @ 60 FPS while
  preserving source aspect ratio and avoiding upscaling.
- Native `VideoToolbox` H.264 hardware-first encoding (`automatic` falls back
  to software H.264 when hardware session creation is unavailable; explicit
  `hardware` / `cpu` policies stay internal).
- Native Annex-B packing (SPS/PPS prepended on IDR/keyframes, monotonic 90 kHz
  timestamps) pushed directly into the existing process-loaded
  `libnetwork_ffi.dylib` via `ssh_net_realtime_media_owner_push_h264`.
- Raw or encoded frames, native pointers, and `CVPixelBuffer` handles never
  cross the Dart boundary.

## Scope & v1 boundaries

- Send-only (`window` sources only). `attachRemoteVideoSurface` and
  `resetDecoder` fail closed with `decoder_unavailable` / `direction_mismatch`.
- Does not own `NetworkRuntime`, signaling, consent, TURN credentials, remote
  input injection, or virtual displays.
- Fails closed on missing screen-recording permission (`permission_denied`),
  closed/disappeared windows (`capture_source_ended`), stale owner tokens, or
  disconnects.

## Release ordering

Platform capture/encoder teardown executes first (`detach` / `release`), then
the native owner token is stopped/closed, and finally the endpoint lease is
released through `endpointBackend`.

## Validation

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
```
