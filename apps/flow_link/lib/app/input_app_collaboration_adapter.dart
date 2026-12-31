// Flow Link collaboration adapter connecting the shared desktop_input_sharing
// plugin to LAN Share pairing/discovery and CollaborationPage UI.

import 'dart:async';

import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_lan_share/feature_lan_share.dart' as lan;
import 'package:flutter/foundation.dart';
import 'package:network_transport/network_transport.dart';

import 'input_app_collaboration_mappers.dart';
import 'input_app_settings.dart';

export 'input_app_collaboration_mappers.dart';

/// Flow Link backend bridging [InputAppSettings], [lan.LanReceiverCoordinator],
/// and [NetworkRuntime] into [dis.InputSharingBackend].
final class FlowLinkInputBackend implements dis.InputSharingBackend {
  /// Creates a backend borrowing [settings], [lanCoordinator], and [networkRuntime].
  FlowLinkInputBackend({
    required this._settings,
    required lan.LanReceiverCoordinator lanCoordinator,
    required NetworkRuntime networkRuntime,
    dis.DesktopInputSharingGrantStore? grantStore,
  }) : _lan = lanCoordinator,
       _runtime = networkRuntime,
       _grantStore =
           grantStore ??
           dis.DesktopInputSharingGrantStore(
             storageKey: flowLinkAppIdentity.grantStorageKey,
             presencePrefKey: flowLinkAppIdentity.grantPresencePrefKey,
           );

  final InputAppSettings _settings;
  final lan.LanReceiverCoordinator _lan;
  final NetworkRuntime _runtime;
  final dis.DesktopInputSharingGrantStore _grantStore;

  /// Returns the user's configured transport route preference.
  @override
  dis.InputSharingRoute get priority => _settings.routePriority;

  /// Returns whether background keep-alive auto-reconnect is enabled.
  @override
  bool get autoConnect => _settings.autoConnect;

  /// Broadcasts trust/pairing mutations that affect active input grants.
  @override
  Stream<void> get pairingChanges => _lan.inputSharingTrustChanges;

  /// Broadcasts peer IDs discovered over LAN for immediate reconnect checks.
  @override
  Stream<String> get peerDiscoveries => _lan.inputSharingPeerDiscovered;

  /// Triggers a fresh LAN discovery sweep for input-sharing peers.
  @override
  Future<void> probeDiscovery() => _lan.probeInputSharingPeers();

  /// Updates the native runner tray/keep-alive indicator state.
  @override
  Future<void> setKeepAliveState({
    required bool active,
    required bool reconnecting,
  }) => dis.DesktopInputSharingChannel.setKeepAliveState(
    active: active,
    reconnecting: reconnecting,
  );

  /// Loads the persisted serialized input-sharing grant, if present.
  @override
  Future<String?> load() => _grantStore.load();

  /// Persists or clears the serialized input-sharing grant.
  @override
  Future<void> save(String? value) => _grantStore.save(value);

  /// Activates the LAN receiver when requested and returns the peer's pairing token.
  @override
  Future<String?> pairing(String peerId, {required bool activate}) async {
    if (activate) await _lan.activateReceiver();
    return (await _lan.nativeTransferCoordinator?.inputSharingGrant(
      peerId,
    ))?.pairing;
  }

  /// Prepares a direct transport connection for [peerId] if the grant still matches.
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

  /// Reports whether all required host OS input permissions are granted.
  @override
  Future<bool> permitted() => dis.DesktopInputSharingChannel.permitted();

  /// Lists missing host OS input permission identifiers (e.g. `listen`, `post`).
  @override
  Future<List<String>> missingPermissions() =>
      dis.DesktopInputSharingChannel.missingPermissions();

  /// Prompts the OS permission flow for [kind].
  @override
  Future<bool> requestPermission(String kind) =>
      dis.DesktopInputSharingChannel.requestPermission(kind);

  /// Enumerates local displays, optionally prioritizing [preferred].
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

  /// Attaches a native input-sharing lease bound to [peerId]'s pinned keys.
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
        for (final network in _settings.allowedNetworks) network.cidr,
      ],
      controlPort: service != null && service.isListening
          ? service.activePort
          : 0,
    );
  }
}

/// Adapts [lan.LanReceiverCoordinator] to the plugin clipboard transport port.
final class FlowLinkClipboardTransport
    implements dis.InputSharingClipboardTransport {
  /// Creates a transport borrowing [_lan].
  const FlowLinkClipboardTransport(this._lan);

  final lan.LanReceiverCoordinator _lan;

  /// Receives incoming synchronized clipboard text from paired peers.
  @override
  Stream<dis.ClipboardSyncEvent> get incomingText =>
      _lan.incomingClipboardSyncStream;

  /// Receives incoming image and file clipboard payloads from paired peers.
  @override
  Stream<dis.CollaborationMediaPayload> get incomingMedia =>
      _lan.incomingCollaborationMediaStream.map(
        // Project LAN media events into UI-neutral clipboard payloads.
        (event) => (
          peerId: event.peerId,
          kind: event.kind == lan.LanCollaborationMediaKind.image
              ? dis.ClipboardContentKind.image
              : dis.ClipboardContentKind.files,
          paths: event.paths,
        ),
      );

  /// Receives incoming edge drag-and-drop file offers from paired peers.
  @override
  Stream<dis.DragOfferEvent> get incomingDragOffers =>
      _lan.incomingDragOfferStream;

  /// Sends synchronized clipboard text to [peerId].
  @override
  Future<bool> sendText(String peerId, String text) =>
      _lan.sendClipboardSync(peerId, text);

  /// Sends a PNG clipboard image payload to [peerId].
  @override
  Future<bool> sendImage(String peerId, Uint8List pngBytes) =>
      _lan.sendCollaborationImage(peerId, pngBytes);

  /// Sends local file paths to [peerId] for clipboard or drag transfer.
  @override
  Future<bool> sendFiles(
    String peerId,
    List<String> paths, {
    bool isDrag = false,
  }) => _lan.sendCollaborationFiles(peerId, paths, isDrag: isDrag);

  /// Advertises a lazy drag-and-drop file offer to [peerId].
  @override
  Future<bool> sendDragOffer(String peerId, List<String> paths) =>
      _lan.sendDragOffer(peerId, paths);

  /// Fetches one offered drag-and-drop file into [targetPath].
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

/// Owns Flow Link's single [dis.InputSharingCoordinator], clipboard sync,
/// journal, and UI [CollaborationPort] bridge.
final class FlowLinkCollaborationController extends ChangeNotifier
    implements CollaborationPort {
  /// Creates the controller bound to [settings], [lanCoordinator], and
  /// [networkRuntime], with optional [grantStore] override for tests.
  FlowLinkCollaborationController({
    required InputAppSettings settings,
    required lan.LanReceiverCoordinator lanCoordinator,
    required NetworkRuntime networkRuntime,
    dis.DesktopInputSharingGrantStore? grantStore,
  }) : _settings = settings,
       _lan = lanCoordinator,
       _lastAutoConnect = settings.autoConnect,
       _lastRoute = settings.routePriority,
       _clipboard = dis.DesktopInputSharingClipboard(
         transport: FlowLinkClipboardTransport(lanCoordinator),
       ) {
    unawaited(
      dis.DesktopInputSharingChannel.configureIdentity(flowLinkAppIdentity),
    );
    _coordinator = dis.InputSharingCoordinator(
      backend: FlowLinkInputBackend(
        settings: settings,
        lanCoordinator: lanCoordinator,
        networkRuntime: networkRuntime,
        grantStore: grantStore,
      ),
      clipboardSync: dis.InputSharingClipboardSync(port: _clipboard),
    );
    _coordinator.addListener(notifyListeners);
    _coordinator.localDeviceIdProvider = () =>
        lanCoordinator.discoveryService?.currentDeviceId ??
        lanCoordinator.transferService?.currentDeviceId;
    _coordinator.sendLayout = lanCoordinator.sendInputLayout;
    lanCoordinator.onInputLayout = _coordinator.receiveLayout;
    lanCoordinator.onReadLocalInputDisplay = _coordinator.readLocalDisplaySize;
    lanCoordinator.onInputPeerDisplay = _coordinator.receivePeerDisplay;
    _coordinator.sendWallpaper = lanCoordinator.sendInputWallpaper;
    lanCoordinator.onInputWallpaper = _coordinator.receiveWallpaper;
    lanCoordinator.onReadLocalInputWallpaper = _coordinator.readLocalWallpaper;
    _coordinator.isPeerOnlineProvider = lanCoordinator.isPeerOnline;
    _coordinator.sendEdgePreview = lanCoordinator.sendInputEdgePreview;
    lanCoordinator.onInputEdgePreview = _coordinator.receiveEdgePreview;
    _clipboard.onTrayToggleSharing = (choose) async {
      final result = await _coordinator.toggleSaved(chooseBluetooth: choose);
      return result == dis.InputSharingResult.ok;
    };
    _clipboard.onTrayStopSharing = _coordinator.stopSaved;
    _clipboard.onTrayRetrySharing = _coordinator.retrySaved;
    _coordinator.onFailure = (failure) => onFailure?.call(failure);
    _coordinator.onDiagnostic = _journal.record;
    _settings.addListener(_onSettingsChanged);
  }

  final InputAppSettings _settings;
  final lan.LanReceiverCoordinator _lan;

  /// Optional UI listener invoked when an active session fails unexpectedly.
  void Function(dis.InputSharingFailure failure)? onFailure;
  final _journal = dis.InputSharingJournal(
    subdirectory: flowLinkAppIdentity.journalSubdirectory,
    sample: dis.DesktopInputSharingChannel.readMotionStats,
  );
  final dis.DesktopInputSharingClipboard _clipboard;
  late final dis.InputSharingCoordinator _coordinator;
  bool _lastAutoConnect;
  dis.InputSharingRoute _lastRoute;
  bool _disposed = false;

  /// Propagates dynamic auto-connect and route priority changes immediately.
  void _onSettingsChanged() {
    if (_settings.autoConnect == _lastAutoConnect &&
        _settings.routePriority == _lastRoute) {
      return;
    }
    _lastAutoConnect = _settings.autoConnect;
    _lastRoute = _settings.routePriority;
    _coordinator.onSettingsChanged();
  }

  /// Restores the saved grant and starts background keep-alive when enabled.
  Future<void> restore() async {
    if (dis.DesktopInputSharingChannel.supported) await _journal.prune();
    await _coordinator.restore();
  }

  /// Releases coordinator, clipboard callbacks, journal, and listener state.
  Future<void> close() async {
    if (_disposed) return;
    _disposed = true;
    _settings.removeListener(_onSettingsChanged);
    _coordinator.removeListener(notifyListeners);
    if (_lan.onInputLayout == _coordinator.receiveLayout) {
      _lan.onInputLayout = null;
      _lan.onReadLocalInputDisplay = null;
      _lan.onInputPeerDisplay = null;
    }
    if (_lan.onInputWallpaper == _coordinator.receiveWallpaper) {
      _lan.onInputWallpaper = null;
      _lan.onReadLocalInputWallpaper = null;
    }
    if (_lan.onInputEdgePreview == _coordinator.receiveEdgePreview) {
      _lan.onInputEdgePreview = null;
    }
    try {
      await _coordinator.close();
    } finally {
      await Future.wait([_clipboard.close(), _journal.close()]);
      super.dispose();
    }
  }

  /// Returns the projected collaboration phase for [peerId].
  @override
  CollaborationPhase phaseFor(String peerId) =>
      toUiPhase(_coordinator.phaseFor(peerId));

  /// Returns true while keep-alive is actively reconnecting to [peerId].
  @override
  bool reconnectingFor(String peerId) => _coordinator.reconnectingFor(peerId);

  /// Returns true when [peerId] has a local layout edit awaiting peer sync.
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
  ) => _coordinator.previewEdgeHighlight(peerId, toPluginLayout(layout));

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

  /// Loads current displays, layout, grant, and permission state for [peerId].
  @override
  Future<CollaborationSettings> settings(String peerId) async {
    final snap = await _coordinator.settings(peerId);
    return (
      displays: snap.displays,
      layout: snap.layout == null ? null : toUiLayout(snap.layout!),
      peerDisplay: snap.peerDisplay,
      displayWallpapers: snap.displayWallpapers,
      peerWallpaper: snap.peerWallpaper,
      authorized: snap.authorized,
      permitted: snap.permitted,
      missing: snap.missing,
      canArrangeLocalDisplays: snap.canArrangeDisplays,
    );
  }

  /// Requests the OS input permission identified by [kind].
  @override
  Future<bool> requestPermission(String kind) =>
      _coordinator.requestPermission(kind);

  /// Authorizes [peerId] with [layout] without starting an active session.
  @override
  Future<CollaborationResult> authorize(
    String peerId,
    CollaborationLayout layout,
  ) async =>
      toUiResult(await _coordinator.authorize(peerId, toPluginLayout(layout)));

  /// Starts keyboard/mouse sharing with [peerId] using [layout].
  @override
  Future<CollaborationResult> start(
    String peerId,
    CollaborationLayout layout,
  ) async =>
      toUiResult(await _coordinator.start(peerId, toPluginLayout(layout)));

  /// Reports whether Bluetooth fallback transport is available on this host.
  @override
  bool get bluetoothEnabled => _coordinator.bluetoothEnabled;

  /// Pairs Bluetooth fallback when needed and starts sharing with [peerId].
  @override
  Future<CollaborationResult> pairAndStart(
    String peerId,
    CollaborationLayout layout,
  ) async => toUiResult(
    await _coordinator.pairAndStart(peerId, toPluginLayout(layout)),
  );

  /// Applies validated local OS monitor origins with 15-second auto-revert.
  @override
  Future<CollaborationDisplayWriteOutcome> applyDisplayArrangement(
    String peerId,
    List<CollaborationDisplayOrigin> origins,
  ) async => toUiWriteOutcome(
    await _coordinator.applyDisplayArrangement(peerId, origins),
  );

  /// Confirms the pending local OS display arrangement transaction.
  @override
  Future<bool> confirmDisplayArrangement(String peerId) =>
      _coordinator.confirmDisplayArrangement(peerId);

  /// Reverts the unconfirmed local OS display arrangement transaction.
  @override
  Future<CollaborationDisplayWriteOutcome> revertDisplayArrangement() async =>
      toUiWriteOutcome(await _coordinator.revertDisplayArrangement());

  /// Stops the active sharing session with [peerId] without removing trust.
  @override
  Future<void> stop(String peerId) => _coordinator.stop(peerId);

  /// Stops sharing and revokes the persisted grant for [peerId].
  @override
  Future<void> revoke(String peerId) => _coordinator.revoke(peerId);
}
