> Last updated: 2026-12-27

# Client Overview

Client contains the Flutter Apps, Core/Feature packages, and App-scoped SSH
infrastructure:

- `apps/flow_link/`: standalone Flow Link desktop keyboard & mouse sharing
  app (macOS, Windows, Linux X11 M1), LAN Direct + Bluetooth fallback only
  (Relay disabled), isolated `flow_link_*_v1` storage keys;
- `apps/ssh_mobile_full/`: complete product and composition root (including
  App-level slices `screen_share_*`, `macos_finder_*`, and
  `apple_documents_*`, consuming shared `desktop_input_sharing` and
  `network_native_service`);
- `cloud_agent/` (Git submodule `hejulian2004/ssh_mobile_cloud_agent`):
  Cloud Agent gateway, orchestrator, and pure Dart AOT sandbox host
  `agent_sandbox_server/` ([ADR-038](../../docs/adr/ADR-038-cloud-agent-execution.md));
- `apps/ssh_mobile_ssh/`: direct TCP SSH slice with connection editing and
  terminal sessions, and no network runtime;
- `apps/ssh_mobile_network/`: Network Transfer page composed from
  `feature_lan_share`, with its own runtime and no SSH features;
- `apps/ssh_mobile_terminal/`: restricted Terminal-only slice;
- `packages/core/`: shared contracts/UI, `app_ui_liquid_glass` visual skin,
  `ai_agent_core` pure-Dart agent loop, Telemetry runtime
  (`app_core/lib/src/telemetry/`), and Connection ownership;
- `packages/features/`: Feature implementations, including Developer telemetry
  and `feature_device_collaboration` (desktop keyboard & mouse sharing UI);
- `packages/infrastructure/ssh_core/`: SSH contracts/runtime boundary;
- `packages/infrastructure/nearby_bluetooth/` and `android_server_widgets/`:
  foreground BLE discovery and Android server monitoring widget adapters;
- `packages/infrastructure/app_diagnostics/` and `app_notifications/`: local
  diagnostic log sinks and system notification adapters;
- `packages/infrastructure/realtime_media/`, `realtime_media_android/`, and
  `realtime_media_windows/`: opaque screen-media lifecycle and platform
  adapters. Screen-share business state stays in `feature_screen_share`.

Client Telemetry follows [telemetry design](../../docs/数据埋点架构.md) and
[ADR-033](../../docs/adr/ADR-033-telemetry-data-tracking-architecture.md): the
catalog is validated from `contracts/telemetry/events.yaml` and
`error_codes.yaml`; `syncState` (pending/synced/rejected) is orthogonal to
`logicalDeletedAt` and uses non-loss FIFO retention; Developer exposes storage
health/overflow and exact replay preserving `eventId`, `occurredAt`, `sessionId`,
and `traceId`. Recording is off until App Scope confirms a valid Relay
enrollment; a disabled Relay gate prevents new event rows and cache writes,
while `uploadEnabled=false` only pauses upload scheduling.

Network internals route to the [SDK domain](../sdk/overview.md); Go Relay and
React administration route to Backend/Front. For package work, read the nearest
`AGENTS.md` and `README.md`; they are local contracts, while this Memory keeps
only costly cross-package facts. The root README owns setup/configuration and
user-facing behavior.

## Realtime screen-share entry

PR74 connects the existing native screen-video capability to a user-facing
vertical slice. LAN supplies only a peer-scoped `LanShareScreenSharePort`;
App Shell owns the entry coordinator, global incoming host, peer arbitration,
route/session lease, and platform presenter. The screen-share Feature owns
consent/business state and opaque media-port coordination only. Camera/general
video is outside this slice; real Windows/Android capture and render remain
hardware acceptance evidence, not a CI claim.
