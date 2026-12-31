// Unit tests for Full App desktop_input_sharing DTO mappers, backend adapter,
// clipboard LAN adapter, and CollaborationPortAdapter.
import 'dart:async';

import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_lan_share/feature_lan_share.dart' as lan;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_transport/network_transport.dart';
import 'package:ssh_mobile/app/input_sharing_desktop_adapter.dart';
import 'package:ssh_mobile/services/app_settings.dart';

import 'support/app_runtime_test_support.dart';

/// Passive realtime gateway stub for runtime harness creation.
final class _IdleRealtime extends Fake implements NetworkRealtimeGateway {
  /// Emits no realtime events.
  @override
  Stream<Never> get events => const Stream.empty();
}

/// Minimal fake slot allowing CollaborationPortAdapter.authorize to succeed.
final class _AdapterSlot implements dis.InputSharingSlot {
  /// Reports no display hot-plug change.
  @override
  bool get displayChanged => false;

  /// Returns ready phase.
  @override
  Future<dis.InputSharingPhase> phase() async => dis.InputSharingPhase.ready;

  /// No-op Bluetooth toggle.
  @override
  Future<void> enableBluetooth(bool enabled) async {}

  /// Fails Bluetooth preparation in offline unit test.
  @override
  Future<dis.BluetoothPreparation> prepareBluetooth({
    required bool choose,
  }) async => dis.BluetoothPreparation.failed;

  /// Rejects Bluetooth start in offline unit test.
  @override
  Future<bool> startBluetooth({bool selected = false}) async => false;

  /// Emits no LAN candidates.
  @override
  dis.InputLanCandidate? nextCandidate() => null;

  /// No-op ticket verification.
  @override
  void verified(int ticket) {}

  /// Rejects dial in offline unit test.
  @override
  Future<bool> start() async => false;

  /// No-op end.
  @override
  Future<void> end() async {}

  /// No-op close.
  @override
  Future<void> close() async {}
}

/// Fake plugin backend for exercising CollaborationPortAdapter end to end.
final class _AdapterBackend implements dis.InputSharingBackend {
  /// Returns default LAN-first priority.
  @override
  dis.InputSharingRoute get priority => dis.InputSharingRoute.lanFirst;

  /// Disables background auto-connect for deterministic adapter tests.
  @override
  bool get autoConnect => false;

  /// Emits no pairing changes.
  @override
  Stream<void> get pairingChanges => const Stream<void>.empty();

  /// Emits no peer discoveries.
  @override
  Stream<String> get peerDiscoveries => const Stream<String>.empty();

  /// No-op discovery probe.
  @override
  Future<void> probeDiscovery() async {}

  /// No-op keep-alive sync.
  @override
  Future<void> setKeepAliveState({
    required bool active,
    required bool reconnecting,
  }) async {}

  String? _saved;

  /// Returns persisted grant.
  @override
  Future<String?> load() async => _saved;

  /// Persists or clears grant.
  @override
  Future<void> save(String? value) async => _saved = value;

  /// Returns a fixed pairing fingerprint for adapter authorization tests.
  @override
  Future<String?> pairing(String peerId, {required bool activate}) async =>
      'pair-1';

  /// Rejects direct preflight.
  @override
  Future<bool> prepareDirect(
    String peerId,
    String pairing, {
    dis.InputLanCandidate? candidate,
    bool Function()? isCurrent,
  }) async => false;

  /// Reports permissions granted.
  @override
  Future<bool> permitted() async => true;

  /// Reports no missing permissions.
  @override
  Future<List<String>> missingPermissions() async => const [];

  /// Accepts permission requests.
  @override
  Future<bool> requestPermission(String kind) async => true;

  /// Returns a single primary display.
  @override
  Future<List<dis.InputSharingDisplay>> displays({String? preferred}) async =>
      const [
        (
          id: 'disp-1',
          label: 'Main',
          x: 0,
          y: 0,
          width: 1920,
          height: 1080,
          widthMm: 527,
          heightMm: 296,
          isPrimary: true,
        ),
      ];

  /// Returns no wallpaper thumbnails in adapter tests.
  @override
  Future<Map<String, Uint8List>> displayWallpapers() async => const {};

  /// Reports local display arrangement support.
  @override
  Future<bool> canArrangeDisplays() async => true;

  /// Returns ok when applying display origins.
  @override
  Future<dis.DisplayArrangementOutcome> applyDisplayArrangement(
    List<dis.InputDisplayOrigin> origins,
  ) async => dis.DisplayArrangementOutcome.ok;

  /// Confirms pending arrangement.
  @override
  Future<bool> confirmDisplayArrangement() async => true;

  /// Reverts pending arrangement.
  @override
  Future<dis.DisplayArrangementOutcome> revertDisplayArrangement() async =>
      dis.DisplayArrangementOutcome.ok;

  /// Returns an offline fake slot so authorize and settings paths execute.
  @override
  Future<dis.InputSharingSlot?> attach(
    String peerId,
    String pairing,
    dis.InputSharingLayout layout,
  ) async => _AdapterSlot();
}

/// Runs adapter unit tests for DTO mappers, backend, clipboard, and port.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('DTO mappers convert every layout, phase, result, and outcome', () {
    final uiLayout = CollaborationLayout(
      displayId: 'disp-1',
      edge: CollaborationEdge.left,
      span: (low: 100, high: 60000),
      options: (
        shortcuts: CollaborationShortcuts.values.last,
        syncClipboard: false,
        pollingRateHz: 500,
        edgeMapping: CollaborationEdgeMapping.values.last,
      ),
    );
    final pluginLayout = toInputLayout(uiLayout);
    final roundTrip = toCollaborationLayout(pluginLayout);
    expect(roundTrip.displayId, uiLayout.displayId);
    expect(roundTrip.edge, uiLayout.edge);
    expect(roundTrip.span, uiLayout.span);
    expect(roundTrip.shortcuts, uiLayout.shortcuts);
    expect(roundTrip.syncClipboard, uiLayout.syncClipboard);
    expect(roundTrip.pollingRateHz, uiLayout.pollingRateHz);
    expect(roundTrip.edgeMapping, uiLayout.edgeMapping);

    for (final phase in dis.InputSharingPhase.values) {
      expect(toCollaborationPhase(phase).index, phase.index);
    }
    for (final result in dis.InputSharingResult.values) {
      expect(toCollaborationResult(result).index, result.index);
    }
    for (final outcome in dis.DisplayArrangementOutcome.values) {
      expect(toWriteOutcome(outcome), isA<CollaborationDisplayWriteOutcome>());
    }
    expect(
      toPluginRoute(InputSharingRoute.lanOnly),
      dis.InputSharingRoute.lanOnly,
    );
    expect(
      toPluginRoute(InputSharingRoute.lanFirst),
      dis.InputSharingRoute.lanFirst,
    );
    const display = (
      id: 'd1',
      label: 'Desk',
      x: 0,
      y: 0,
      width: 1920,
      height: 1080,
      widthMm: 500,
      heightMm: 300,
      isPrimary: true,
    );
    expect(toCollaborationDisplay(display), display);
  });

  test(
    'CollaborationPortAdapter forwards every coordinator operation',
    () async {
      final coord = dis.InputSharingCoordinator(backend: _AdapterBackend());
      final adapter = CollaborationPortAdapter(coord);
      addTearDown(() async {
        adapter.dispose();
        await coord.close();
      });

      expect(adapter.phaseFor('peer'), CollaborationPhase.off);
      expect(adapter.reconnectingFor('peer'), isFalse);
      expect(adapter.bluetoothEnabled, isTrue);
      expect(adapter.pendingDisplayArrangement, isNull);

      final settings = await adapter.settings('peer');
      expect(settings.displays, hasLength(1));
      expect(settings.canArrangeLocalDisplays, isTrue);
      expect(await adapter.requestPermission('input'), isTrue);

      const layout = CollaborationLayout(
        displayId: 'disp-1',
        edge: CollaborationEdge.right,
      );
      expect(await adapter.authorize('peer', layout), CollaborationResult.ok);
      final authorizedSettings = await adapter.settings('peer');
      expect(authorizedSettings.layout?.displayId, 'disp-1');
      expect(await adapter.start('peer', layout), CollaborationResult.pairing);
      expect(
        await adapter.pairAndStart('peer', layout),
        CollaborationResult.pairing,
      );

      final applyOutcome = await adapter.applyDisplayArrangement('peer', const [
        (id: 'disp-1', x: 0, y: 0, width: 1920, height: 1080),
      ]);
      expect(applyOutcome, CollaborationDisplayWriteOutcome.ok);
      expect(adapter.pendingDisplayArrangement?.peerId, 'peer');
      expect(await adapter.confirmDisplayArrangement('peer'), isTrue);
      expect(
        await adapter.revertDisplayArrangement(),
        CollaborationDisplayWriteOutcome.ok,
      );

      await adapter.stop('peer');
      await adapter.revoke('peer');
    },
  );

  test(
    'AppInputSharingBackendAdapter and ClipboardLanAdapter delegate to runtime',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final harness = await newRuntimeHarness(
        networkRuntime: FakeNetworkRuntime(realtimeGateway: _IdleRealtime()),
        startPendingInitialization: false,
        disposeLogger: false,
      );
      addTearDown(harness.close);
      final runtime = await harness.createFuture;
      addTearDown(runtime.dispose);

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        dis.DesktopInputSharingChannel.channel,
        (call) async => switch (call.method) {
          'permitted' || 'requestPermission' || 'canArrangeDisplays' => true,
          'confirmDisplayArrangement' => true,
          'applyDisplayArrangement' || 'revertDisplayArrangement' => 'ok',
          'missingPermissions' => <Object?>[],
          'displays' => <Object?>[
            {
              'id': 'disp-1',
              'label': 'Main',
              'x': 0,
              'y': 0,
              'width': 1920,
              'height': 1080,
              'widthMm': 527,
              'heightMm': 296,
              'isPrimary': true,
            },
          ],
          _ => null,
        },
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          dis.DesktopInputSharingChannel.channel,
          null,
        ),
      );

      final backend = AppInputSharingBackendAdapter(runtime);
      expect(backend.priority, isA<dis.InputSharingRoute>());
      expect(backend.autoConnect, isA<bool>());
      expect(backend.pairingChanges.isBroadcast, isTrue);
      expect(backend.peerDiscoveries.isBroadcast, isTrue);
      await backend.probeDiscovery();
      await backend.setKeepAliveState(active: false, reconnecting: false);
      await runtime.lanReceiverCoordinator.peerTrustStore.save(
        lan.LanPeerTrustRecord(
          deviceId: 'peer',
          certificateFingerprint: 'ab' * 32,
          inboundAccessToken: 'in',
          outboundAccessToken: 'out',
          x25519PublicKey: Uint8List(32),
          networkIdentityPublicKey: Uint8List(32),
          origin: lan.PeerTrustOrigin.localPin,
          authorization: const lan.PeerRouteAuthorization(
            localDirect: true,
            relay: false,
          ),
          createdAt: DateTime.utc(2026),
        ),
      );
      expect(await backend.load(), isNull);
      await backend.save(null);
      final pairing = await backend.pairing('peer', activate: true);
      expect(pairing, isNotNull);
      expect(
        await backend.prepareDirect(
          'peer',
          pairing!,
          candidate: (ip: '127.0.0.1', port: 53317, ticket: 1),
        ),
        isA<bool>(),
      );
      expect(
        await backend.prepareDirect('peer', pairing, isCurrent: () => false),
        isFalse,
      );
      expect(await backend.permitted(), isTrue);
      expect(await backend.missingPermissions(), isEmpty);
      expect(await backend.requestPermission('desktop'), isTrue);
      expect(await backend.displays(), hasLength(1));
      expect(await backend.canArrangeDisplays(), isTrue);
      expect(
        await backend.applyDisplayArrangement(const [
          (id: 'disp-1', x: 0, y: 0, width: 1920, height: 1080),
        ]),
        dis.DisplayArrangementOutcome.ok,
      );
      expect(await backend.confirmDisplayArrangement(), isTrue);
      expect(
        await backend.revertDisplayArrangement(),
        dis.DisplayArrangementOutcome.ok,
      );
      expect(
        await backend.attach(
          'peer',
          'pair',
          const dis.InputSharingLayout(
            displayId: 'disp-1',
            edge: dis.InputSharingEdge.right,
          ),
        ),
        isNull,
      );

      final clipboard = AppInputSharingClipboardLanAdapter(runtime);
      expect(clipboard.incomingText.isBroadcast, isTrue);
      expect(
        clipboard.incomingMedia,
        isA<Stream<dis.CollaborationMediaPayload>>(),
      );
      expect(clipboard.incomingDragOffers.isBroadcast, isTrue);
      expect(await clipboard.sendText('peer', 'hello'), isFalse);
      expect(
        await clipboard.sendImage('peer', Uint8List.fromList([1])),
        isFalse,
      );
      expect(await clipboard.sendFiles('peer', const ['a.txt']), isFalse);
      expect(await clipboard.sendDragOffer('peer', const ['a.txt']), isFalse);
      expect(
        await clipboard.fetchDragOfferFile(
          offerId: 'o1',
          fileIndex: 0,
          targetPath: 'out.txt',
        ),
        isFalse,
      );
    },
  );
}
