> Last updated: 2026-12-27

# Client Current State

`apps/ssh_mobile_full/` is the complete maintained application and stays the
full composition root. `apps/ssh_mobile_ssh/` is a direct TCP SSH app.
`apps/ssh_mobile_network/` hosts the Network Transfer page through
`feature_lan_share` and owns that app's `NetworkRuntime`, LAN identity, and
data-protection key. It does not construct a `NetworkFacade`: the production
`SessionClient` remains `NativeNetworkService` in `apps/ssh_mobile_full/`.
Native file transfer and the relay data plane therefore stay on the Full App.
`apps/ssh_mobile_terminal/` validates the minimal Terminal-only dependency crop.
Owners are Core (app/UI/Liquid Glass/AI Agent core/Telemetry/Connection),
Features (Connection, Terminal, SFTP, Monitoring, System Administration, LAN
Share, Screen Share, Device Collaboration, Playbook, RAG, MCP, AI, WebView,
Developer), App-scoped SSH infrastructure, `nearby_bluetooth`,
`android_server_widgets`, `app_diagnostics`, `app_notifications`, and the
realtime media adapters. The standalone pure Dart AOT Cloud Agent host lives
in `cloud_agent/agent_sandbox_server/` inside the `hejulian2004/ssh_mobile_cloud_agent`
submodule ([ADR-038](../../docs/adr/ADR-038-cloud-agent-execution.md)).
Full App also owns platform-specific App slices: `macos_finder_*.dart`
(Finder integration) and `apple_documents_*.dart` (Apple document access).
Desktop keyboard & mouse sharing native plugins and UI-neutral coordination
now live in `packages/infrastructure/desktop_input_sharing/`, and the shared
Network Protocol V2 `NativeNetworkService`/codec live in
`packages/infrastructure/network_native_service/`, consumed by both Full App
and `apps/flow_link/` (Flow Link: standalone LAN Direct + Bluetooth keyboard &
mouse sharing app with Relay disabled). Legacy Full App paths
remain only for consumers listed in the [compatibility inventory](../../docs/architecture/COMPATIBILITY_MIGRATION_INVENTORY.md);
new code belongs in the owning package.

Full App and Network App each mount `LanSystemNotificationHost`. While the
process is alive, a backgrounded app can show a redacted system notification
for a persisted incoming LAN text or clipboard message, a new incoming file
request, or an incoming transfer's terminal state. The plugin is initialized
once per process. A click opens the existing chat or resumes the app, and
never accepts a transfer. Delivery after the process has been killed is not
available.

The Full App has one App-level visual-style preference (`visual_style`, default
`standard`). `liquidGlass` swaps only the presentation layer:
`packages/core/app_ui_liquid_glass` transforms the existing per-palette Material
themes and implements the `AppSurfaceStyle` seam that `app_ui` containers query,
so structure, touch targets and semantics stay identical and no Feature depends
on the skin. Edge refraction samples the live backdrop through
`ImageFilter.shader` and is Impeller-only: the shader models each panel as a
thick lens (band and displacement scale with the panel's short side) and regrades
the sampled colour per brightness, while other backends and the
reduced-rendering profile fall back to tinted blur. Materials come in three
densities chosen by what sits behind the surface (`chromeTint` bars,
`sheetTint` overlays, `routeVeil` pushed routes) so extra transparency never
makes text fight the page behind it. Standard mode renders as it
did before the seam existed; the screen-share route opts out through
`LiquidGlassScope(enabled: false)` because live native textures cannot feed a
grouped backdrop filter.

Feature/Core persistence is split by owner. No shared business DB exists and a
production DB-open failure never falls back to memory. Telemetry uses isolated
`DriftTelemetryStorage` at `${supportDirectory}/telemetry.sqlite`; transactional
FIFO overflow evicts only `synced`, preserving `pending` and `rejected`.
New recording is gated by valid Relay enrollment; when that gate is closed no
new event row or record-cache write is issued. `uploadEnabled=false` pauses
uploads but does not disable local recording.
Network runtime/public contracts route to the [SDK domain](../sdk/current-state.md)
even when AppRuntime creates the facade.

## Screen-share flow

The Full App exposes screen sharing as a secondary action in the device chat
header for a trusted online LAN peer, and as a global incoming request host.
Outgoing flow selects an App-issued route-scoped source token, prepares the
pinned native carrier through LAN's public `prepareRealtimeConnection` boundary,
creates a valid 32-character lowercase
hex Realtime ID, waits only for Negotiating identity, then lets the Feature
send REQUEST. Incoming Dart metadata is published only after native pairs an
authenticated Offer with the complete typed REQUEST. Accept pre-registers the
SDK responder before native claim/Answer, seeds the original REQUEST once, sends
ACCEPT immediately, and gates viewer/capture on Connected plus matching
generation/shared-session identity. Route cleanup is role-aware and never stops
App Runtime.

Authenticated Direct QUIC/TCP signaling works without Relay under
[ADR-036](../../docs/adr/ADR-036-direct-screen-share-signaling.md). The App selects
the capture source before carrier preparation; native signaling remains encrypted
and bound to current ConnectionSession admission. Relay Control remains the
signaling path when Direct is unavailable; actual capture/render stays a device gate.
An Android receiver can enter system picture-in-picture only while its route is
the presented route and the frame is live. Covering that route clears
eligibility without stopping the share, the media endpoint, or annotation.
The same activity and texture stay in place; the small window hides controls
and ink. Stopping the share brings that route forward. Destroying the activity
controller clears eligibility and does not start the activity again. A newer
share page owns the channel; after it closes, the presented page reclaims
that channel, republishes its frame, and adopts the activity's current
picture-in-picture mode. A publish still in flight from before the reclaim
is not kept.
Senders and Windows do not enter
picture-in-picture. Device entry and restoration remain a manual check.

## Cold start (Android)

`scripts/powershell/perf/android_cold_start_benchmark.ps1` (Linux/WSL: the
paired `scripts/bash/perf/android_cold_start_benchmark.sh`) measures profile-build
process cold start (icon tap → startup shell removal). Measured 2026-11-27 on
emulator `sdk_gphone16k_x86_64` (API 37): `cold_to_home` median ≈2.0s, of which
native process/engine plus shell first frame ≈1.0s, Dart runtime assembly ≈1.0s,
and home/power-guide mount ≈0.15s. The Android credential `capability` round trip
(≈0.7s) now runs concurrently with the Feature/network/telemetry assembly phases
and is settled before handoff, so it no longer serializes the critical path;
Feature DB ∥ network composition is the dominant Dart phase (≈0.8–1.2s under
emulator I/O noise). Lean ssh/terminal apps reach their first frame in a similar
window, so engine plus shell is the floor on this emulator and emulator numbers
carry heavy variance (rerun with ≥5 iterations before comparing). This Flutter
SDK ships no built-in baseline-profile generation; a Baseline Profile would need
the `androidx.baselineprofile` Gradle plugin plus a generation harness.
A device-side generator (`scripts/powershell/perf/generate_baseline_profile.ps1`
with `scripts/bash/perf/generate_baseline_profile.sh` as the Bash counterpart,
`pm dump-profiles`, no root) and AGP packaging work end to end, but the AGP
binary profile's magic version 1.0.0 is rejected at install on API 37 and the
dynamic-profile ceiling probe showed no Java-side win on this emulator. Bare
`:app:assembleRelease` compiles Dart in a mismatched mode (always use
`flutter build` for release). The minified-release crash on
`androidx.startup.InitializationProvider` (AGP does not merge the AAR consumer
keep rules here) is fixed by `android/app/proguard-rules.pro` and verified on
device. Telemetry heavy assembly (Relay enrollment, secure storage, policy
restore) now runs after the handoff through a `DeferredTelemetryClient` facade
(2026-11-27: `runtime_ready` −85ms, `home_ready` −43ms median); lazy Feature
DB open remains the next candidate.

## Validation

Local aggregate CI is user-opt-in; when requested, run the host-native root
script. Otherwise use the owning App/package focused gates:

```bash
cd apps/ssh_mobile_full
flutter analyze
flutter test
```

The periodic Client Network V2 gate is separate:

```bash
bash scripts/bash/coverage/client_coverage.sh --no-bootstrap
```

It covers the App-owned Network V2 boundary, not all UI. A WSL Flutter VM
Service failure may use a working `CLIENT_FLUTTER_BIN` and documented
`SSH_MOBILE_DISABLE_DART_PROFILING=1` workaround in
[`docs/COVERAGE_POLICY.md`](../../docs/COVERAGE_POLICY.md); ordinary test pass is
not coverage pass. Coverage remains 90%, including the independent-test rule for
new hand-written production files.

## Windows and Linux/WSL boundary

Routine development and PRs run on macOS/native Windows plus GitHub Actions
Ubuntu (which owns Linux/Docker checks and Linux-only Golden baselines); WSL is
optional. If both WSL and native Windows checkouts exist, sync only via Git and
keep toolchains, caches, and temp paths isolated. Use native PowerShell 7, the
pinned SDKs in [`gradle/android-versions.properties`](../../gradle/android-versions.properties),
and Rust 1.97.1 MSVC via [`configure_windows_toolchain.ps1`](../../scripts/powershell/platform/configure_windows_toolchain.ps1).

Windows MSI uses the same native PowerShell/path boundary and native SDK temp
directory. `-SuppressIceValidation` is only an explicit host-gap escape hatch;
normal hosts keep ICE enabled.

## Native Windows client/MSI checklist

From a native checkout in `pwsh.exe`, use placeholders `<native-repo>`,
`<flutter-root>`, and `<native-temp>`:

1. Configure and bootstrap:

   ```powershell
   Set-Location '<native-repo>'
   . .\scripts\powershell\platform\configure_windows_toolchain.ps1 -FlutterRoot '<flutter-root>' -TempRoot '<native-temp>'
   & '<flutter-root>\bin\flutter.bat' pub get
   ```

   Keep this process for remaining commands; omit `-TempRoot` only for the
   default native temp.
2. Run the App Network V2 coverage selection and 90% check:

   ```powershell
   Set-Location '<native-repo>\apps\ssh_mobile_full'
   & '<flutter-root>\bin\flutter.bat' test --no-pub --no-test-assets --coverage --coverage-path '<native-temp>\client-windows-lcov.info' --reporter expanded test/services/network/network_protocol_v2_codec_test.dart test/services/network/transfer_transport_test.dart test/app/realtime_feature_adapters_test.dart test/app/app_runtime_test.dart
   & '<flutter-root>\bin\dart.bat' run tool/check_coverage.dart --minimum=90 --details --file='<native-temp>\client-windows-lcov.info' --include=lib/services/network/
   ```

3. Build MSI from repository root:

   ```powershell
   Set-Location '<native-repo>'
   & .\scripts\powershell\platform\build_windows_msi.ps1 -Flutter '<flutter-root>\bin\flutter.bat' -Version '1.0.0'
   ```

   It runs `flutter build windows`, stages output, and writes
   `build\windows_msi\out\SSH_Mobile_Windows_v<version>_setup.msi`, downloading
   WiX 3.14.1 if needed. If ICE fails with `LGHT0217`, use
   `-SuppressIceValidation`, record the gap, and perform structural validation;
   normal hosts keep ICE.
4. Without system-wide install, decompile/extract with WiX `dark.exe`:

   ```powershell
   & '<wix-root>\dark.exe' -nologo -x '<native-temp>\msi-dark' -o '<native-temp>\SSH_Mobile_Windows.wxs' '<native-repo>\build\windows_msi\out\SSH_Mobile_Windows_v1.0.0_setup.msi'
   ```

   Require exit 0, generated WXS, non-empty extracted files, and non-zero MSI
   size/hash. Do not reuse WSL temp/cache; inspect/stop only workflow-owned
   processes.
