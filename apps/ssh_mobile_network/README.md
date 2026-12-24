> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# ssh_mobile_network

The Network Transfer app composes the `feature_lan_share` Network Transfer page, including device list, transfer history, QR scanning and manual entry, pairing, chat, Web Share, settings, and incoming transfer/pairing navigation hosts.

It wires `app_core`, `app_notifications`, `app_ui`, `feature_lan_share`, `network_sdk`, and `network_transport`. While the process is alive, background LAN events can display redacted system notifications using this app's own Windows notification identity. The Full App `ssh_mobile_full` remains the full composition root, and this app does not duplicate `NativeNetworkService`. Consequently `borrowFacade` returns `null`: discovery, pairing, and the LAN control plane work here, while native file transfers and the Relay data plane remain available only in the Full App. Screen sharing stays disabled.

## Lifecycle

- `NetworkTransportAppRuntime` owns the logger, `NetworkRuntime`, LAN settings, identity, data protection, and Bootstrap client;
- `LanShareModule` owns `lan_share.db`. Production startup enables the receiver. This shell maps `LanShareNetworkRuntimePort.ensureRuntime` to `NetworkCapability.runtime` and does not enable QUIC, WebSocket Relay, or Realtime, nor call `NetworkFacade.start`;
- `NetworkTransportAppState` is an awaitable, idempotent widget owner. On teardown it unmounts the page before releasing the Module, settings, `NetworkRuntime`, and logger. An individual failure does not skip later cleanup and rethrows the first error;
- Identity and data protection use this app's own `network_app_*_v1` secure storage keys.

## Validation

```bash
flutter pub deps
flutter analyze
flutter test
```

The dependency tree must contain `feature_lan_share`, `network_sdk`, and `network_transport`, and must not contain `ssh_core`, `feature_terminal`, `feature_connection`, `feature_sftp`, `feature_ai`, `feature_screen_share`, or `dartssh2`.

## Coverage Exclusions

The entry points below open platform secure storage or platform databases; widget tests call `open` instead. Page tests supply the Feature-supported `LanShareViewModel` outside the app so no real mDNS/UDP starts. Production `create()` still enables the receiver, mapping `LanShareNetworkRuntimePort.ensureRuntime` to `NetworkCapability.runtime`.

- `lib/main.dart`: delegates to `NetworkAppBootstrap.run`, marked with `coverage:ignore`.
- `lib/app/network_app_bootstrap.dart`: binds Flutter and calls `runApp`.
- `NetworkTransportAppRuntime.create`: creates the platform `NetworkRuntime`, secure storage, and platform `LanShareDatabase`.
- `FlutterNetworkSecretStore`: forwards directly to `FlutterSecureStorage`.

## Package contract

- Responsibility: composition root for the Network Transfer page, injecting LAN ports and presenting `LanShareScreen`.
- Non-goals: SSH, terminals, connection profiles, SFTP, AI, screen sharing, or a native `SessionClient`.
- Public API: `NetworkTransportAppRuntime` and app entry point.
- Dependencies: `app_core`, `app_diagnostics`, `app_notifications`, `app_ui`, `feature_lan_share`, `network_sdk`, `network_transport`, `cryptography`, `flutter_secure_storage`, and `provider`.
- Database: `LanShareModule` owns `lan_share.db`; production open failures never fall back to an in-memory database.
- Lifecycle and resource owner: Runtime owns the network runtime, settings, identity, data protection, and logger. Module owns the database and receiver. Features never release the Runtime.
- Test commands: `flutter pub deps`, `flutter analyze`, `flutter test`.

## Local development diagnostics

Runtime output and agent queries follow the [local diagnostic contract](../../docs/agent/runtime-diagnostics.md).
App composition roots inject `app_diagnostics` through public Core logging contracts; Feature dependencies remain unchanged. Development tools own launched processes and file queries, and are never imported by runtime packages.
