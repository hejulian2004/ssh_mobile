> Last updated: 2026-12-24

# SDK Overview

The SDK domain owns the versioned network contract and native runtime:

- `packages/infrastructure/network_sdk/`: Feature-facing Dart contracts;
- `packages/infrastructure/network_transport/`: App-scoped runtime facade;
- `packages/infrastructure/ssh_mobile_network_native/`: Dart FFI/native assets
  (including `lib/src/native_input_sharing.dart` for desktop keyboard & mouse
  sharing);
- `native/network_core/`: Git submodule (`hejulian2004/ssh_mobile_network_core`)
  owning Rust peer/path ownership, authenticated transports, Delivery/Transfer,
  crypto, NAT, Relay, WebRTC, `network-transport` crate,
  `network-core/src/{input_sharing,realtime_media}/`, unified C ABI
  (`include/ssh_net_sdk.h`), and vendored `protocol_vendor/relay_v2/`;
- `protocol/`: versioned wire schema.

`ssh_core` remains Client infrastructure. Go Relay is Backend, but wire, route,
and E2EE changes normally span SDK + Backend.

Canonical design references: [Network SDK design](../../docs/网络传输SDK架构设计_最终版.md),
[implementation plan](../../docs/NETWORK_PLATFORM_IMPLEMENTATION_PLAN.md),
[fault matrix](../../docs/NETWORK_FAULT_MATRIX.md), and
[Transport and Routing](features/transport-routing.md).

PR74 also changes the SDK Realtime lifecycle boundary: incoming offers are
metadata-only and use a provisional backend for claim/reject/discard; the SDK
registers the responder session before native claim and removes only the exact
registered object on rollback. `RealtimeSession.currentSnapshot` and
`snapshots` are normalized state/full-snapshot projections, not a raw native
full-snapshot stream. Public `releaseSession` records a pending release and
requests stop, but keeps the exact registry object until an authoritative
stopped/failed lifecycle event; command completion and bounded App waits are not
terminal. Runtime disposal is the final force-cleanup owner.
