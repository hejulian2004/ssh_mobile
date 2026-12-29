> Last updated: 2026-12-27

# Client Architecture

`apps/ssh_mobile_full/lib/app/` is the composition root. `AppRuntimeFactory`
creates App-scoped resources, `AppRuntime` owns lifecycle, and Feature Route
Scopes create/dispose route ViewModels.

Full App Network V2 setup waits for the first network action, loads the
App-owned Ed25519/X25519 identity bundle, configures
one `NetworkRuntime` once per App process, and creates one shared
`NetworkFacade`. LAN, SSH, SFTP, Realtime, and Relay borrow it; Features may
release subscriptions and HTTP/Discovery/Transfer resources but never stop,
destroy, or reconfigure the runtime/facade.
See [startup initialization](../../docs/STARTUP_INITIALIZATION.md) for the cold
listener, first-page LAN activation, and worker-isolate boundaries.

`apps/ssh_mobile_network/` is a separate composition root for the Network
Transfer page. It owns one `NetworkRuntime`, its LAN settings, identity, and
data protection, and hosts `feature_lan_share`. It does not create a
`NetworkFacade`, because the only production `SessionClient` remains in the
Full App. The Full App composition root is unchanged.

`app_notifications` is the shared Android and Windows notification adapter.
Both composition roots initialize it. `feature_lan_share` publishes body-free
events and does not depend on the adapter.

Additional current boundaries:

- `packages/core/app_ui_liquid_glass/` provides an optional theme/surface skin
  without introducing Feature dependencies.
- `packages/core/ai_agent_core/` owns the pure-Dart agent loop (zero `app_core`
  dependency) shared between `feature_ai` and `cloud_agent/agent_sandbox_server/`
  via read-only `ai_agent_core_vendor/` (Cloud Agent,
  [ADR-038](../../docs/adr/ADR-038-cloud-agent-execution.md)).
- `packages/features/feature_device_collaboration/` owns collaboration layout,
  shortcut mode, and authorization UI; `packages/infrastructure/desktop_input_sharing/`
  owns the shared macOS/Windows/Linux X11 plugin, tray keep-alive, clipboard
  sync, journal, and UI-neutral coordinator consumed by both `ssh_mobile_full`
  and `apps/flow_link/` (Flow Link, isolated keys, LAN Direct + Bluetooth only).
- `packages/infrastructure/network_native_service/` owns the shared
  `NativeNetworkService`, `NetworkProtocolV2Codec`, optional
  `NetworkTracePort`, and `KeyedNetworkIdentityService`.
- `nearby_bluetooth` and `android_server_widgets` own foreground BLE discovery
  and Android monitoring widgets respectively; `macos_finder_*.dart` and
  `apple_documents_*.dart` live in Full App shell.

Stable boundaries:

- Core owns cross-Feature contracts and shared UI/data foundations; Features own
  presentation, application logic, repositories, and Feature databases.
- App Shell adapters inject Ports and join Features to App resources. Features
  never import another Feature implementation or another package's `/src/`.
- Shared SSH is lease-based: Features release leases, not the App-owned manager.
- Structured data stays in the owning Feature/Core database; App logs are the
  only App-owned diagnostics store. Secrets remain in secure storage.
- LAN Control V2 models Trust, Discovery, Reachability, Route, and Relay
  Enrollment/Authorization separately. The durable Trust Record is not the
  dynamic Discovery model; `removePeer` means explicit trust revoke/unpair.

Full designs: [modular refactor](../../docs/architecture/MODULAR_REFACTOR_PLAN.md),
[module dependency](../../docs/architecture/MODULE_DEPENDENCY.md),
[resource ownership](../../docs/architecture/RESOURCE_OWNERSHIP.md), and
[compatibility inventory](../../docs/architecture/COMPATIBILITY_MIGRATION_INVENTORY.md).

## PR74 ownership map

`AppScreenSharePeerArbitrationRegistry` stores only one pending/active intent
per remote peer and uses the public Feature comparator; it owns no resource.
`AppScreenShareSessionLease` owns only one SDK Realtime session's stop,
terminal wait, and exact release. `AppScreenShareMediaCoordinator` owns the
route-scoped endpoint, capture/encoder, decoder, and opaque surface/Texture
lease. Full App splits this slice across 18 `lib/app/screen_share_*.dart`
files, with `AppScreenShareSessions` and `AppScreenShareOperation` owning
operation lifetime independently of presentation attach/detach. Navigator
success transfers the session lease to the route; route teardown stops media
before session cleanup for senders, and stops receive ingress/session before
releasing receiver presentation. The global incoming host uses LAN's receive
trust capability, never the TrustStore directly.
