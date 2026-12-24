> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# network_transport

`network_transport` is the stable facade for the sole App Scope network runtime, wrapping the native runtime supplied by `ssh_mobile_network_native` without duplicating TCP, UDP, QUIC, or WebRTC implementations in Dart.

Realtime gateway's `start(screenVideo: true)` explicitly requests negotiating a native H.264 screen video track before Offer; the default keeps ordinary Realtime sessions media-neutral. This flag does not authorize capture — screen sharing still requires explicit invite, accept, and native generation gates. `NetworkRealtimeApplicationGateway` sends only current-generation opaque application bytes and carries no video frames.

Desktop input-sharing leases expose a temporary LAN candidate only while current authorization remains valid. After pinning and verifying HTTPS capabilities, the app returns the same candidate ticket, and the native runtime handles direct connection and input handover. Closed leases reject further tickets.

## Boundaries

- `NetworkRuntime` is created and released by `AppRuntime`; Features consume it solely via dependency injection;
- Capabilities initialize on demand with concurrent sharing, failure retry, and post-dispose rejection; `NetworkCapability.runtime` indicates only that the native command-worker handle exists, separate from concrete transport capabilities (QUIC, WSS Relay, Realtime);
- In Wave 1, the sole data-plane setup remains `ConfigureRuntime`, which unconditionally initializes QUIC/TCP infrastructure; QUIC-free WSS-only paths are deferred to Wave 2;
- `NetworkRuntime.diagnostics` reports only ready capabilities, native handle, and registered connections owned by the facade itself (`activeConnections` reads zero while protocol owners manage concrete connections);
- The underlying adapter owns `create -> start -> stop -> destroy` of the native handle;
- `NetworkRuntime.diagnostics.boundLocalPort` projects the native bound port read-only so App Shell can adapt the reliable transport endpoint for LAN Share without exposing native handles or ownership to Features;
- `TransportEndpoint`, `TransportConnection`, and metrics serve as stable upper-layer contracts; concrete LAN, SSH, and SFTP protocols stay outside this package;
- `NetworkCommandGateway` is a non-owning bridge to Network Protocol V2 commands/events (borrowing without duplicating/closing the native handle); `openCommandGateway()` requires only `runtime` capability without implicitly enabling QUIC;
- `openRealtimeGateway()` returns a non-owning typed Realtime gateway over the same Runtime-owned native handle; `start`/`stop` return `NativeCommandTicket` (`commandId` + queue status), with App Shell correlating `NativeCommandResultEvent` and mapping state (Features never consume this gateway directly). Media endpoint create/release requires native-authoritative generation and returns only opaque endpoint/status;
- LAN Share consumes the injected Runtime/Gateway via public contracts while retaining pairing, transfer, and Feature lifecycle in `feature_lan_share`.

## Validation

```bash
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
```

## Package contract

- Responsibility: App Scope network facade, capability initialization, native handle adaptation, and transport contracts.
- Non-goals: concrete LAN/SSH/SFTP protocols, Feature connection owners, or a second native implementation.
- Public API: `package:network_transport/network_transport.dart`, including `NetworkRuntime`, `NetworkCommandGateway`, `NetworkRealtimeGateway`, `NativeCommandTicket`, and transport contracts.
- Dependencies: `app_core` and `ssh_mobile_network_native`.
- Database: owns no database.
- Lifecycle and resource owner: `AppRuntime` owns `NetworkRuntime`; Runtime/adapter own `create/start/stop/destroy` of the native handle; Features consume injected capabilities only. Borrowers release their gateway and event subscriptions without stopping/destroying Runtime/native handles. Realtime sessions stop before Runtime dispose; App Shell adapters clear pending command tickets, cancel result timeouts, and release event subscriptions.
- Test commands: `flutter analyze --no-pub`, `flutter test --no-pub`; native hook changes additionally require matching Rust toolchain checks.

## Local development diagnostics

Runtime output and agent queries follow the [local diagnostic contract](../../../docs/agent/runtime-diagnostics.md).
App composition roots inject `app_diagnostics` through public Core logging contracts; Feature dependencies remain unchanged. Development tools own launched processes and file queries, and are never imported by runtime packages.
