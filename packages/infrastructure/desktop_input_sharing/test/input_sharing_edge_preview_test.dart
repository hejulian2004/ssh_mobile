// Covers dual-host edge alignment bar previews, peer online checks, and channel helpers.
import 'dart:async';
import 'dart:typed_data';

import 'package:desktop_input_sharing/desktop_input_sharing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Exercises edge alignment preview sync, peer online checks, and channel calls.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'peerOnlineFor reflects provider and previewEdgeHighlight throttles opposite-edge payloads',
    () async {
      final backend = _PreviewBackend();
      final coordinator = InputSharingCoordinator(backend: backend);
      var online = false;
      coordinator.isPeerOnlineProvider = (peerId) => peerId == 'peer' && online;
      final localShown = <({String? id, int edge, int low, int high})>[];
      var localHides = 0;
      coordinator.showLocalEdgeHighlight = (id, edge, span, durationMs) async {
        localShown.add((id: id, edge: edge, low: span.low, high: span.high));
      };
      coordinator.hideLocalEdgeHighlight = () async => localHides++;
      final sent = <Map<String, Object>>[];
      coordinator.sendEdgePreview = (peerId, payload) async {
        sent.add(payload);
        return true;
      };

      expect(coordinator.peerOnlineFor('peer'), isFalse);
      online = true;
      expect(coordinator.peerOnlineFor('peer'), isTrue);

      for (final (edge, expectedOpposite) in [
        (InputSharingEdge.left, InputSharingEdge.right.index),
        (InputSharingEdge.right, InputSharingEdge.left.index),
        (InputSharingEdge.top, InputSharingEdge.bottom.index),
        (InputSharingEdge.bottom, InputSharingEdge.top.index),
      ]) {
        sent.clear();
        await coordinator.previewEdgeHighlight(
          'peer',
          InputSharingLayout.aligned(
            displayId: 'mac',
            edge: edge,
            alignment: (span: (low: 0, high: 65535), offsetMm: 25),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(sent, hasLength(1));
        expect(sent.single['active'], isTrue);
        expect(sent.single['edge'], expectedOpposite);
        expect(sent.single['offsetMm'], -25);
        expect(sent.single['peerWidthMm'], 291);
        expect(sent.single['peerHeightMm'], 189);
      }
      expect(localShown, hasLength(4));

      await coordinator.clearEdgeHighlight('peer');
      expect(localHides, 1);
      expect(sent.last['active'], isFalse);

      await coordinator.close();
    },
  );

  test(
    'receiveEdgePreview validates trust/payloads and computes symmetric physical span',
    () async {
      final backend = _PreviewBackend(
        fixtureDisplays: const [
          (
            id: 'win27',
            label: 'AOC 27',
            x: 0,
            y: 0,
            width: 1920,
            height: 1080,
            widthMm: 597,
            heightMm: 336,
            isPrimary: true,
          ),
        ],
      );
      final coordinator = InputSharingCoordinator(backend: backend);
      final shown = <({String? id, int edge, int low, int high, int ms})>[];
      var hides = 0;
      coordinator.showLocalEdgeHighlight = (id, edge, span, durationMs) async {
        shown.add((
          id: id,
          edge: edge,
          low: span.low,
          high: span.high,
          ms: durationMs,
        ));
      };
      coordinator.hideLocalEdgeHighlight = () async => hides++;

      // Untrusted peer is rejected fail-closed.
      backend.knownPairing = null;
      expect(
        await coordinator.receiveEdgePreview('stranger', const {
          'active': true,
          'edge': 3,
          'offsetMm': 0,
          'peerWidthMm': 291,
          'peerHeightMm': 189,
        }),
        isFalse,
      );

      // Trusted peer with malformed fields is rejected.
      backend.knownPairing = 'pair-1';
      expect(
        await coordinator.receiveEdgePreview('peer', const {'active': 'yes'}),
        isFalse,
      );
      expect(
        await coordinator.receiveEdgePreview('peer', const {
          'active': true,
          'edge': 99,
          'offsetMm': 0,
          'peerWidthMm': 291,
          'peerHeightMm': 189,
        }),
        isFalse,
      );

      // Valid active preview renders the 291mm span centered on the 597mm monitor.
      expect(
        await coordinator.receiveEdgePreview('peer', const {
          'active': true,
          'edge': 3,
          'offsetMm': 0,
          'peerWidthMm': 291,
          'peerHeightMm': 189,
          'durationMs': 1800,
        }),
        isTrue,
      );
      expect(shown, hasLength(1));
      expect(shown.single.id, 'win27');
      expect(shown.single.edge, 3);
      expect(shown.single.low, greaterThan(15000));
      expect(shown.single.high, lessThan(50000));
      expect(shown.single.ms, 1800);

      // Active=false hides immediately.
      expect(
        await coordinator.receiveEdgePreview('peer', const {'active': false}),
        isTrue,
      );
      expect(hides, 1);

      await coordinator.close();
    },
  );

  test(
    'DesktopInputSharingChannel invokes edge highlight and wallpaper methods safely',
    () async {
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(DesktopInputSharingChannel.channel, (
        call,
      ) async {
        calls.add(call);
        if (call.method == 'displayWallpapers') {
          return <String, Object?>{
            'd1': Uint8List.fromList([1, 2, 3]),
            '': Uint8List.fromList([4]),
            'bad': 'not-bytes',
          };
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          DesktopInputSharingChannel.channel,
          null,
        ),
      );

      final thumbs = await DesktopInputSharingChannel.displayWallpapers();
      expect(thumbs.keys, ['d1']);
      expect(thumbs['d1'], Uint8List.fromList([1, 2, 3]));

      await DesktopInputSharingChannel.showEdgeHighlight(
        displayId: 'd1',
        edge: 3,
        span: (low: 1000, high: 50000),
        durationMs: 1500,
      );
      await DesktopInputSharingChannel.hideEdgeHighlight();
      expect(calls.map((c) => c.method), [
        'displayWallpapers',
        'showEdgeHighlight',
        'hideEdgeHighlight',
      ]);

      // PlatformException falls back cleanly without throwing.
      messenger.setMockMethodCallHandler(
        DesktopInputSharingChannel.channel,
        (call) async => throw PlatformException(code: 'err'),
      );
      expect(await DesktopInputSharingChannel.displayWallpapers(), isEmpty);
      await DesktopInputSharingChannel.showEdgeHighlight(
        edge: 1,
        span: (low: 0, high: 65535),
      );
      await DesktopInputSharingChannel.hideEdgeHighlight();
    },
  );
}

final class _PreviewBackend implements InputSharingBackend {
  _PreviewBackend({
    this.fixtureDisplays = const [
      (
        id: 'mac',
        label: 'Built-in',
        x: 0,
        y: 0,
        width: 1470,
        height: 956,
        widthMm: 291,
        heightMm: 189,
        isPrimary: true,
      ),
    ],
  });

  final List<InputSharingDisplay> fixtureDisplays;
  String? knownPairing = 'pair-1';
  String? stored;

  /// Uses LAN-first routing in this fixture.
  @override
  InputSharingRoute get priority => InputSharingRoute.lanFirst;

  /// Disables auto-connect keep-alive in this fixture.
  @override
  bool get autoConnect => false;

  /// Emits no pairing change events.
  @override
  Stream<void> get pairingChanges => const Stream<void>.empty();

  /// Emits no discovery change events.
  @override
  Stream<String> get peerDiscoveries => const Stream<String>.empty();

  /// No-op discovery probe.
  @override
  Future<void> probeDiscovery() async {}

  /// No-op tray keep-alive state update.
  @override
  Future<void> setKeepAliveState({
    required bool active,
    required bool reconnecting,
  }) async {}

  /// Returns stored serialized grant data.
  @override
  Future<String?> load() async => stored;

  /// Persists serialized grant data in memory.
  @override
  Future<void> save(String? value) async => stored = value;

  /// Returns the configured pairing token for [peerId].
  @override
  Future<String?> pairing(String peerId, {required bool activate}) async =>
      knownPairing;

  /// Accepts direct route preparation.
  @override
  Future<bool> prepareDirect(
    String peerId,
    String pairing, {
    InputLanCandidate? candidate,
    bool Function()? isCurrent,
  }) async => true;

  /// Reports OS input permissions as granted.
  @override
  Future<bool> permitted() async => true;

  /// Reports no missing permissions.
  @override
  Future<List<String>> missingPermissions() async => const [];

  /// Grants permission requests immediately.
  @override
  Future<bool> requestPermission(String kind) async => true;

  /// Returns the configured fixture monitors.
  @override
  Future<List<InputSharingDisplay>> displays({String? preferred}) async =>
      fixtureDisplays;

  /// Returns no wallpaper thumbnails in this fixture.
  @override
  Future<Map<String, Uint8List>> displayWallpapers() async => const {};

  /// Disables OS display arrangement in this fixture.
  @override
  Future<bool> canArrangeDisplays() async => false;

  /// Reports display arrangement as unsupported.
  @override
  Future<DisplayArrangementOutcome> applyDisplayArrangement(
    List<InputDisplayOrigin> origins,
  ) async => DisplayArrangementOutcome.unsupported;

  /// Reports no pending arrangement to confirm.
  @override
  Future<bool> confirmDisplayArrangement() async => false;

  /// Reports no pending arrangement to revert.
  @override
  Future<DisplayArrangementOutcome> revertDisplayArrangement() async =>
      DisplayArrangementOutcome.none;

  /// Returns no native slot in this preview-only fixture.
  @override
  Future<InputSharingSlot?> attach(
    String peerId,
    String pairing,
    InputSharingLayout layout,
  ) async => null;
}
