// Verifies multi-display drag docking, tap switching, and blocked-edge UI.
@Timeout(Duration(seconds: 30))
library;

import 'dart:typed_data';

import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Exercises CollaborationPage with two local displays plus one paired peer.
void main() {
  const builtIn = (
    id: 'builtin',
    label: 'Built-in Retina Display',
    x: 0,
    y: 0,
    width: 1470,
    height: 956,
    widthMm: 291,
    heightMm: 189,
    isPrimary: true,
  );
  const externalAbove = (
    id: 'u27',
    label: 'U27U2G6R4B',
    x: -225,
    y: -1080,
    width: 1920,
    height: 1080,
    widthMm: 597,
    heightMm: 336,
    isPrimary: false,
  );

  /// Pumps CollaborationPage on a desktop-sized viewport with the two displays.
  Future<_MultiDisplayPort> pumpPage(
    WidgetTester tester, {
    CollaborationLayout? layout,
  }) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final port = _MultiDisplayPort(
      displays: const [builtIn, externalAbove],
      layout:
          layout ??
          const CollaborationLayout(
            displayId: 'builtin',
            edge: CollaborationEdge.right,
          ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CollaborationPage(
          port: port,
          peerId: 'peer',
          peerName: 'VCC-hejulian',
        ),
      ),
    );
    await tester.pumpAndSettle();
    return port;
  }

  testWidgets('keeps gap between local monitor, selected screen, and peer', (
    tester,
  ) async {
    await pumpPage(tester);
    final u27Rect = tester.getRect(
      find.byKey(const ValueKey('arrangement_other_u27')),
    );
    final localRect = tester.getRect(
      find.byKey(const ValueKey('arrangement_local_selected')),
    );
    final peerRect = tester.getRect(
      find.byKey(const ValueKey('arrangement_peer')),
    );

    expect(u27Rect.bottom, lessThan(localRect.top - 4));
    expect(u27Rect.bottom, lessThan(peerRect.top - 4));
    expect(peerRect.left, greaterThan(localRect.right + 4));
  });

  testWidgets('dragging peer onto another local display switches target', (
    tester,
  ) async {
    final port = await pumpPage(tester);
    final peerStart = tester.getCenter(
      find.byKey(const ValueKey('arrangement_peer')),
    );
    final u27Rect = tester.getRect(
      find.byKey(const ValueKey('arrangement_other_u27')),
    );
    final dropTarget = Offset(u27Rect.right + 28, u27Rect.center.dy);

    await tester.dragFrom(peerStart, dropTarget - peerStart);
    await tester.pumpAndSettle();

    expect(
      tester.getRect(find.byKey(const ValueKey('arrangement_local_selected'))),
      isNotNull,
    );
    final selectedChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Right'),
    );
    expect(selectedChip.selected, isTrue);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(port.layout?.displayId, 'u27');
    expect(port.layout?.edge, CollaborationEdge.right);
  });

  testWidgets('tapping another local display switches selection cleanly', (
    tester,
  ) async {
    final port = await pumpPage(tester);
    await tester.tap(find.byKey(const ValueKey('arrangement_other_u27')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(port.layout?.displayId, 'u27');
    expect(port.layout?.edge, CollaborationEdge.right);
  });

  testWidgets('disables quick edge chip fully blocked by another monitor', (
    tester,
  ) async {
    await pumpPage(tester);
    final aboveChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Above'),
    );
    final rightChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Right'),
    );
    expect(aboveChip.onSelected, isNull);
    expect(rightChip.onSelected, isNotNull);
  });

  testWidgets('warns when saved layout points into a blocked edge', (
    tester,
  ) async {
    await pumpPage(
      tester,
      layout: const CollaborationLayout(
        displayId: 'builtin',
        edge: CollaborationEdge.top,
      ),
    );
    expect(
      find.textContaining('covered by another local display'),
      findsOneWidget,
    );
  });

  testWidgets('hides mode switch when platform cannot arrange local displays', (
    tester,
  ) async {
    final port = await pumpPage(tester);
    expect(find.text('Local display layout'), findsOneWidget);
    port.canArrange = false;
    port.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Local display layout'), findsNothing);
  });

  testWidgets(
    'local display mode drags secondary screen, applies, and confirms',
    (tester) async {
      final port = await pumpPage(tester);
      await tester.tap(find.text('Local display layout'));
      await tester.pumpAndSettle();

      final u27Rect = tester.getRect(
        find.byKey(const ValueKey('arrangement_other_u27')),
      );
      final u27Start = u27Rect.center;
      final localRect = tester.getRect(
        find.byKey(const ValueKey('arrangement_local_selected')),
      );
      await tester.dragFrom(
        u27Start,
        Offset(localRect.right + 100, localRect.top + u27Rect.height / 2 + 18) -
            u27Start,
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          'will automatically move to the nearest exposed edge',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Apply display layout'));
      await tester.pumpAndSettle();

      expect(port.appliedOrigins, isNotNull);
      expect(
        find.widgetWithText(FilledButton, 'Keep changes (15s)'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Keep changes (15s)'));
      await tester.pumpAndSettle();
      expect(port.confirmCalls, 1);
    },
  );

  testWidgets('leaving route while pending automatically reverts changes', (
    tester,
  ) async {
    final port = await pumpPage(tester);
    await tester.tap(find.text('Local display layout'));
    await tester.pumpAndSettle();
    final u27Start = tester.getCenter(
      find.byKey(const ValueKey('arrangement_other_u27')),
    );
    final localRect = tester.getRect(
      find.byKey(const ValueKey('arrangement_local_selected')),
    );
    await tester.dragFrom(
      u27Start,
      Offset(localRect.right + 80, localRect.center.dy) - u27Start,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply display layout'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pumpAndSettle();
    expect(port.revertCalls, 1);
  });

  testWidgets(
    'local display mode shows real display labels and locks peer edge chips',
    (tester) async {
      await pumpPage(tester);
      await tester.tap(find.text('Local display layout'));
      await tester.pumpAndSettle();

      // Selected screen shows its real physical label in local layout mode.
      expect(find.text('Built-in Retina Display'), findsWidgets);
      final rightChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Right'),
      );
      expect(rightChip.onSelected, isNull);
    },
  );

  testWidgets(
    'initial load without saved layout selects an exposed edge instead of blocked right',
    (tester) async {
      const rightBlocked = (
        id: 'extRight',
        label: 'Right Monitor',
        x: 1470,
        y: 0,
        width: 1920,
        height: 1080,
        widthMm: 597,
        heightMm: 336,
        isPrimary: false,
      );
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final port = _MultiDisplayPort(
        displays: const [builtIn, rightBlocked],
        layout: null,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: CollaborationPage(
            port: port,
            peerId: 'peer',
            peerName: 'VCC-hejulian',
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Right edge is blocked by rightBlocked, so default edge skips right.
      final leftChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Left'),
      );
      expect(leftChip.selected, isTrue);
    },
  );
}

/// Minimal CollaborationPort fake exposing a configurable display list.
final class _MultiDisplayPort extends ChangeNotifier
    implements CollaborationPort {
  _MultiDisplayPort({required this.displays, required this.layout});

  final List<CollaborationDisplay> displays;
  CollaborationLayout? layout;

  /// Notifies listening widgets after test fixture state updates.
  void refresh() => notifyListeners();

  /// Keeps Bluetooth disabled in this multi-display fixture.
  @override
  bool get bluetoothEnabled => false;

  /// Reports an idle phase so settings remain editable.
  @override
  CollaborationPhase phaseFor(String peerId) => CollaborationPhase.off;

  /// Reports no background reconnection attempts.
  @override
  bool reconnectingFor(String peerId) => false;

  /// Exposes no pending OS display arrangement by default.
  @override
  CollaborationPendingArrangement? get pendingDisplayArrangement =>
      pendingArrangement;

  /// Controls whether the fixture advertises local OS arrangement support.
  bool canArrange = true;

  /// Optional active pending arrangement exposed by this fixture.
  CollaborationPendingArrangement? pendingArrangement;

  /// Captured origins from the last apply call.
  List<CollaborationDisplayOrigin>? appliedOrigins;

  /// Counter of confirm calls.
  int confirmCalls = 0;

  /// Counter of revert calls.
  int revertCalls = 0;

  /// Records requested origins and starts a 15-second pending confirmation.
  @override
  Future<CollaborationDisplayWriteOutcome> applyDisplayArrangement(
    String peerId,
    List<CollaborationDisplayOrigin> origins,
  ) async {
    appliedOrigins = origins;
    pendingArrangement = (
      peerId: peerId,
      expiresAt: DateTime.now().add(const Duration(seconds: 15)),
      layoutChanged: true,
    );
    notifyListeners();
    return CollaborationDisplayWriteOutcome.ok;
  }

  /// Clears pending state and records confirmation.
  @override
  Future<bool> confirmDisplayArrangement(String peerId) async {
    confirmCalls++;
    pendingArrangement = null;
    notifyListeners();
    return true;
  }

  /// Clears pending state and records revert.
  @override
  Future<CollaborationDisplayWriteOutcome> revertDisplayArrangement() async {
    revertCalls++;
    pendingArrangement = null;
    notifyListeners();
    return CollaborationDisplayWriteOutcome.ok;
  }

  /// Reports no pending layout sync in this widget fixture.
  @override
  bool layoutSyncPendingFor(String peerId) => false;

  /// Reports peer online in this multi-display arrangement fixture.
  @override
  bool peerOnlineFor(String peerId) => true;

  /// No-op edge highlight preview in this arrangement fixture.
  @override
  Future<void> previewEdgeHighlight(
    String peerId,
    CollaborationLayout layout,
  ) async {}

  /// No-op edge highlight clear in this arrangement fixture.
  @override
  Future<void> clearEdgeHighlight(String peerId) async {}

  /// Returns the fixture displays and current saved layout.
  @override
  Future<CollaborationSettings> settings(String peerId) async => (
    displays: displays,
    layout: layout,
    peerDisplay: null,
    displayWallpapers: const <String, Uint8List>{},
    peerWallpaper: null,
    authorized: layout != null,
    permitted: true,
    missing: const <String>[],
    canArrangeLocalDisplays: canArrange,
  );

  /// Always grants requested permissions in this widget fixture.
  @override
  Future<bool> requestPermission(String kind) async => true;

  /// Saves [next] and notifies the listening route.
  @override
  Future<CollaborationResult> authorize(
    String peerId,
    CollaborationLayout next,
  ) async {
    layout = next;
    notifyListeners();
    return CollaborationResult.ok;
  }

  /// Accepts start requests without opening a native session.
  @override
  Future<CollaborationResult> start(
    String peerId,
    CollaborationLayout next,
  ) async => CollaborationResult.ok;

  /// Accepts Bluetooth pairing start requests in this fixture.
  @override
  Future<CollaborationResult> pairAndStart(
    String peerId,
    CollaborationLayout next,
  ) async => CollaborationResult.ok;

  /// No-op stop handler for this idle fixture.
  @override
  Future<void> stop(String peerId) async {}

  /// Clears the saved layout and notifies listeners.
  @override
  Future<void> revoke(String peerId) async {
    layout = null;
    notifyListeners();
  }
}
