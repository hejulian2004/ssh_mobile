最新更新时间：2026-12-15

# ssh_mobile_full 维护约束

- Inject `nearby_bluetooth` only via the optional LAN ports and Full build flags.
  Plugin registration must never request permissions or enable a radio.
  Keep platform failures redacted and credentials out of storage, clipboard and
  diagnostics. Verify both an enabled Full build and the no-port network shell.

## App Scope contract

- `AppRuntimeFactory` is the sole composition root for App identity,
  `NetworkRuntime`, native command gateway, and shared `NetworkFacade`; one
  App process performs at most one successful `ConfigureRuntime`, on first
  network use. Cold event/diagnostic subscriptions must not initialize keys
  or native handles. SSH, SFTP, Realtime, and Relay borrow these resources.
  LAN runtime is injected as `LanShareNetworkRuntimePort`: `ensureRuntime`
  maps to `NetworkCapability.runtime`, and `ensureWebSocketRelay` maps to
  `NetworkCapability.webSocketRelay`. `feature_lan_share` does not depend on
  `network_transport`.
- `NetworkIdentityBundle` (Ed25519/X25519 key pairs) belongs to App/infrastructure;
  Features never create, persist, or replace it. `AppRuntime.dispose()` stops
  Feature/Module use and facade/realtime subscriptions before stopping/destroying
  NetworkRuntime/native handle; Feature deactivate/reactivate never reconfigures it.
- LAN Control V2 and Native Network V2 are separate breaking-only domains. Do
  not restore old LAN pairing/upload fallback or change native wire V2 for LAN.

## Scope, dependencies, and API

- Android document pick and save use the `ssh_mobile/document_access` channel.
  The activity asks for one content URI, persists only that read or write
  grant, and copies bytes in bounded chunks through the app cache. Cancelling
  the picker changes no grant. This activity does not publish remote
  directories into the system file manager.
- Document grants and cache files belong to the activity/session that acquired
  them. Independent URI/mode borrowers must not revoke each other. Release all
  owned resources on Activity teardown, settle accepted channel calls, and
  discard late cache results. A failed or aborted write never reports success.
  Do not log document URIs, names, bytes, local paths, or provider exceptions.
- Apple document pick, preview, and save use the `ssh_mobile/apple_documents`
  channel (`AppleDocuments.swift` and `AppleDocumentStorage.swift`) owned by the
  Full App Shell (`AppleDocumentsPage`). Native code issues opaque document IDs,
  coordinates reads into an app-private temporary directory in bounded chunks,
  rejects invalid filenames and non-regular files, releases grants and staged
  copies on replace/close/failure, and clears abandoned staging on next launch.
  Channel errors return stable codes without paths, names, or provider details.
- macOS Finder SFTP integration uses the `ssh_mobile/macos_finder` channel
  (`MacosFinderBridge.swift`, `FinderAuthorizationStore.swift`,
  `SftpFileProviderExtension.swift`, `MacosFinderService`, `MacosFinderPage`).
  Authorized File Provider domains are strictly read-only, scoped to one root
  directory per server, skip symlinks, enforce SHA-256 host-key matching, store
  credentials only in Keychain (never plain shared storage or logs), and revoke
  immediately on removal, server deletion, or connection identity change.
- `MonitoringWidgetAdapter` is an Android-only App Scope borrower of the public
  MonitoringService and Connection directory stream. Keep its single-flight,
  coalesced writes and native writer-session/sequence protection. No new Timer,
  sampler, SSH connection or MainActivity business logic. Dispose its listener,
  subscription and import callback before releasing the monitoring Module;
  stopping the adapter never stops the borrowed service. Only safe Widget DTOs
  reach `android_server_widgets`; target configuration stays in its Core owner.
- `MonitoringWidgetNavigationHost` owns the Android Widget navigation listener
  under the existing App Shell. Wait for startup readiness and resolve each
  bounded ID against the current public Connection directory. A missing server
  returns home; a click must never select/start monitoring, open SSH or execute
  a remote action. Cancel listener ownership on host disposal and ignore late
  initialization or replaced requests. Native launch/configuration belongs in
  `android_server_widgets`, not MainActivity.
- `LanSystemNotificationHost` owns the process notification center for this
  app, using `AppNotificationIdentity.full`. It may resume the app or open an
  existing LAN chat. It must not accept a file transfer or screen share from a
  notification click. SSH foreground and client-tool channels stay distinct.
- Allowed: App Shell/`AppRuntime`, route aggregation, Port adapters, retained
  compatibility bridges, App `network_sdk`/`SdkRequestExecutor` request,
  Bootstrap/auth assembly, App tests, startup configuration, and platform
  integration.
- Never import a Feature `/src/`, copy Feature/Core/Infrastructure code, add a
  second global Service/locator or Network/SSH owner, expose control-plane
  `HttpClient` to Features, merge control HTTP with the native data plane, or
  store secrets in SharedPreferences/DB/logs.
- Stable APIs use Feature public exports, App Ports, or route metadata. Changing
  `AppRuntime` dependencies updates Full/Terminal callers, tests, and dependency
  checker allowlists.

## Storage and lifecycle

App Shell owns only `app_logs`; Feature/Core Modules own business DBs. A DB-open
failure propagates and never falls back to memory or `AppDatabase`. AppRuntime is
owner of Network, SSH, Logger, Modules, and adapters and exposes explicit
`dispose/close/cancel/release`; Route Scope releases only its ViewModel resources.
Debug assertions verify observable Timer/Subscription/Lease/native-handle release.

`ScreenShareEntryCoordinator` owns one `AppScreenShareSessions` for the App
Shell. It owns operation controllers, readiness subscriptions, media and session
leases independently of presentation routes. Closing a screen-share page only
detaches its view and restores its window presentation; it never sends CANCEL
or releases a running operation. Annotation state stays on that operation.
Page pop does not clear marks; stop, generation change, and transport loss do. Explicit local Stop, authenticated peer stop,
transport/source failure or App shutdown performs operation cleanup. Keep global
admission until media release is confirmed; failed cleanup stays owned and can
be retried. The background host may reopen the same operation or stop it, never
create another session. App shutdown closes screen shares before AppRuntime.
Screen-share routes disable transition snapshotting: native video textures
remain live across navigation and must not be flattened into route images.

Desktop input sharing may hide the main window while its native session is
attached. The status item keeps that session. Ending the session or quitting
the app releases it. Closing the window must not destroy an attached session.
The main Mac app is not sandboxed; the Finder extension stays sandboxed.

The receiving route's window-presentation controller owns one native fullscreen
snapshot lease, separate from media/session ownership. Serialize enter/restore;
an accepted ready receiver requests fullscreen once per page attachment. Manual
exit stays effective for that page; a sender never requests automatic fullscreen.
Route disposal compensates a late enter with the same lease. Windows restores
the original placement/styles, Android restores the prior system-bar visibility
and behavior. Stale lease release cannot affect a newer owner. Retain a failed
restore for retry, surface a bounded error, and never guess a default window
state or create/restart a media endpoint to change presentation.

Android receiver picture-in-picture uses this same activity and Flutter texture.
It becomes eligible only while that receiver route is the presented route, the
receiver has a live remote surface, the frame size is finite and positive, and
the operation is not terminal. Covering the route clears eligibility and does
not stop the share, the media endpoint, or an annotation session. Presenting
the route again republishes the same frame. Leaving the app enters the system
PiP window on API 26+, and API 31+ uses auto-enter. The fullscreen lease is
suspended for that transition and reapplied when the window expands. The small
window hides viewer controls and annotation chrome; it does not release the
operation, media endpoint, or annotation session. Closing the system window
moves the task back instead of finishing the activity. Stopping the share
expands back to the same route. Destroying the activity controller, including
engine reconfigure, only clears the published session and does not start the
activity again. The shared channel has one current page; an older page cannot
clear it. After that page closes, the route presented again reclaims the
channel and republishes its frame. A session publish that started
before the reclaim does not count as that frame. Reclaiming reads whether the
activity is still in picture-in-picture, so a stale compact flag cannot
keep the full-page controls hidden. Senders and Windows do not enter
picture-in-picture.

`BackgroundServiceManager` owns UI-isolate notifications/permissions/power lock/
platform service. Background entry points create `_BackgroundSshRuntime`, which
alone owns background session registry, SSH/tmux, keepalive, and subscriptions.
Foreground `SshService` owns sessions/commands/history; `_SshBackgroundEventBridge`
owns plugin events and `_SshSessionProjection` owns immutable UI projections.
Attempt owners use per-session generations; close awaits connect/reconnect,
background isolate, subscriptions, runtime, history queue, Session Pool, and
native stream connector. Network V2 codec remains a narrow facade with real wire
tags and independent command/typed decoders; no pseudo-Realtime tag adapter.

## Validation for code changes

Run package format/analyze/test from the owning contract; local aggregate CI is
opt-in per the canonical Skill. Network refactors also run:

```bash
dart run tool/architecture_check.dart
flutter test test/services/network/network_protocol_v2_codec_test.dart
```

The paired `lan-network-v2-targeted` CI job covers App adapter, Feature trust/
route/runtime ownership, and SDK contracts. AppRuntime owner changes verify
exactly-once configure/activate/deactivate/reactivate/dispose and continued
sharing by SSH/SFTP/Realtime/Relay.
