// Covers role grid responsive layout, wallpaper tiles, pending sync banner, and empty display states.
import 'dart:convert';
import 'dart:typed_data';

import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_device_collaboration/src/collaboration_role_cards.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Minimal valid 1x1 PNG used to exercise wallpaper rendering without external assets.
final Uint8List _samplePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// Exercises responsive role grid, wallpapers, sync banner, and display picker.
void main() {
  testWidgets(
    'CollaborationRoleGrid switches between row and column by width',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 640,
              child: CollaborationRoleGrid(
                controlPeerCard: Text('Control'),
                allowPeerCard: Text('Allow'),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(Row), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 420,
              child: CollaborationRoleGrid(
                controlPeerCard: Text('Control'),
                allowPeerCard: Text('Allow'),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(Column), findsOneWidget);
    },
  );

  testWidgets(
    'renders wallpapers, peer physical spec, sync pending banner, display picker, and empty display state',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final port = _CoveragePort();
      await tester.pumpWidget(
        MaterialApp(
          home: CollaborationPage(
            port: port,
            peerId: 'peer',
            peerName: 'MacBook Air',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Pending sync banner and peer physical dimensions badge are shown.
      expect(
        find.textContaining('Display layout pending sync'),
        findsOneWidget,
      );
      expect(find.textContaining('MacBook Air · 13.7"'), findsOneWidget);
      // Both local and peer wallpaper Image.memory tiles render cleanly.
      expect(find.byType(Image), findsNWidgets(2));

      // Selecting another display from the dropdown updates the draft layout.
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Side Display').last);
      await tester.pumpAndSettle();
      expect(port.previewCalls, greaterThanOrEqualTo(1));

      // Empty displays list renders the fallback prompt cleanly.
      port.displays = const [];
      port.layout = null;
      port.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Select a connected display.'), findsOneWidget);
    },
  );
}

final class _CoveragePort extends ChangeNotifier implements CollaborationPort {
  List<CollaborationDisplay> displays = const [
    (
      id: 'main',
      label: 'Primary 27',
      x: 0,
      y: 0,
      width: 1920,
      height: 1080,
      widthMm: 597,
      heightMm: 336,
      isPrimary: true,
    ),
    (
      id: 'side',
      label: 'Side Display',
      x: 1920,
      y: 0,
      width: 1920,
      height: 1080,
      widthMm: 0,
      heightMm: 0,
      isPrimary: false,
    ),
  ];
  CollaborationLayout? layout = const CollaborationLayout(
    displayId: 'main',
    edge: CollaborationEdge.bottom,
  );
  int previewCalls = 0;

  /// Notifies the route to reload settings.
  void refresh() => notifyListeners();

  /// Disables Bluetooth controls in this fixture.
  @override
  bool get bluetoothEnabled => false;

  /// No pending local OS arrangement transaction.
  @override
  CollaborationPendingArrangement? get pendingDisplayArrangement => null;

  /// Reports an idle sharing phase.
  @override
  CollaborationPhase phaseFor(String peerId) => CollaborationPhase.off;

  /// Reports no background reconnect attempt.
  @override
  bool reconnectingFor(String peerId) => false;

  /// Exposes pending layout sync banner for verification.
  @override
  bool layoutSyncPendingFor(String peerId) => true;

  /// Reports the paired peer as online.
  @override
  bool peerOnlineFor(String peerId) => true;

  /// Records edge alignment preview requests.
  @override
  Future<void> previewEdgeHighlight(
    String peerId,
    CollaborationLayout layout,
  ) async {
    previewCalls++;
  }

  /// No-op edge preview clear.
  @override
  Future<void> clearEdgeHighlight(String peerId) async {}

  /// Returns fixture displays, peer dimensions, and sample wallpaper bytes.
  @override
  Future<CollaborationSettings> settings(String peerId) async => (
    displays: displays,
    layout: layout,
    peerDisplay: (widthMm: 291, heightMm: 189),
    displayWallpapers: {'main': _samplePng},
    peerWallpaper: _samplePng,
    authorized: layout != null,
    permitted: true,
    missing: const <String>[],
    canArrangeLocalDisplays: false,
  );

  /// Grants requested permissions immediately.
  @override
  Future<bool> requestPermission(String kind) async => true;

  /// Stores the authorized layout.
  @override
  Future<CollaborationResult> authorize(
    String peerId,
    CollaborationLayout next,
  ) async {
    layout = next;
    return CollaborationResult.ok;
  }

  /// Accepts session start requests.
  @override
  Future<CollaborationResult> start(
    String peerId,
    CollaborationLayout next,
  ) async => CollaborationResult.ok;

  /// Accepts Bluetooth pair-and-start requests.
  @override
  Future<CollaborationResult> pairAndStart(
    String peerId,
    CollaborationLayout next,
  ) async => CollaborationResult.ok;

  /// Accepts local display arrangement writes.
  @override
  Future<CollaborationDisplayWriteOutcome> applyDisplayArrangement(
    String peerId,
    List<CollaborationDisplayOrigin> origins,
  ) async => CollaborationDisplayWriteOutcome.ok;

  /// Confirms pending local display arrangements.
  @override
  Future<bool> confirmDisplayArrangement(String peerId) async => true;

  /// Reverts pending local display arrangements.
  @override
  Future<CollaborationDisplayWriteOutcome> revertDisplayArrangement() async =>
      CollaborationDisplayWriteOutcome.ok;

  /// No-op session stop.
  @override
  Future<void> stop(String peerId) async {}

  /// No-op grant revocation.
  @override
  Future<void> revoke(String peerId) async {}
}
