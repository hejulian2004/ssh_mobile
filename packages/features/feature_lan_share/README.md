> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# feature_lan_share

## Allowed Networks

Default allowed subnets are `10.0.0.0/8`, `172.16.0.0/12`, and `192.168.0.0/16`. Settings lets users save 1 to 8 unique IPv4 CIDRs (prefix length 8–32, aligned to network boundary). Empty or corrupt stored values fall back to defaults.

Manually added subnets may include VPN, overlay, and public unicast ranges — add only trusted networks. Editing subnets neither scans networks nor authorizes peers. Keyboard & mouse sharing still verifies pairing, direct-access permission, and local consent, and native input rechecks the active NIC's direct range and bound peer address.

## Nearby Sharing

`LanShareModule` accepts `LanShareNearbyDiscoveryPort` and optional `LanShareNearbyNetworkPort`. Without the discovery port, only LAN scanning is available; when injected, both toggles sit side by side sharing one list, merging nearby badges only on verified peers. Tapping **Bluetooth discovery** borrows up to a 120 s scan/advertise window (stopped when leaving the tab or backgrounding), retaining up to 32 candidates from the last 30 s. Temporary hotspots are managed separately and may continue transferring after discovery ends.

Advertising carries only the service UUID. Nearby peers read an ephemeral ID, correlation digest, display name, OS type, up to four private IPv4 addresses, and HTTPS control port via read-only GATT. Only after selection does the client issue `GET /api/lan/nearby` with a fresh nonce; device ID and TLS cert must match the digest. Paired peers also verify stored certs and local direct authorization; new peers go through bidirectional PIN pairing. Nearby badges never grant trust or mark a peer online. Re-enable Bluetooth discovery after switching Wi-Fi.

Regression tests: `flutter test test/services/lan_nearby_control_test.dart test/services/lan_nearby_test.dart test/services/lan_nearby_network_test.dart test/presentation/lan_share_device_list_test.dart`.

Saved incoming text/clipboard messages, incoming file requests, and incoming transfer terminal states emit notification events containing no message bodies or paths. The Feature never calls notification plugins directly; the App decides display behavior, and clicks never auto-accept transfers.

mDNS discovery uses resolved valid IPv4 addresses rather than canonical hostnames. Valid UDP/manual observations outrank mDNS addresses on other NICs for the same device until expired or removed. Pairing invites and PIN checks prevent duplicates and expose cancellation (closing the operation's HTTP connection and invalidating late results without removing trust or releasing App Runtime).

Device lists separate online state from pairing state, sorted stably by display name then peer ID. Heartbeats refresh `lastSeen` without reordering cards. Online evidence comes from discovery, connected control channels, or native/Relay observations — stale pairing records alone never mark a peer online. Offline paired peers retain saved aliases and last-seen-online timestamps (non-online → online transitions) in `LanPairingMetadata` without restoring saved IPs/ports as routes.

Windows and Android share the device card: tap navigates to chat/pairing, while long-press, right-click, or overflow opens unpair confirmation. Unpairing invalidates in-flight auth, releases control connections, deletes trust and peer via the sole native registry, and clears metadata/discovery entries while keeping chat history and allowing future re-pairing.

Standalone Feature package for LAN Quick Share. Currently accepts only breaking `LAN Control Protocol V2` (discovery, pairing, capabilities, authenticated control HTTP, WSS Relay enrollment/orchestration, Web Share, transfer history, and non-secret pairing metadata). Binary attachments use only Native `Network Protocol V2 Transfer`; text and clipboard travel over authenticated HTTPS + application E2E. Android can pick a single system document, copy it in chunks into the sandbox, and send over that path (or export sandbox files in chunks). Reads exclusively reserve storage and check free space before releasing read grants; files stay retained for async reads and history retries under 7-day cleanup. Failures/close leave no partial files, exports reject symlink escapes, and closing mid-picker disposes late document handles. Peer-supplied `localPath` stays ignored; other platforms use path pickers.

## Boundaries

- Consumes App settings, logging, data protection, networking, and Relay strictly through `app_core`, `app_ui`, `network_sdk`, and local ports (`network_sdk` exposes Flutter contracts and canonical models without transport implementations). Pages read only this package's ViewModel, receiving `LanUiOutcome` instead of importing `network_sdk` or `LanDiscoveryService`.
- `LAN Control Protocol V2` and Native `Network Protocol V2` are separate version domains; never push native wire upgrades or restore V1/V2 dual stacks, pairing migrations, compatibility adapters, or HTTPS binary fallbacks.
- Depends on no SSH, other Feature implementations, or App `/src/` paths.
- `LanShareModule` owns `lan_share.db`, history repository, and receiver resources; App Shell creates and injects `NetworkIdentity`, `NetworkRuntime`, and shared `NetworkFacade`, controlling only receiver activation.
- Full App disables auto-receive at launch; `LanShareFeatureScope` activates the shared receiver on first page entry (`startReceiverOnInitialization` controls auto-listen). `ensureRelayEnrollment()` prepares only the secure-storage enrollment gate without creating identities or TLS. The global pairing host can pass `initializeReceiver: false` to subscribe only to active receiver invites.
- Device chat headers invoke the injected `LanShareScreenSharePort` (`canShareWith`, `canReceiveScreenShareFrom`, `startScreenShare`) without importing `feature_screen_share` or creating Realtime sessions/routes. `canReceiveScreenShareFrom` stays distinct from outgoing `canShareWith`.
- `LanReceiverCoordinator` owns LAN listener, discovery, pairing, and ViewModel lifecycles while borrowing the AppRuntime-owned `NetworkFacade` (never creating, starting, stopping, releasing, or reconfiguring `NetworkRuntime`/native handles). Internal `LanRelayCoordinator` owns enrollment, credential refresh, Relay event subscriptions, and bounded reconnect state via pure Dart `LanRelay*Port`.
- Trust, Discovery, Reachability, Route Availability, and Relay Enrollment/Authorization are five separate state domains. Trust records hold complete bidirectional credentials and pinned identities; discovery endpoints and runtime-generation native ports stay in runtime snapshots. Local PIN trust defaults to `localDirect` only; Relay authorization requires explicit opt-in independent of local Relay enrollment.
- The database stores only transfer history and non-secret pairing metadata; keys, PINs, bearer tokens, and Relay credentials stay in secure storage.
- Native/WebShare control requests use one-time leases sharing a concurrency cap across pending and active work; replays, duplicate metadata, and mid-flight failures leave no ownerless writes. Desktop exports stream through directory pickers without loading large files entirely into memory.
- TLS contexts and static X25519 keys initialize single-flight; TLS cache binds to device ID, cert generation runs in a worker isolate, and secure storage stays on the platform isolate. Clients build structured URIs, pin certificates, and disable redirects. Repeated broadcasts drain old mDNS/UDP owners first so late callbacks never read newer generations.
- LAN HTTPS control and native QUIC/TCP file endpoints use distinct ports. Receivers bind OS-assigned native ports published via mDNS/UDP, authenticated capabilities, and QR fields; senders never reuse `controlPort` (HTTPS) as native transfer port.
- Before advertising its native endpoint, each receiver runtime generation restores valid paired peers carrying both 32-byte Network Identity and X25519 public keys from secure storage; missing/corrupt records fail closed and require fresh V2 pairing.
- `LanNativePeerRegistry` is the sole Trust → `registerPeer` / explicit unpair → `removePeer` owner. Trust restores use `endpointAddress=''`; discovery updates only dynamic direct endpoints, and offline/route loss never removes trust. Stable broadcast streams swap internal subscriptions across facade generations so UI never binds to one native runtime generation.
- Binary image/video/audio/file uses Network V2 Transfer only (`POST /api/lan/upload` and HTTP binary fallback removed). Text/clipboard use authenticated HTTPS + application E2E with no plaintext toggle.
- Relay settings accept only the session's enrollment token (never persisted in prefs, DB, logs, or exports). Relay origins persist, disconnecting old sockets and clearing enrollment on origin change. Native holds one Relay socket (direct-first, Relay fallback), reconnecting per `retry_disposition` (`retryAfter`, `credentialExpired` silent refresh, `noRetry`/`identityConflict` stop) with `1/2/4/8/16/30` s backoff up to six attempts; history records the actual Direct/Relay route.
- In Wave 1, `ConfigureRuntime` remains the sole data-plane configuration entry and unconditionally initializes QUIC/TCP infrastructure; QUIC-free WSS-only paths are deferred to Wave 2. `NetworkCapability.runtime` indicates only that the native command-worker handle exists.

## Local Address Selection and Pairing Routes

- Optional `LanShareDiscoveryBridgePort` activates, stops, and closes with the discovery broadcast lifecycle. Adapters publish only discovery-only peers and temporary port mappings without establishing trust or altering PIN/TLS/native auth. UDP PONG replies to the actual source port for NAT; plain UDP rejects loopback sources as connectable peers (published only by mapping owners).
- Pairing/announce responses preserve the actual contacted control port so internal remote ports cannot override port mappings. Capabilities verify pinned certs and static identities before resolving the native port via the port (returning `noRoute` on stale mappings without guessing or HTTPS fallback).
- WebShare Automatic selects addresses strictly via the Feature-defined port rather than `NetworkInterface.list()` order. Candidates carry IPv4, interface name, and ephemeral `interfaceIndex` (never persisted). Explicit overrides remain valid only while still eligible; stale overrides fail closed.
- Windows route/interface APIs and FFI are injected from the App composition root (Feature never checks Windows or imports Windows types). Windows aggregates IPv4 default routes by interface (route + interface metric); cross-interface ties or multi-IPv4 interfaces require manual selection. When no eligible route exists, only a single candidate falls back; query failures never fall back. Other platforms auto-select only single candidates. Web Share opens the existing address picker when multiple addresses exist.
- QR codes never publish loopback. Indeterminate addresses or expired overrides stop only the WebShare HTTPS session and clear the QR URL while keeping LAN Control listening. QR fields remain `deviceId`, `lanPort`, `nativePort`, `access`, and `certFingerprint`, keeping WebShare HTTPS, LAN Control HTTPS, and native transfer ports distinct.
- `LanPairingNavigationHost` is the sole creator of root pairing routes via a single post-frame scheduler; in-flow pairing/chat navigation stays owned by its pages.

Legacy `apps/ssh_mobile_full/lib/features/lan_share/**`, `lib/services/lan_share/**`, V1 pairing/trust helpers, and Relay facades have been deleted; App Shell keeps only `lan_share_feature_adapters.dart`, LAN Control V2 HTTP/identity adapters, and the shared facade borrowing boundary.

## Package contract

`LanNativeTransferCoordinator.prepareRealtimeConnection` prepares an authenticated reliable signaling channel for the shared App entry, reusing identity-pinned capability queries, emulator mappings, and `LanNativePeerRegistry` without sending files or creating Realtime/media resources. Direct/Relay authorizations stay separate, and discovered device IDs must match the chosen paired peer.

- Responsibility: LAN Control V2 discovery/pairing/capabilities/control HTTP, WSS Relay enrollment/state, Web Share, and transfer history; binary data plane consumes Network V2 Transfer only. Outgoing media/files record source paths for retry on the same history record when the source still exists and failure reason is retryable or unknown.
- Non-goals: SSH, other Feature implementations, App `/src/`, unapproved network writes, or secret persistence.
- Public API: `package:feature_lan_share/feature_lan_share.dart` (Module, receiver config, pages, ports; legacy aliases/shims removed). Pure-Dart WebShare route worker uses `package:feature_lan_share/lan_web_share.dart` exporting only `LanWebShareRequestHandler` and DTO/callback contracts.
- Dependencies: `app_core`, `app_ui`, `network_sdk`, and direct LAN plugins (`LanShareNetworkRuntimePort`, never `network_transport`).
- Database: `LanShareModule` owns `lan_share.db` (history and non-secret pairing metadata only). On Android, `openLanShareDatabaseExecutor` stays on the current isolate; other platforms use `drift_flutter`.
- Lifecycle and resource owner: Module owns DB, history repository, receiver, TrustStore, and `LanNativePeerRegistry`; internal Relay owner owns Relay timers, credential client, and event subscriptions (Module awaits both plus WebSocket/HTTPS shutdown). `AppRuntime`/`NetworkRuntime` own `NetworkIdentity`, native handle, and shared `NetworkFacade`. Features release only their subscriptions, HTTP/Discovery/Transfer resources, and session usage. Receiver init calls only `LanShareNetworkRuntimePort.ensureRuntime` (`NetworkCapability.runtime`); App Shell adapts `NetworkCommandGateway` to `network_sdk.SessionClient` and control-plane executors to `network_sdk.BootstrapClient`. Final teardown awaits Discovery/WebShare stop, Transfer socket/server/event shutdown, and ViewModel keep-alive/history/queue drain without skipping later owners; sync `dispose()` is a Flutter compatibility shim.
- Test commands: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-pub`, `flutter test --no-pub`.

## Breaking-refactor implementation ledger (2026-08-25)

Snapshot of current code review (not misreporting design targets as complete):

| Contract | Current Status |
| --- | --- |
| AppRuntime single NetworkRuntime/identity/facade owner | App Shell assembles shared identity, runtime, and facade; tests cover single runtime capability/gateway init, shared facade borrowing, and idempotent dispose. |
| Explicit `registerPeer` → `connectPeer` → `removePeer` | `network_sdk` and App adapters provide the explicit chain; `LanNativePeerRegistry`/`LanNativeTransferCoordinator` handle restore, endpoint, connect, transfer, and forget/revoke. |
| V2 atomic trust / no half-pair | Pairing binds both static identities and writes only complete `LanPeerTrustRecord`; legacy V1 helpers deleted. |
| Trust/discovery/route/relay separation | Implemented and unit-tested across `LanPeerTrustRecord`, discovery-only models, `LanPeerViewState`, route flags, registry restore/invalidate, and Relay authorization. |
| Binary Network V2 only | `/api/lan/upload` removed; HTTP metadata rejects binary, and regular-file Network V2 coordinator owns sends. |
| Text/clipboard | `NetworkFacade.sendMessage` stays unavailable; text/clipboard use authenticated HTTPS + application E2E. |
