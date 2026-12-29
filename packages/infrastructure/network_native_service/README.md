> Last updated: 2026-12-27

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# network_native_service

Shared Infrastructure implementation of the Network Protocol V2 `SessionClient`
(`NativeNetworkService`), `NetworkProtocolV2Codec`, optional `NetworkTracePort`,
and parameterized `KeyedNetworkIdentityService`.

Both `apps/ssh_mobile_full` and `apps/ssh_mobile_input` consume this single
owner so Network Protocol V2 command/event framing and identity derivation
never drift across apps.

## Package contract

- Responsibility: adapt an App-owned `NetworkCommandGateway` or
  `NativeNetworkRuntime` into `network_sdk`'s `NetworkService` contract, plus
  reusable Ed25519/X25519 identity storage keyed by caller-supplied storage
  names.
- Non-goals: App runtime ownership, Feature business logic, telemetry
  storage, databases, or hard-coded app storage keys.
- Public API: `package:network_native_service/network_native_service.dart`.
- Dependencies: `network_sdk`, `network_transport`, `ssh_mobile_network_native`,
  `uuid`, `cryptography`, and `flutter_secure_storage`.
- Database: none. Secrets live only in caller-configured secure storage keys.
- Lifecycle and resource owner: callers own `NetworkRuntime`/native handles
  when constructing `NativeNetworkService.fromGateway`; `NativeNetworkService`
  releases only its own command/event subscriptions on `dispose()`.
- Test commands: `flutter analyze --no-pub`, `flutter test --no-pub`.
