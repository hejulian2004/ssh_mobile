> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# ssh_mobile_full

## Desktop Keyboard & Mouse Sharing

Once two computers are paired and authorized, open keyboard & mouse sharing from the device chat page and choose the display and shared edge. Selecting **LAN first** under *Settings → Keyboard & mouse connection* on both computers enables classic Bluetooth RFCOMM fallback (both peers must support classic Bluetooth RFCOMM). Devices that previously selected **Bluetooth first** also try LAN first. Devices that have never opted into Bluetooth fallback remain **LAN only**. Preference changes take effect on the next connection.

When authorized, click **Bluetooth pair & connect** from the sharing page or system tray. Make the peer discoverable, select it in the system pairing picker, verify the pairing code, and confirm. Cancelling pairing cancels that connection attempt. After system pairing succeeds, the app reuses its PIN pairing and input-sharing authorization to connect automatically. Automatic reconnect on startup never opens the system picker.

Normal startup tries LAN first and falls back to enabled Bluetooth if a direct link cannot be established. After Bluetooth session authentication, both sides exchange allowed-subnet IPv4 addresses and HTTPS ports over the encrypted channel. The initiator probes candidates one by one and stays on Bluetooth while retrying from 1 s up to 30 s per round. Once the LAN certificate, device identity, and direct channel verify, both sides hand over input in order without re-prompting for consent. Probing never scans subnets, and candidate lists live only for the current session. Campus networks that block peer-to-peer traffic remain on Bluetooth; clipboard sync and drag-and-drop still require a network connection.

When *Settings → Keep keyboard & mouse sharing connected* (on by default) is enabled, the client maintains the connection to the authorized peer throughout app lifetime (including when the main window is closed to the menu bar or system tray) and prevents macOS App Nap from throttling background timers. Across network jitter, Bluetooth drops, peer offline/restart, sleep/wake, lock/unlock, network switches, or display hot-plug, the client silently retries indefinitely using 1 s–15 s jittered exponential backoff and recovers immediately when lightweight background LAN discovery sees the peer return or after slot re-attachment, without repeating persistent disconnect banners. Automatic reconnect never opens the system Bluetooth picker. The sharing page and tray show **Reconnecting automatically…** alongside **Retry Now** and **Stop** actions. Explicitly ending/closing sharing from either side pauses automatic reconnect and returns to receiving standby until either side starts again, receives an inbound connection, or restarts the app. Turning the setting off preserves the original disconnect banner.

When launching in lightweight mode on Windows or macOS, server lists, AI storage preferences, and terminal metadata are deferred until entering full mode. Switching into lightweight mode preserves existing toggles and input-sharing settings, stops MCP services, and closes Playbook, RAG, and MCP databases (preserving them if a playbook is running or paused). Returning to full mode reopens closed databases. Existing LAN and input-sharing services continue owning those connections across mode switches. Mac reduces input polling frequency when idle and restores the chosen rate on input activity.

On Mac startup or display layout changes, input sharing prefers external displays. When multiple externals are present, it prefers the previously chosen external if still available, otherwise following OS order. Unplugging all externals temporarily falls back to the built-in display and switches back automatically when an external returns. Display switching keeps the shared edge, polling rate, and clipboard settings without modifying the macOS primary display. Sharing briefly interrupts during transitions; if active beforehand, the app revalidates pairing and permissions and tries to reconnect within 10 s. If a dock's network interface lags behind display readiness, restart sharing from the menu bar once networking settles. Display hot-plug never dials after a manual stop.

With clipboard sync and drag-and-drop enabled, hold left-click and drag files across the shared edge. Mac and Windows present a native drag icon under the peer pointer. Continue holding left-click, move onto the desktop, a Finder folder, File Explorer, or any drop target, and release to begin transferring file bytes. Press `Esc` to cancel. If released before the icon appears, drag across the edge again. On Windows drops, each file waits synchronously for up to 60 s, so large files may time out.

Once the cursor moves onto the peer, Mac trackpad two-finger scrolling works vertically and horizontally. When controlling a Mac from a Windows keyboard, tapping left or right Shift alone (released within 500 ms) sends `Control + Space`. Enable both Chinese and English input sources on the Mac and map that shortcut to *Select the previous input source*. Holding Shift with other keys, clicks, or scrolling preserves normal Shift behavior.

When a connection drops, desktop input is unavailable, or status polling fails, the bottom notice auto-dismisses after 3 s and can also be dismissed manually. Only one input-sharing warning displays at a time. Manually stopping sharing never triggers a local disconnect warning.

## Nearby Sharing Trial

On Android, Windows, iOS, and macOS Full App builds, compile-time flags enable nearby sharing. Bluetooth discovery defaults to on, and temporary hotspots default to off. Run the command below from this directory (omit the second flag to test discovery and LAN sharing only):

```sh
flutter run --dart-define=LAN_NEARBY=true --dart-define=LAN_NEARBY_HOTSPOT=true
```

The Share devices tab shows **LAN** and **Bluetooth discovery** side by side; both can be active simultaneously. Tap **Bluetooth discovery** on both devices, grant permissions, keep both screens visible, and pick the peer name. First-time pairing requires PIN verification; subsequent shares reuse trust. BLE is used for discovery only — pairing and payloads still require LAN reachability. Scan-only devices should actively select a peer capable of advertising.

When no shared Wi-Fi exists, tap the hotspot icon. Android and Windows can spin up a temporary hotspot where supported; you can also create one in OS settings and join from the peer. Switching networks may interrupt SSH or transfers; re-enable Bluetooth discovery afterward. App-created hotspots can be stopped from the same dialog and are checked every ten minutes, releasing automatically when no connections or transfers remain active. User-created hotspots must be turned off manually.

`AppRuntimeFactory` injects resources grouped by infrastructure, business services, AI, and lifecycle. SSH and SFTP services receive repositories and transfer configuration separately, preserving existing ownership and teardown order.

## Servers and Settings

SSH verification and new-terminal creation in server profiles can be cancelled interactively without saving candidate profiles or opening a window. Background services cancel by session ID while preserving other sessions.

The server list supports local search by name, host, port, username, and group, plus filtering to connected servers. Clearing search restores original order. Narrow layouts preserve the wide-layout grid preference and show the layout toggle only where grids are permitted. The settings drawer's *AI & Agent* item switches to the AI tab, reusing its model settings and save flow. Component previews, diagnostics, and logs sit under Developer Mode once enabled.

## Cloud Agent (Integration Testing)

Under AI chat *Model Settings → Cloud Agent*, save a trusted HTTPS gateway origin such as `https://agent.example.com` (ports allowed; no paths, credentials, queries, or fragments). The origin lives in local SharedPreferences and auth tokens live in secure storage isolated per HTTPS origin. Changing gateways requires re-confirming the sharing scope. Clearing and saving disables the gateway; existing cloud sessions can switch back to local manually. Build flag `--dart-define=AGENT_GATEWAY_URL=...` provides a default only when no user setting exists. Model settings use OpenAI Chat Completions and must match the compute node configuration. Tap **Local** in the composer to sign in/register and confirm sharing scope, and switch back to local after a run finishes. The App owns device identity, account tokens, and WebSocket lifecycle; closing the page disconnects only the cloud subscription. See [Sandbox server guide](../agent_sandbox_server/README.md) for deployment and limits.

## Liquid Glass and Appearance

Body text and forms use stable solid surfaces; top bars, bottom bars, and overlays use layered materials. First items in settings and connection forms start beneath the top bar so scrolling carries content under it. System high contrast pauses glass effects without mutating saved preferences.

Once Liquid Glass is enabled under *Settings → Appearance*, iOS 26+ renders home bottom/rail navigation via UIKit `UIGlassEffect`, and macOS 26+ renders home sidebar navigation via AppKit `NSGlassEffectView`. iOS 27 and macOS 27 use the OS-provided glass material. Selected state, locale, and light/dark theme synchronize from the App, and native buttons invoke existing navigation and settings handlers. When native views are unavailable, the home shell falls back to the Flutter Liquid Glass navigation bar.

## Opening and Saving Files on Apple Devices

On iPhone, iPad, or Mac, open *Settings → Files* and tap **Open file…** to pick a file from iCloud Drive or another location. Preview text, PDF, PNG, or JPEG, or tap **Save copy…** to choose a destination. File size is unlimited by default and can be capped on the same page (`0` restores unlimited). Copies saved to iCloud Drive sync across devices sharing the Apple account.

The Files page is owned by the Full App. The native bridge holds access only for the active file, staging bytes into an app-private temporary directory for preview and save panels. Closing the page releases staging. File actions work independently of SSH/SFTP connections.

## Showing Servers in macOS Finder

On macOS, open a server card menu, choose **Show in Finder…**, pick a remote root directory, and confirm read-only authorization to mount it as a location under *Finder → Locations*. From the same page you can open Finder, refresh the directory, or remove it from Finder.

Initial support covers direct SFTP with password or Ed25519 key auth and a trusted host key; jump hosts are not yet supported. Finder locations are read-only (browse, open, drag-out copy); deleting a server or changing connection identity immediately revokes authorization and credentials. iCloud Drive copies and Finder mounts are independent.

## Responsibilities

The Full App is SSH Mobile's complete App Shell and composition root, owning startup coordination, `AppRuntime` lifecycle, route aggregation, App Port adapters, and explicitly retained App Scope backends from the compatibility inventory.

Network V2 composition constraint: `AppRuntimeFactory` creates App-owned `AppNetworkResources`; the first network operation loads/creates `NetworkIdentityBundle` and configures native `NetworkRuntime` and shared `NetworkFacade` exactly once. Event subscriptions and diagnostics never trigger initialization. LAN, SSH, SFTP, Realtime, and Relay borrow these App Scope resources; Feature and Route scopes never create a second runtime/facade or stop, destroy, or reconfigure them on deactivate/reactivate. LAN runtime injects as `LanShareNetworkRuntimePort` (`ensureRuntime` → `NetworkCapability.runtime`, `ensureWebSocketRelay` → `NetworkCapability.webSocketRelay`); `feature_lan_share` does not depend on `network_transport`. While alive, background LAN text, file requests, and incoming transfer terminal states can surface redacted system notifications; clicks only resume the app or open an existing chat.

Android SFTP and LAN file entry points use the system document picker via `ssh_mobile/document_access`. Grants cover only the single chosen content URI and requested read/write mode, persisted and releasable per borrow. Cancelling changes no grant and starts no transfer. Non-Android platforms continue using path pickers; remote directories are not mounted into the system file manager.

Large SFTP binary cache blobs use a worker isolate for v1 framing. Android Full App's `BinaryDataCipherPlugin` runs AES-256-GCM on the Flutter Engine background queue. `DataProtectionService` owns cache format and key storage; sizes are verified before decryption, and only fully authenticated payloads publish to preview.

`AndroidSystemDocuments` adapts native capabilities to the public document ports of both Features, while `android_document_cache.dart` handles single-use caching, chunking, and late-result cleanup. Closed readers cannot reopen; writes succeed only after native copying finishes, and duplicate closes preserve the same commit result. Independent single-file grants coexist, releasing only their borrow; Activity teardown ends pending requests and cleans native resources. Cancelled or failed external save targets may retain empty or partial provider files, and the UI never reports success.

App-layer bridge regression tests: `test/app/android_system_documents_test.dart` and `test/app/android_document_cache_test.dart`; manual SAF acceptance for real pickers, cloud providers, revocation, and Activity teardown follows `docs/security_manual_regression.md`.

Android native grant, copy, cache ownership, and cancellation logic live in `DocumentAccess.kt`, covered by `:app:testDebugUnitTest --tests '*Document*Test'` and `:app:verifyDocumentAccessCoverage` (JaCoCo ≥ 90% line coverage). `DocumentAccessSession.kt` is platform glue exempt from pure-JVM coverage; real callbacks, streams, cancellation, and teardown are verified by `DocumentAccessInstrumentation`.

Emulator acceptance builds and installs `:app:assembleDebug` and `:app:assembleDebugAndroidTest`, then runs `adb -s <emulator> shell am instrument -w com.example.ssh_mobile.test/com.example.ssh_mobile.DocumentAccessInstrumentation`. Tests use only APK-owned fixtures and do not automate the system picker or substitute for cloud-provider, persistent-permission, or process-recreation acceptance; blocking provider I/O cannot always terminate immediately.

Android credential protection uses `ssh_mobile/credential_protection` (`capability`, `seal`, `open`, `removeKey`, and cancel by `operationId`) on Android 11/API 30+ without raising minSdk. Older versions report unsupported without falling back to generic prompts or plaintext. Capability checks query platform/Keystore support only; enrollment and temporary lockout re-check on every sensitive operation. Prompt UI follows the Android system locale.

Each connection revision owns a dedicated non-exportable Android Keystore AES-256/GCM key whose alias derives from an unambiguous digest of domain, connection ID, and revision (also bound as AAD), requiring strong biometric auth per operation and invalidated by enrollment changes. Real `Cipher` instances pass through `BiometricPrompt.CryptoObject` and must match on callback before AAD binding and crypto run. Missing/invalid keys are never recreated on unlock; cancellation, backgrounding, and Activity finish never return plaintext. Plaintext budget is 512 KiB, GCM IV 12 bytes, tag 16 bytes; native code logs no credentials, URIs, aliases, or provider exception text, and zeroes temporary plaintext bytes after use.

`CredentialProtection.kt` is verified by JVM unit tests and `:app:verifyCredentialProtectionCoverage` (≥ 90% line coverage). `CredentialProtectionSession.kt` is platform glue; `CredentialProtectionInstrumentation` validates capability, no key recreation on missing key, and background rejection; `CredentialCryptoInstrumentation` validates real Keystore non-exportability, per-use auth, `CryptoObject` seal/open, tamper rejection, cancellation, and background terminal states. Run on an enrolled emulator with `adb -s <emulator> shell am instrument -w -r com.example.ssh_mobile.test/com.example.ssh_mobile.CredentialCryptoInstrumentation`, authenticating with the emulator test finger at `await_seal_authentication`, `await_open_authentication`, and `await_tamper_authentication`. Low-API, real hardware, enrollment changes, permanent lockout, and process recreation still require dedicated device testing.

Protected credentials remain solely owned by `connection_core.SecureCredentialRepository`. The App factory injects `AndroidCredentialCrypto`, capping capability queries at 2 s without creating keys. The query runs concurrently with startup assembly, while handoff waits only for the previously persisted boolean seed (`credential_protection.supports_capability`); background revalidation overwrites it on definitive answers only (timeouts/transport errors never overwrite). Missing seed, read error, or transport error defaults to unsupported (fail-closed: Core throws `unsupported`, never plaintext). Connection editing borrows the optional protection interface directly. Explicit SSH/SFTP connects unlock full credentials once and recheck target and revision across socket readiness, host-key confirmation, and password auth callbacks. Background/tool reads never auto-prompt or use legacy plaintext keys; established sessions remain owned by SSH without a global unlocked cache.

First-screen battery-optimization exemption follows the same pattern (`power_exemption_exempt`, boolean only, excluded from backup/restore): first render uses the cached conclusion while post-frame native revalidation updates it (errors/timeouts do not overwrite and show the guide). Fresh installs with no cached value wait synchronously for the native reply.

## Non-goals

New Feature business code, cross-Feature `/src/` imports, and second global SSH/Network owners must not enter this app; place new capabilities in the owning Core, Infrastructure, or Feature package.

## Public API

Stable App Shell composition entry points are `lib/main.dart`, `lib/app/app_bootstrap.dart`, `lib/app/app_runtime.dart`, and `lib/app/navigation/`. External callers must not treat legacy `lib/screens/`, `lib/models/`, or compatibility services as new module APIs.

`AppBootstrap` mounts the Logo startup shell immediately and begins Runtime assembly in a following microtask without waiting for first-frame rasterization; async I/O overlaps the first frame while preserving the same animation. `SshMobileApp.onStartupReady` removes the mask after the initial home screen or power guide completes its first layout; the preparing app stays hidden with paused tickers while async reads continue, without transferring Runtime ownership.

LAN receiving activates on first visit to the Quick Share page and stays owned by the Module thereafter; startup global pairing host only subscribes to events. Telemetry prepares only its independent Relay enrollment gate without initializing the receiver. Key derivation and first TLS certificate generation run in worker isolates while secure storage stays on the platform isolate. Once first network activation finishes, the composition root wires Realtime's incoming adapter to the borrowed gateway on the same native runtime so devices that never initiated sharing can still receive invitations; cold subscriptions still do not initialize networking. Realtime commands correlate terminal `CommandResultV2` completion and verify the target device; queue acceptance never substitutes for completion or native-authoritative session state.

Windows screen selection uses source IDs bound by the native catalog; accepting passes the target straight to the native capture owner to verify validity without re-enumerating. Media failure logs record only stage and typed error code — never frame content, source labels, or session IDs. After media endpoints bind, the route polls send/receive/decode/render counters at low frequency and reports subsequent capture/decode thread faults; temporary stat unavailability keeps observing rather than failing media. Monitoring cancels on stop, route dispose, or generation change so late results cannot affect new shares. Receiver views preserve video aspect ratio from metadata and support 90° rotation and system fullscreen without re-requesting screen-capture permission. Windows fullscreen covers the current monitor while restoring original placement and styles; Android hides system bars and restores prior visibility and behavior on exit. Accepting enters fullscreen once per page attachment when ready (senders never auto-enter); manual exit stays effective until reopen. Back/Escape exits fullscreen first, with a stop action always accessible. Repeated taps are disabled during native transitions; route close or share stop restores the window, compensating late enters with the same lease. Failed restores keep the original snapshot for retry; absent native capability reports failure and permits returning. Android receivers enter system picture-in-picture only when the share page is topmost, frame size is valid, and sharing is active. Other routes covering it clear eligibility without stopping sharing, endpoints, or annotations, republishing once back on top. PiP retains the same Flutter texture, hides controls/ink/fullscreen buttons, and creates no new WebRTC session or decoder. Stopping expands back to the route. Activity destruction or engine rebuild clears eligibility without relaunching. Newer share pages own the channel; closing them lets the re-presented page reclaim and republish, discarding pre-reclaim in-flight publishes and reading actual Activity PiP state. Closing PiP never finishes the Activity; senders and Windows do not enter PiP.

Window-lease arbitration and Android snapshot logic have independent Dart/JVM regression tests; Win32 lifecycle tests use a hidden fixture window validating monitor bounds, exact restoration, and late-release guards. `test/windows/CMakeLists.txt` builds via Windows CMake; Android host entry is `:app:testDebugUnitTest`. Android system-bar glue and Win32 wrappers require real-device verification across monitors/DPI, maximize restore, and interaction.

App Scope keeps per-device cross-initiation arbitration; the incoming host shows one pending request at a time and sends formal `REJECT` to others without replacing the active prompt. Claimed/started media operations are globally exclusive and stay occupied after page close until media and session cleanup confirm. Unconfirmed cleanup stays owned for retry; init failures also clean up. If the host is destroyed, late claim results only compensate-stop the session without navigating; host and initiator disposal also cancel identity waits.

Transport loss or session-identity changes end unready accepted shares; cleanup uses the original generation even after the current token clears. Explicit stop or App exit releases acquired endpoints, cancels native readiness waits, and awaits late binding cleanup. Prepare checks distinguish current-request cancellation from other operations; queued new requests follow existing replacement/stop rules. `ScreenShareEntryCoordinator` owns one `AppScreenShareSessions` instance; pages only borrow operations and surfaces. Closing/backgrounding never sends `CANCEL` or releases endpoints; background entries can reopen the share or stop it explicitly. Clicking Stop grants `CANCEL` up to 5 s to send before cleaning media and session; peer stop, system capture revocation, source/transport failure, and App exit also end operations. App exit closes screen shares before `AppRuntime`. Hardware H.264 is preferred with automatic CPU fallback (no UI toggle); total failure shows a bounded error code without retrying until release confirms. Share routes disable transition snapshots so live native textures are not flattened into route screenshots.

Receivers parse effective dimensions (including crop) from H.264 SPS and preserve them across frames, avoiding defaulting portrait phones or differing monitors to landscape.

Device probe entry point: `test/device/screen_share_device_probe.dart` via `flutter run -t test/device/screen_share_device_probe.dart` on Windows and Android emulator using isolated temp directories and fixed test identities. Forward `adb forward tcp:47831 tcp:47831` first. Windows sending matches only the unique public Notepad fixture (or `SCREEN_PROBE_WINDOW_TITLE` / `--dart-entrypoint-args=self-window`). `SCREEN_PROBE_HOLD_SECONDS` bounds sampling. `--dart-define=SCREEN_PROBE_REVERSE=true` tests Android → Windows via `10.0.2.2` (still requires Android capture grant); `--dart-define=SCREEN_PROBE_CPU=true` forces CPU codec path. Built probes accept `reverse` and Windows `verify-window` entrypoint args. Cleanup sends `CANCEL` (up to 5 s), releases native sessions, and prints `cleanup_finished`. Test-only; emulator runs do not substitute for physical hardware.

`test/device/screen_share_session_probe.dart` validates lifecycle through official App owners and pages in CPU mode (with `reverse` and `annotate` / `SCREEN_PROBE_ANNOTATE=true` options, retaining annotations ~25 s without logging coordinates). Official UI exposes no codec toggle; software fallback may raise CPU usage.

Startup brand asset is `assets/app_icon.svg` (transparent edges, light-blue panel, blue prompt, teal cursor). `StartupBranding` scales it proportionally within 64–128 logical pixels with safe-area and large-text scroll room. Android native launch screen uses the matching VectorDrawable on a white background in light and dark modes. System icons regenerate via `dart run tool/generate_app_icons.dart` (PNGs and 16–256 px Windows ICO); iOS icons stay opaque per platform rules.

## Dependencies

Screen sharing supports native Direct QUIC/TCP signaling for paired devices without configuring Relay; LAN's identity-pinned capability query and peer-policy owner prepare direct transport before creating the Realtime session, keeping Relay Control as fallback. Invite/accept/reject stay user-confirmed, and video travels over native WebRTC.

During LAN broadcasts on Windows, the Full App discovers local online Android emulators through the injected discovery port. ADB resolves from configured Android SDK, Android Studio default SDK, or PATH; missing ADB leaves ordinary LAN discovery intact. The adapter creates/releases only its own console UDP discovery mapping, TCP HTTPS mapping, and separate TCP/UDP native mappings — never reading pairing keys, touching pre-existing ADB forwards, or stopping emulators. Both ends must support source-port PONG, dual PIN pairing, and native receive approval. Because emulator NAT can rewrite reply source ports, each emulator keeps its own loopback socket bound by receive channel. Manual verification: `flutter test --no-pub test/manual/lan_emulator_mapping_smoke.dart`.

Dependencies are declared in this app's `pubspec.yaml`, covering Flutter, Core/Infrastructure/Feature packages, and App Shell plugins; Feature code never imports App `/src/`.

## Database

Android `MonitoringWidgetAdapter` is owned by `AppRuntime`, subscribing to the existing monitoring service and public Connection directory stream to convert four real metrics and sample times into safe `android_server_widgets` snapshots. Normal samples deduplicate and sync at ≥ 15 s intervals; status changes sync immediately. No Timer is created and explicit monitoring start policy is unchanged. Round timestamps and native writer session/sequence prevent stale samples from resurrecting stopped states. Connection deletion, target edits, and import/restore invalidate caches. Runtime cancels the bridge before closing the monitoring Module; Windows never initializes the Android Widget channel.

Users can add SSH Mobile from the standard Android Widgets picker and select a server per instance on the native config page. Compact 2×2 and expanded 4×2 layouts adapt to available dp, showing CPU, memory, total network throughput, total disk I/O, and absolute sample time in system light/dark themes. Widgets read cached snapshots without a Flutter Engine and never start a second monitor or SSH connection. Deleting an instance leaves monitoring and other instances intact; importing configuration invalidates old instance selections.

Tapping a widget returns through `MonitoringWidgetNavigationHost`: wait for startup readiness, verify the ID in the current Connection directory, and open monitoring details (or home if missing). Unconfigured/stale instances launch directly into that instance's server picker carrying only its Widget ID. Clicks navigate only — never starting monitoring, SSH, or remote actions.

Latest native snapshots reside in plugin-private DataStore (excluded from app logs and Feature history), holding only internal IDs and redacted names — never full connection configs, addresses, usernames, or credentials. Regression tests: `test/app/monitoring_widget_adapter_test.dart` and [`android_server_widgets`](../../packages/infrastructure/android_server_widgets/README.md).

The App Shell owns only the isolated `app_logs` diagnostic database. Connection, AI, Terminal, SFTP, Playbook, RAG, MCP, and LAN Share databases are each owned by their respective Core/Feature Module; no unified `AppDatabase` exists.

## Lifecycle and Resource Ownership

`AppRuntimeFactory` creates App Scope resources; `AppRuntime` disposes in reverse order: Module → Realtime → SFTP → SSH → Network → Database → Logger (adapters and Route Scope resources detach before Modules). Error-handler bridges and structured telemetry sinks restore/drain before `TelemetryClient` closes. Route Scope owns ViewModels, controllers, timers, and subscriptions. The control plane uses `network_sdk`'s typed client with App-injected `SdkRequestExecutor`; LAN data plane uses the AppRuntime-owned native gateway and shared `NetworkFacade`. LAN Receiver closes only its HTTP/Discovery/Transfer resources and subscriptions, never `NetworkRuntime`/native handles.

LAN Control Protocol V2 and Native Network Protocol V2 are separate version domains; breaking refactors retain no legacy pairing schema, `/api/lan/upload` binary fallback, or old wrapper. `NetworkFacade.sendMessage` remains unavailable; text/clipboard travel over authenticated HTTPS + application E2E.

Background SSH separates platform foreground service from isolate runtime: `BackgroundServiceManager` owns notifications, permissions, power lock, and service start/stop, while `_BackgroundSshRuntime` exclusively owns session registry, SSH/tmux, keepalive, and subscriptions. Neither shares SSH clients, shells, or timers.

In foreground `SshService`, `_SshBackgroundEventBridge` owns background plugin subscriptions and `_SshSessionProjection` owns immutable session/overview projections; `SshService` retains connections, sessions, commands, and history queue. Attempt owners guard registration with per-session generations so late callbacks never overwrite newer resources; `SshService.close()` awaits connect/reconnect, background isolate ACK, subscriptions, runtime, history queue, Session Pool, and native stream connector. Network V2 codec stays a narrow facade with independent command encoders and Peer/Transfer/SSH Stream decoders; Realtime uses its own native protocol outside V2 event schemas.

System Admin App Shell composition splits into Port/Route aggregation, settings/localization projection, and SSH target binding with bounded command execution returning Route-owned leases that close all local processes/clients on cancel, timeout, overflow, or target-generation change without closing the App Scope SSH owner.

## Test Commands

```bash
flutter analyze
flutter test
```

## Local development diagnostics

Runtime output and agent queries follow the [local diagnostic contract](../../docs/agent/runtime-diagnostics.md).
App composition roots inject `app_diagnostics` through public Core logging contracts; Feature dependencies remain unchanged. Development tools own launched processes and file queries, and are never imported by runtime packages.
