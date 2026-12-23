> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# network_sdk

`network_sdk` is the Flutter-layer network business client contract and pure adapter package. Currently it accepts Network V2 breaking-only APIs with no legacy LAN pairing/storage migrations, old API wrappers, V1/V2 dual paths, or HTTP binary fallbacks. Business code consumes high-level operations through `NetworkFacade` (connect/disconnect peer, bulk file transfer, reliable messages, realtime sessions, presence hints), expressing semantics via `CommunicationClass` rather than exposing QUIC, TCP, or WebSocket clients. `BootstrapClient`, `AuthenticatedApiClient`, `SessionClient`, and `EventStreamClient` are internal boundaries for the Facade or App Shell.

`LAN Control Protocol V2` and `Native Network Protocol V2` are separate version domains: LAN Control covers discovery, pairing, capabilities, control HTTP, and authenticated HTTPS + application E2E text/clipboard; Native Network V2 covers peer registry, sessions, Direct/Relay routes, E2EE, binary transfers, and Realtime. LAN Control refactors must never bump the native wire schema to V3.

## Boundaries

- Defines injectable contracts for clients, results, errors, sessions, routes, transfers, events, and request executors;
- `NetworkFacade` is the sole business facade hiding Candidate/Resolve/PathManager/RelayClient state machines; `CommunicationClass` fixes five categories (`ReliableStream`, `ReliableMessage`, `BulkTransfer`, `UnreliableDatagram`, `RealtimeMedia`) mapped to existing native tags;
- `NetworkFacade.registerPeer` updates only native peer identity, E2E keys, endpoint, and route authorization without connecting; `connectPeer` expresses connection intent only and requires prior explicit registration; `removePeer` runs only for explicit trust revoke/unpair — never on discovery timeout, Relay disconnect, route change, or Feature deactivate;
- `SdkPeerConfig.allowDirect/allowRelay` reflect route eligibility filtered by Peer Trust/authorization. Local PIN trust defaults to `allowDirect=true, allowRelay=false`; local Relay enrollment never rewrites peer Relay authorization automatically;
- Provides HTTP-free `JsonBootstrapClient` and `JsonAuthenticatedApiClient` unifying JSON codec, Bearer injection, refresh retry, and error mapping;
- `SessionClient` submits business intent only behind `NetworkFacade`; data-plane connections live in Rust/native runtime;
- `NetworkFacade.sendMessage` stays a stable unavailable/invalid-argument boundary; text/clipboard continue using authenticated HTTPS + application E2E without temporary shims or plaintext fallbacks;
- `RealtimeClient` exposes only Feature-facing `RealtimeSession` (`start()`, `stop()`, `state`, `revision`, native-authoritative `generation`/`mediaToken`, `audioState`); screen media endpoints and render capabilities coordinate separately via `realtime_media`, while PeerConnection, ICE, SDP, signaling, sockets, and native media resources remain owned by App/native;
- Creates no sockets, FFI handles, HTTP clients, or secure-storage implementations;
- `SdkRequestExecutor`, TLS, connection pooling, and platform network policy come from App Shell;
- Owns no database or App/Feature lifecycle resources.

## Public API

```dart
import 'package:network_sdk/network_sdk.dart';
```

`NetworkSdk` aggregates the four client classes; `Json*Client` consumes only the App Shell-injected `SdkRequestExecutor`. Features take only the minimal client or App Shell port required.

`RealtimeSession` is the sole Feature boundary for Realtime signaling/state, also offering a current-generation opaque application byte channel (≤ 4096 bytes per packet) without interpreting annotation content. `RealtimeClientImpl` coordinates backend events and lifecycles only (no synthetic video frame stream). Screen sharing uses `realtime_media`'s opaque endpoint/surface lifecycle; undecoded frames and audio device capabilities stay unavailable, never leaking SDP/ICE to Features. `start()`/`stop()` futures wait for App Shell correlation of terminal `NativeCommandResultV2Event` (command ID + target device) — queue acceptance never counts as completion, and `stop` transitions to `stopped` only after native `closed` arrives.

Native state/snapshot events also carry the native-authoritative Realtime `generation`. `RealtimeSession.mediaToken` exposes `(realtimeId, peerId, generation)` only after that event arrives; media adapters must pass this token unchanged to the native endpoint ABI and must never derive it from signaling `revision`.

Network V2 command boundaries expose domain-grouped Connection, Identity, Transfer, Realtime, and Relay lifecycle ports; `NetworkV2FacadeImpl` orchestrates them without owning the injected `NetworkV2CommandPort`. `Facade.dispose()` releases only its own state; App/native owns stopping/disposing the command port. Feature deactivate cancels only its own subscriptions and never calls Facade `start`/`stop`/`dispose`.

Legacy network type aliases live here during active development; Features import directly from `package:network_sdk/network_sdk.dart` without local `network_models.dart` bridges.

## Validation

```bash
flutter analyze --no-pub
flutter test --no-pub
```

Targeted Network V2 breaking-refactor coverage includes:

```bash
flutter test --no-pub test/network_facade_v2_refactor_test.dart \
  test/network_sdk_contract_test.dart test/network_v2_contract_test.dart \
  test/network_v2_facade_test.dart

(cd ../../../native/network_core && cargo test -p network-core --locked --lib two_runtimes -- --test-threads=1 && cargo test -p network-core --locked --lib receiver_runtime_restart_restores_direct_trust_without_repairing -- --test-threads=1 && cargo test -p network-core --locked --lib peer_runtime_restart_replaces_session_and_keeps_e2ee_delivery -- --test-threads=1 && cargo test -p network-core --locked --lib network_v2_route_auth -- --test-threads=1)
```

App Shell adapter and LAN trust/route selections run in the paired `lan-network-v2-targeted` Bash/PowerShell CI job; full Feature/App suites remain required gates. `NetworkFacade.sendMessage` stays unavailable, and text/clipboard continue using authenticated HTTPS + application E2E.
