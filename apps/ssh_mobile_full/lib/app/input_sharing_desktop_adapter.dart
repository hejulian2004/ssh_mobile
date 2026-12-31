// Full App adapter translating between shared desktop_input_sharing DTOs/runtime
// and the Full App's LAN Share, NetworkRuntime, AppSettings, and collaboration UI.

import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_lan_share/feature_lan_share.dart' as lan;
import 'package:flutter/foundation.dart';
import 'package:network_transport/network_transport.dart';

import '../services/app_settings.dart';
import 'app_runtime.dart';

/// Converts a UI [CollaborationLayout] into the UI-neutral plugin layout model.
dis.InputSharingLayout toInputLayout(CollaborationLayout layout) =>
    dis.InputSharingLayout.aligned(
      displayId: layout.displayId,
      edge: dis.InputSharingEdge.values[layout.edge.index],
      alignment: (span: layout.span, offsetMm: layout.offsetMm),
      options: (
        shortcuts: dis.InputSharingShortcuts.values[layout.shortcuts.index],
        syncClipboard: layout.syncClipboard,
        pollingRateHz: layout.pollingRateHz,
        edgeMapping:
            dis.InputSharingEdgeMapping.values[layout.edgeMapping.index],
      ),
    );

/// Converts a plugin [dis.InputSharingLayout] into the UI model.
CollaborationLayout toCollaborationLayout(dis.InputSharingLayout layout) =>
    CollaborationLayout.aligned(
      displayId: layout.displayId,
      edge: CollaborationEdge.values[layout.edge.index],
      alignment: (span: layout.span, offsetMm: layout.offsetMm),
      options: (
        shortcuts: CollaborationShortcuts.values[layout.shortcuts.index],
        syncClipboard: layout.syncClipboard,
        pollingRateHz: layout.pollingRateHz,
        edgeMapping: CollaborationEdgeMapping.values[layout.edgeMapping.index],
      ),
    );

/// Converts a plugin [dis.InputSharingPhase] into the UI enum.
CollaborationPhase toCollaborationPhase(dis.InputSharingPhase phase) =>
    CollaborationPhase.values[phase.index];

/// Converts a plugin [dis.InputSharingResult] into the UI enum.
CollaborationResult toCollaborationResult(dis.InputSharingResult result) =>
    CollaborationResult.values[result.index];

/// Converts a plugin [dis.InputSharingDisplay] record into the UI record.
CollaborationDisplay toCollaborationDisplay(dis.InputSharingDisplay display) =>
    display;

/// Converts a plugin [dis.DisplayArrangementOutcome] into the UI enum.
CollaborationDisplayWriteOutcome toWriteOutcome(
  dis.DisplayArrangementOutcome outcome,
) => switch (outcome) {
  dis.DisplayArrangementOutcome.ok => CollaborationDisplayWriteOutcome.ok,
  dis.DisplayArrangementOutcome.stale => CollaborationDisplayWriteOutcome.stale,
  dis.DisplayArrangementOutcome.invalid =>
    CollaborationDisplayWriteOutcome.invalid,
  dis.DisplayArrangementOutcome.unsupported =>
    CollaborationDisplayWriteOutcome.unsupported,
  dis.DisplayArrangementOutcome.failed =>
    CollaborationDisplayWriteOutcome.failed,
  dis.DisplayArrangementOutcome.none => CollaborationDisplayWriteOutcome.none,
};

/// Maps Full App [InputSharingRoute] explicitly onto the plugin route enum.
dis.InputSharingRoute toPluginRoute(InputSharingRoute route) => switch (route) {
  InputSharingRoute.lanOnly => dis.InputSharingRoute.lanOnly,
  InputSharingRoute.lanFirst => dis.InputSharingRoute.lanFirst,
};

/// Bridges Full App's LAN Share coordinator, AppSettings, and NetworkRuntime to
/// [dis.InputSharingBackend].
final class AppInputSharingBackendAdapter implements dis.InputSharingBackend {
  /// Creates a backend adapter borrowing [runtime]'s app-owned services.
  AppInputSharingBackendAdapter(AppRuntime runtime)
    : _settings = runtime.appSettings,
      _lan = runtime.lanShareModule.coordinator,
      _runtime = runtime.networkRuntime;

  final AppSettings _settings;
  final lan.LanReceiverCoordinator _lan;
  final NetworkRuntime _runtime;
  static const _grantStore = dis.DesktopInputSharingGrantStore(
    storageKey: 'desktop_input_sharing_grant_v1',
    presencePrefKey: 'desktop_input_sharing.has_grant',
  );

  /// Maps the current app route preference onto the plugin route enum.
  @override
  dis.InputSharingRoute get priority =>
      toPluginRoute(_settings.inputSharingRoute);

  /// Reports whether background keep-alive and auto-reconnect are enabled.
  @override
  bool get autoConnect => _settings.inputSharingAutoConnect;

  /// Emits when LAN trust state changes and saved pairings need revalidation.
  @override
  Stream<void> get pairingChanges => _lan.inputSharingTrustChanges;

  /// Emits peer IDs whose LAN discovery endpoint appeared or changed.
  @override
  Stream<String> get peerDiscoveries => _lan.inputSharingPeerDiscovered;

  /// Requests a lightweight background LAN discovery probe for input peers.
  @override
  Future<void> probeDiscovery() => _lan.probeInputSharingPeers();

  /// Updates native tray and power-nap keep-alive state via the desktop channel.
  @override
  Future<void> setKeepAliveState({
    required bool active,
    required bool reconnecting,
  }) => dis.DesktopInputSharingChannel.setKeepAliveState(
    active: active,
    reconnecting: reconnecting,
  );

  /// Reads the persisted authorization grant from secure storage.
  @override
  Future<String?> load() => _grantStore.load();

  /// Persists [value] in secure storage, or deletes the grant when `null`.
  @override
  Future<void> save(String? value) => _grantStore.save(value);

  /// Returns the peer's pairing fingerprint, activating the receiver when [activate] is true.
  @override
  Future<String?> pairing(String peerId, {required bool activate}) async {
    if (activate) await _lan.activateReceiver();
    return (await _lan.nativeTransferCoordinator?.inputSharingGrant(
      peerId,
    ))?.pairing;
  }

  /// Prepares a direct route after verifying [pairing] and optional [isCurrent] freshness.
  ///
  /// Uses [candidate] when provided; otherwise falls back to cached LAN discovery state.
  @override
  Future<bool> prepareDirect(
    String peerId,
    String pairing, {
    dis.InputLanCandidate? candidate,
    bool Function()? isCurrent,
  }) async {
    final coordinator = _lan.nativeTransferCoordinator;
    if (isCurrent?.call() == false || coordinator == null) return false;
    final grant = await coordinator.inputSharingGrant(peerId);
    if (grant == null || grant.pairing != pairing) return false;
    final discovery = candidate == null
        ? _lan.viewModel?.peerStateFor(peerId)?.discovery
        : lan.LanDiscoveredPeer(
            deviceId: peerId,
            alias: peerId,
            ip: candidate.ip,
            controlPort: candidate.port,
            os: 'unknown',
            lastSeen: DateTime.now().toUtc(),
          );
    return coordinator.prepareInputSharing(
      grant,
      discovery,
      isCurrent: isCurrent,
    );
  }

  /// Reports whether required OS desktop input permissions are currently granted.
  @override
  Future<bool> permitted() => dis.DesktopInputSharingChannel.permitted();

  /// Lists OS permission identifiers that are still missing on this host.
  @override
  Future<List<String>> missingPermissions() =>
      dis.DesktopInputSharingChannel.missingPermissions();

  /// Triggers the OS permission prompt or settings pane for [kind].
  @override
  Future<bool> requestPermission(String kind) =>
      dis.DesktopInputSharingChannel.requestPermission(kind);

  /// Enumerates connected displays, prioritizing [preferred] when supported.
  @override
  Future<List<dis.InputSharingDisplay>> displays({String? preferred}) =>
      dis.DesktopInputSharingChannel.displays(preferred: preferred);

  /// Reads bounded JPEG wallpaper thumbnails keyed by local display ID.
  @override
  Future<Map<String, Uint8List>> displayWallpapers() =>
      dis.DesktopInputSharingChannel.displayWallpapers();

  /// Reports whether the current desktop runner can rearrange OS monitors.
  @override
  Future<bool> canArrangeDisplays() =>
      dis.DesktopInputSharingChannel.canArrangeDisplays();

  /// Applies validated local OS monitor origins via the desktop runner.
  @override
  Future<dis.DisplayArrangementOutcome> applyDisplayArrangement(
    List<dis.InputDisplayOrigin> origins,
  ) => dis.DesktopInputSharingChannel.applyDisplayArrangement(origins);

  /// Confirms the pending native display arrangement snapshot.
  @override
  Future<bool> confirmDisplayArrangement() =>
      dis.DesktopInputSharingChannel.confirmDisplayArrangement();

  /// Restores the last unconfirmed native display arrangement snapshot.
  @override
  Future<dis.DisplayArrangementOutcome> revertDisplayArrangement() =>
      dis.DesktopInputSharingChannel.revertDisplayArrangement();

  /// Leases a pinned native input slot for [peerId] and attaches [layout].
  ///
  /// Returns `null` when the gateway is unavailable, [pairing] mismatches, or lease creation fails.
  @override
  Future<dis.InputSharingSlot?> attach(
    String peerId,
    String pairing,
    dis.InputSharingLayout layout,
  ) async {
    final sender = await _runtime.openCommandGateway();
    if (sender is! NetworkInputSharingGateway) return null;
    final grant = await _lan.nativeTransferCoordinator?.inputSharingGrant(
      peerId,
    );
    if (grant == null || grant.pairing != pairing) return null;
    final lease = (sender as NetworkInputSharingGateway).createInputLease(
      peerId,
      grant.pinnedKeys,
    );
    if (lease == null) return null;
    final service = _lan.transferService;
    return dis.DesktopInputSharingSlot.attach(
      lease,
      layout,
      allowedNetworks: [
        for (final network in _lan.appSettings.allowedNetworks) network.cidr,
      ],
      controlPort: service != null && service.isListening
          ? service.activePort
          : 0,
    );
  }
}

/// Bridges Full App's LAN Share coordinator to the plugin clipboard transport.
final class AppInputSharingClipboardLanAdapter
    implements dis.InputSharingClipboardTransport {
  /// Creates a transport borrowing [runtime]'s LAN receiver coordinator.
  AppInputSharingClipboardLanAdapter(AppRuntime runtime)
    : _lan = runtime.lanShareModule.coordinator;

  final lan.LanReceiverCoordinator _lan;

  /// Forwards incoming clipboard text sync events from the LAN coordinator.
  @override
  Stream<dis.ClipboardSyncEvent> get incomingText =>
      _lan.incomingClipboardSyncStream;

  /// Projects incoming LAN collaboration media events into plugin payloads.
  @override
  Stream<dis.CollaborationMediaPayload> get incomingMedia =>
      _lan.incomingCollaborationMediaStream.map(
        // Project LAN media events into plugin clipboard payloads.
        (event) => (
          peerId: event.peerId,
          kind: event.kind == lan.LanCollaborationMediaKind.image
              ? dis.ClipboardContentKind.image
              : dis.ClipboardContentKind.files,
          paths: event.paths,
        ),
      );

  /// Forwards incoming edge drag-offer events from the LAN coordinator.
  @override
  Stream<dis.DragOfferEvent> get incomingDragOffers =>
      _lan.incomingDragOfferStream;

  /// Sends clipboard [text] to [peerId] over the LAN transport.
  @override
  Future<bool> sendText(String peerId, String text) =>
      _lan.sendClipboardSync(peerId, text);

  /// Sends PNG image bytes to [peerId] over the LAN transport.
  @override
  Future<bool> sendImage(String peerId, Uint8List pngBytes) =>
      _lan.sendCollaborationImage(peerId, pngBytes);

  /// Sends local file [paths] to [peerId], tagging edge-drag transfers via [isDrag].
  @override
  Future<bool> sendFiles(
    String peerId,
    List<String> paths, {
    bool isDrag = false,
  }) => _lan.sendCollaborationFiles(peerId, paths, isDrag: isDrag);

  /// Publishes a lazy drag-promise offer for local file [paths] to [peerId].
  @override
  Future<bool> sendDragOffer(String peerId, List<String> paths) =>
      _lan.sendDragOffer(peerId, paths);

  /// Downloads one offered drag file into [targetPath] via the LAN coordinator.
  @override
  Future<bool> fetchDragOfferFile({
    required String offerId,
    required int fileIndex,
    required String targetPath,
  }) => _lan.fetchDragOfferFile(
    offerId: offerId,
    fileIndex: fileIndex,
    targetPath: targetPath,
  );
}

/// Adapts [dis.InputSharingCoordinator] to the UI [CollaborationPort] contract.
final class CollaborationPortAdapter extends ChangeNotifier
    implements CollaborationPort {
  /// Creates a UI adapter forwarding state notifications from [_coordinator].
  CollaborationPortAdapter(this._coordinator) {
    _coordinator.addListener(notifyListeners);
  }

  final dis.InputSharingCoordinator _coordinator;

  /// Returns the collaboration lifecycle phase mapped for [peerId].
  @override
  CollaborationPhase phaseFor(String peerId) =>
      toCollaborationPhase(_coordinator.phaseFor(peerId));

  /// Reports whether [peerId] is currently waiting to reconnect.
  @override
  bool reconnectingFor(String peerId) => _coordinator.reconnectingFor(peerId);

  /// Reports whether [peerId] has a local layout edit awaiting peer sync.
  @override
  bool layoutSyncPendingFor(String peerId) =>
      _coordinator.layoutSyncPendingFor(peerId);

  /// Reports whether [peerId] is currently online over LAN or active session.
  @override
  bool peerOnlineFor(String peerId) => _coordinator.peerOnlineFor(peerId);

  /// Displays live edge alignment bars on this host and [peerId].
  @override
  Future<void> previewEdgeHighlight(
    String peerId,
    CollaborationLayout layout,
  ) => _coordinator.previewEdgeHighlight(peerId, toInputLayout(layout));

  /// Clears live edge alignment bars locally and on [peerId].
  @override
  Future<void> clearEdgeHighlight(String peerId) =>
      _coordinator.clearEdgeHighlight(peerId);

  /// Projects any unconfirmed local OS display arrangement transaction.
  @override
  CollaborationPendingArrangement? get pendingDisplayArrangement {
    final pending = _coordinator.pendingDisplayArrangement;
    if (pending == null) return null;
    return (
      peerId: pending.peerId,
      expiresAt: pending.expiresAt,
      layoutChanged: pending.layoutChanged,
    );
  }

  /// Loads display, authorization, and permission settings mapped for [peerId].
  @override
  Future<CollaborationSettings> settings(String peerId) async {
    final snap = await _coordinator.settings(peerId);
    return (
      displays: [for (final d in snap.displays) toCollaborationDisplay(d)],
      layout: snap.layout == null ? null : toCollaborationLayout(snap.layout!),
      peerDisplay: snap.peerDisplay,
      displayWallpapers: snap.displayWallpapers,
      peerWallpaper: snap.peerWallpaper,
      authorized: snap.authorized,
      permitted: snap.permitted,
      missing: snap.missing,
      canArrangeLocalDisplays: snap.canArrangeDisplays,
    );
  }

  /// Requests the OS permission identified by [kind] through the coordinator.
  @override
  Future<bool> requestPermission(String kind) =>
      _coordinator.requestPermission(kind);

  /// Authorizes input sharing with [peerId] using [layout] without dialing yet.
  @override
  Future<CollaborationResult> authorize(
    String peerId,
    CollaborationLayout layout,
  ) async => toCollaborationResult(
    await _coordinator.authorize(peerId, toInputLayout(layout)),
  );

  /// Starts or updates an input sharing session with [peerId] using [layout].
  @override
  Future<CollaborationResult> start(
    String peerId,
    CollaborationLayout layout,
  ) async => toCollaborationResult(
    await _coordinator.start(peerId, toInputLayout(layout)),
  );

  /// Reports whether Bluetooth fallback transport is currently enabled.
  @override
  bool get bluetoothEnabled => _coordinator.bluetoothEnabled;

  /// Pairs over Bluetooth if needed and starts sharing with [peerId].
  @override
  Future<CollaborationResult> pairAndStart(
    String peerId,
    CollaborationLayout layout,
  ) async => toCollaborationResult(
    await _coordinator.pairAndStart(peerId, toInputLayout(layout)),
  );

  /// Applies validated local OS monitor origins with 15-second auto-revert.
  @override
  Future<CollaborationDisplayWriteOutcome> applyDisplayArrangement(
    String peerId,
    List<CollaborationDisplayOrigin> origins,
  ) async => toWriteOutcome(
    await _coordinator.applyDisplayArrangement(peerId, origins),
  );

  /// Confirms the pending local OS display arrangement transaction.
  @override
  Future<bool> confirmDisplayArrangement(String peerId) =>
      _coordinator.confirmDisplayArrangement(peerId);

  /// Reverts the unconfirmed local OS display arrangement transaction.
  @override
  Future<CollaborationDisplayWriteOutcome> revertDisplayArrangement() async =>
      toWriteOutcome(await _coordinator.revertDisplayArrangement());

  /// Stops active sharing for [peerId] while retaining its authorization grant.
  @override
  Future<void> stop(String peerId) => _coordinator.stop(peerId);

  /// Revokes authorization and stops any active sharing session for [peerId].
  @override
  Future<void> revoke(String peerId) => _coordinator.revoke(peerId);

  /// Detaches the listener from the borrowed coordinator without closing it.
  @override
  void dispose() {
    _coordinator.removeListener(notifyListeners);
    super.dispose();
  }
}
