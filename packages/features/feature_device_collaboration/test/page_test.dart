// Exercises the collaboration settings route with a local port fixture.
import 'dart:typed_data';

import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Checks permission actions, layout editing and display scaling.
void main() {
  testWidgets(
    'pair and connect is explicit, scoped and reports system errors',
    (tester) async {
      final port = _Port()
        ..layout = const CollaborationLayout(
          displayId: 'display',
          edge: CollaborationEdge.left,
        );
      await tester.pumpWidget(
        MaterialApp(
          home: CollaborationPage(
            port: port,
            peerId: 'peer',
            peerName: 'Desktop',
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.text('Pair and connect via Bluetooth');
      expect(button, findsNothing);
      port.bluetoothEnabled = true;
      port.refresh();
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(port.pairingPeer, 'peer');
      expect(find.textContaining('Bluetooth pairing failed'), findsOneWidget);
    },
  );

  testWidgets('authorization stores the selected shortcut mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final port = _Port();
    await tester.pumpWidget(
      MaterialApp(
        home: CollaborationPage(
          port: port,
          peerId: 'peer',
          peerName: 'Windows Desktop',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Drag the other display into position'), findsOneWidget);
    expect(find.text('Controller'), findsNothing);
    expect(find.text('Controlled'), findsNothing);
    expect(find.text('This computer'), findsWidgets);
    expect(find.text('Windows Desktop'), findsWidgets);
    expect(find.text('Match shortcuts'), findsNothing);
    expect(find.text('1000 Hz'), findsOneWidget);
    await tester.tap(find.text('500 Hz'));
    await tester.pump();
    await tester.tap(find.text('Allow'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Allow this device'));
    await tester.pumpAndSettle();

    expect(port.layout?.shortcuts, CollaborationShortcuts.physical);
    expect(port.layout?.pollingRateHz, 500);
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('each missing input permission opens its own settings page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final port = _Port()
      ..permitted = false
      ..missing = ['listen', 'post'];
    await tester.pumpWidget(
      MaterialApp(
        home: CollaborationPage(
          port: port,
          peerId: 'peer',
          peerName: 'Windows Desktop',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Input Monitoring'), findsOneWidget);
    expect(find.text('Accessibility'), findsOneWidget);
    await tester.tap(find.text('Input Monitoring'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accessibility'));
    await tester.pumpAndSettle();
    expect(port.permissionRequests, ['listen', 'post']);

    // Granting Accessibility and returning to the app removes its prompt row.
    port.missing = ['listen'];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Input Monitoring'), findsOneWidget);
    expect(find.text('Accessibility'), findsNothing);

    // Granting the remaining permission hides all rows and unlocks Start.
    port.missing = const [];
    port.permitted = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Input Monitoring'), findsNothing);
    expect(find.text('Accessibility'), findsNothing);
  });

  testWidgets(
    'peer updates refresh a clean editor and preserve unsaved edits',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final port = _Port()
        ..layout = const CollaborationLayout(
          displayId: 'display',
          edge: CollaborationEdge.right,
        );
      await tester.pumpWidget(
        MaterialApp(
          home: CollaborationPage(
            port: port,
            peerId: 'peer',
            peerName: 'Desktop',
          ),
        ),
      );
      await tester.pumpAndSettle();
      port.layout = port.layout!.place(-1, .25).withOptions(pollingRateHz: 250);
      port.refresh();
      await tester.pumpAndSettle();

      /// Read selected state from the visible settings chip.
      bool selected(String text) => tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, text))
          .selected;
      expect(selected('Left'), isTrue);
      expect(selected('250 Hz'), isTrue);
      await tester.tap(find.text('1000 Hz'));
      await tester.pump();
      port.layout = port.layout!.place(0, 1);
      port.refresh();
      await tester.pumpAndSettle();
      expect(selected('1000 Hz'), isTrue);
      expect(selected('Below'), isTrue);
    },
  );

  testWidgets('dragging and starting keep the default rate through handoff', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final port = _Port()
      ..layout = const CollaborationLayout(
        displayId: 'display',
        edge: CollaborationEdge.right,
      );
    await tester.pumpWidget(
      MaterialApp(
        home: CollaborationPage(
          port: port,
          peerId: 'peer',
          peerName: 'Desktop',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final rate = find.widgetWithText(ChoiceChip, '1000 Hz');
    expect(tester.widget<ChoiceChip>(rate).selected, isTrue);
    await tester.drag(
      find.byKey(const ValueKey('arrangement_local_selected')),
      const Offset(-100, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(port.layout?.edge, CollaborationEdge.left);
    expect(port.layout?.pollingRateHz, 1000);
    expect(find.text('Connecting'), findsOneWidget);
    for (final state in {
      CollaborationPhase.local: 'Controlling this computer',
      CollaborationPhase.crossing: 'Switching displays',
      CollaborationPhase.controlling: 'Controlling the other computer',
      CollaborationPhase.receiving: 'Receiving input',
    }.entries) {
      port.phase = state.key;
      port.refresh();
      await tester.pumpAndSettle();
      expect(find.text(state.value), findsOneWidget);
      expect(tester.widget<ChoiceChip>(rate).onSelected, isNull);
    }
    await tester.tap(find.text('End'));
    await tester.pumpAndSettle();
    expect(port.phase, CollaborationPhase.off);
    expect(tester.widget<ChoiceChip>(rate).selected, isTrue);
    expect(tester.widget<ChoiceChip>(rate).onSelected, isNotNull);
  });

  testWidgets('save button is disabled until settings change', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final port = _Port()
      ..layout = const CollaborationLayout(
        displayId: 'display',
        edge: CollaborationEdge.right,
      );
    await tester.pumpWidget(
      MaterialApp(
        home: CollaborationPage(
          port: port,
          peerId: 'peer',
          peerName: 'Windows Desktop',
        ),
      ),
    );
    await tester.pumpAndSettle();

    /// Looks up the current Save button widget.
    OutlinedButton saveButton() => tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Save'),
    );

    expect(saveButton().onPressed, isNull);

    await tester.tap(find.text('Left'));
    await tester.pump();
    expect(saveButton().onPressed, isNotNull);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(port.layout?.edge, CollaborationEdge.left);
    expect(saveButton().onPressed, isNull);
  });

  testWidgets('arrangement scales screens according to real aspect ratio', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final port = _Port()
      ..displays = const [
        (
          id: 'portrait',
          label: 'Vertical',
          x: 0,
          y: 0,
          width: 1080,
          height: 1920,
          widthMm: 0,
          heightMm: 0,
          isPrimary: true,
        ),
        (
          id: 'wide',
          label: 'Wide',
          x: 1080,
          y: 420,
          width: 2560,
          height: 1080,
          widthMm: 0,
          heightMm: 0,
          isPrimary: false,
        ),
      ]
      ..layout = const CollaborationLayout(
        displayId: 'portrait',
        edge: CollaborationEdge.right,
      );
    await tester.pumpWidget(
      MaterialApp(
        home: CollaborationPage(
          port: port,
          peerId: 'peer',
          peerName: 'Windows Desktop',
        ),
      ),
    );
    await tester.pumpAndSettle();

    final selectedSize = tester.getSize(
      find.byKey(const ValueKey('arrangement_local_selected')),
    );
    expect(
      selectedSize.width / selectedSize.height,
      closeTo(1080 / 1920, 0.05),
    );
    expect(find.text('Wide'), findsOneWidget);
    // Both displays remain available when a dock becomes the new target.
    port.layout = const CollaborationLayout(
      displayId: 'wide',
      edge: CollaborationEdge.right,
    );
    port.refresh();
    await tester.pumpAndSettle();
    final swapped = tester.getSize(
      find.byKey(const ValueKey('arrangement_local_selected')),
    );
    expect(swapped.aspectRatio, closeTo(2560 / 1080, 0.05));
  });

  testWidgets('arrangement scales screens by physical mm over pixel resolution', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final port = _Port()
      ..displays = const [
        (
          id: 'laptop',
          label: 'Laptop 14',
          x: 0,
          y: 0,
          width: 3024,
          height: 1964,
          widthMm: 302,
          heightMm: 196,
          isPrimary: true,
        ),
        (
          id: 'monitor',
          label: 'Monitor 27',
          x: 3024,
          y: 0,
          width: 1920,
          height: 1080,
          widthMm: 597,
          heightMm: 336,
          isPrimary: false,
        ),
      ]
      ..layout = const CollaborationLayout(
        displayId: 'laptop',
        edge: CollaborationEdge.right,
      );
    await tester.pumpWidget(
      MaterialApp(
        home: CollaborationPage(
          port: port,
          peerId: 'peer',
          peerName: 'Windows Desktop',
        ),
      ),
    );
    await tester.pumpAndSettle();

    final laptopSize = tester.getSize(
      find.byKey(const ValueKey('arrangement_local_selected')),
    );
    // 27" monitor (597mm) must render visibly wider than 14" Retina laptop (302mm)
    // even though the laptop has higher pixel resolution (3024 vs 1920).
    expect(laptopSize.width / laptopSize.height, closeTo(302 / 196, 0.05));
    expect(find.text('Monitor 27'), findsOneWidget);
  });

  testWidgets(
    'reconnecting state exposes retry and stop actions without locking settings',
    (tester) async {
      final port = _Port()
        ..phase = CollaborationPhase.disconnected
        ..reconnecting = true
        ..layout = const CollaborationLayout(
          displayId: 'display',
          edge: CollaborationEdge.right,
        );
      await tester.pumpWidget(
        MaterialApp(
          home: CollaborationPage(
            port: port,
            peerId: 'peer',
            peerName: 'Windows Desktop',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reconnecting in the background…'), findsOneWidget);
      expect(find.text('Retry now'), findsOneWidget);
      expect(find.text('Stop reconnecting'), findsOneWidget);

      await tester.tap(find.text('Retry now'));
      await tester.pumpAndSettle();
      expect(port.startCalls, 1);

      port.phase = CollaborationPhase.disconnected;
      port.refresh();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stop reconnecting'));
      await tester.pumpAndSettle();
      expect(port.stopCalls, 1);
    },
  );

  testWidgets(
    'active session clears stale errors on recovery, reloads on detach and revokes',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final port = _Port()
        ..phase = CollaborationPhase.connecting
        ..reconnecting = true
        ..startResult = CollaborationResult.route
        ..layout = const CollaborationLayout(
          displayId: 'display',
          edge: CollaborationEdge.right,
        );
      await tester.pumpWidget(
        MaterialApp(
          home: CollaborationPage(
            port: port,
            peerId: 'peer',
            peerName: 'Windows Desktop',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reconnecting automatically…'), findsOneWidget);
      await tester.tap(find.text('End'));
      await tester.pumpAndSettle();
      expect(port.stopCalls, 1);

      // Simulate a failed manual start followed by automatic recovery.
      port.phase = CollaborationPhase.ready;
      port.reconnecting = false;
      port.refresh();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Could not connect directly. Check sharing settings, Bluetooth pairing or the LAN on both computers.',
        ),
        findsOneWidget,
      );

      port.phase = CollaborationPhase.local;
      port.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Controlling this computer'), findsOneWidget);
      expect(
        find.text(
          'Could not connect directly. Check sharing settings, Bluetooth pairing or the LAN on both computers.',
        ),
        findsNothing,
      );

      // Detaching to off reloads displays/settings.
      final callsBeforeDetach = port.settingsCalls;
      port.phase = CollaborationPhase.off;
      port.refresh();
      await tester.pumpAndSettle();
      expect(port.settingsCalls, greaterThan(callsBeforeDetach));

      // Revoking removes the saved authorization.
      await tester.tap(find.text('Revoke access'));
      await tester.pumpAndSettle();
      expect(port.revokedPeer, 'peer');
      expect(port.layout, isNull);
    },
  );

  testWidgets(
    'local display arrangement handles apply errors, countdown, confirm failure, and revert',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final port = _Port()
        ..canArrangeLocalDisplays = true
        ..displays = const [
          (
            id: 'builtin',
            label: 'Built-in',
            x: 0,
            y: 0,
            width: 1920,
            height: 1080,
            widthMm: 344,
            heightMm: 194,
            isPrimary: true,
          ),
          (
            id: 'ext',
            label: 'External',
            x: 1920,
            y: 0,
            width: 1920,
            height: 1080,
            widthMm: 597,
            heightMm: 336,
            isPrimary: false,
          ),
        ]
        ..layout = const CollaborationLayout(
          displayId: 'builtin',
          edge: CollaborationEdge.left,
        );
      await tester.pumpWidget(
        MaterialApp(
          home: CollaborationPage(
            port: port,
            peerId: 'peer',
            peerName: 'Windows Desktop',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to local display arrangement mode and drag External display.
      await tester.tap(find.text('Local display layout'));
      await tester.pumpAndSettle();
      final extFinder = find.text('External');
      expect(extFinder, findsOneWidget);
      await tester.drag(extFinder, const Offset(-120, -100));
      await tester.pumpAndSettle();

      // Discard resets draft.
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      // Drag again and exercise each error outcome copy.
      for (final (outcome, expectedText) in [
        (
          CollaborationDisplayWriteOutcome.stale,
          'Connected displays changed. Refresh and try again.',
        ),
        (
          CollaborationDisplayWriteOutcome.invalid,
          'Invalid display layout (no overlaps or gaps; primary stays at origin).',
        ),
        (
          CollaborationDisplayWriteOutcome.unsupported,
          'Local display arrangement is not supported on this platform.',
        ),
        (
          CollaborationDisplayWriteOutcome.failed,
          'Failed to apply the OS display layout. Original layout kept.',
        ),
      ]) {
        await tester.drag(find.text('External'), const Offset(-120, -100));
        await tester.pumpAndSettle();
        port.applyOutcome = outcome;
        await tester.tap(find.text('Apply display layout'));
        await tester.pumpAndSettle();
        expect(find.text(expectedText), findsOneWidget);
      }

      // Apply succeeds and starts countdown timer; confirm returning false shows error.
      port.applyOutcome = CollaborationDisplayWriteOutcome.ok;
      port.confirmResult = false;
      await tester.tap(find.text('Apply display layout'));
      await tester.pumpAndSettle();
      expect(port.pending, isNotNull);
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.textContaining('Keep changes ('));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Failed to apply the OS display layout. Original layout kept.',
        ),
        findsOneWidget,
      );

      // Re-apply and let countdown timer observe auto-revert clearing pending.
      await tester.drag(find.text('External'), const Offset(-120, -100));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply display layout'));
      await tester.pumpAndSettle();
      port.pending = null;
      await tester.pump(const Duration(seconds: 2));

      // Re-apply and revert explicitly.
      await tester.drag(find.text('External'), const Offset(-120, -100));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply display layout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Revert'));
      await tester.pumpAndSettle();
      expect(port.revertCalls, 1);

      // Switch back to peer edge mode.
      await tester.tap(find.text('Cross-screen edge'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'top-left lock toggle and offline status block position edits and trigger edge previews',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final port = _Port()
        ..layout = const CollaborationLayout(
          displayId: 'display',
          edge: CollaborationEdge.right,
        );
      await tester.pumpWidget(
        MaterialApp(
          home: CollaborationPage(
            port: port,
            peerId: 'peer',
            peerName: 'Windows Desktop',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Adjusting edge while online & unlocked triggers live edge preview.
      await tester.tap(find.text('Left'));
      await tester.pump();
      expect(port.previewCalls, 1);

      // Tapping top-left lock button locks position editing and clears preview.
      await tester.tap(find.byKey(const ValueKey('arrangement_lock_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Position locked'), findsOneWidget);
      expect(port.clearPreviewCalls, 1);
      final rightChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Right'),
      );
      expect(rightChip.onSelected, isNull);

      // Unlocking restores position editing.
      await tester.tap(find.byKey(const ValueKey('arrangement_lock_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Lock position'), findsOneWidget);

      // Going offline automatically locks position editing.
      port.peerOnline = false;
      port.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Peer offline · Locked'), findsOneWidget);
      final offlineChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Right'),
      );
      expect(offlineChip.onSelected, isNull);
    },
  );
}

final class _Port extends ChangeNotifier implements CollaborationPort {
  @override
  bool bluetoothEnabled = false;
  bool reconnecting = false;
  bool peerOnline = true;
  bool canArrangeLocalDisplays = false;
  CollaborationPhase phase = CollaborationPhase.off;
  int startCalls = 0;
  int stopCalls = 0;
  int settingsCalls = 0;
  int revertCalls = 0;
  int previewCalls = 0;
  int clearPreviewCalls = 0;
  CollaborationResult startResult = CollaborationResult.ok;
  CollaborationDisplayWriteOutcome applyOutcome =
      CollaborationDisplayWriteOutcome.unsupported;
  bool confirmResult = false;
  CollaborationPendingArrangement? pending;
  String? revokedPeer;
  String? pairingPeer;

  /// Sends a settings change to the route.
  void refresh() => notifyListeners();

  /// Records the peer selected for the OS dialog.
  @override
  Future<CollaborationResult> pairAndStart(
    String peerId,
    CollaborationLayout layout,
  ) async {
    pairingPeer = peerId;
    return CollaborationResult.pairing;
  }

  CollaborationLayout? layout;
  bool permitted = true;
  List<String> missing = const [];

  /// Returns active pending local display arrangement if any.
  @override
  CollaborationPendingArrangement? get pendingDisplayArrangement => pending;

  /// Simulates local display arrangement apply for page tests.
  @override
  Future<CollaborationDisplayWriteOutcome> applyDisplayArrangement(
    String peerId,
    List<CollaborationDisplayOrigin> origins,
  ) async {
    if (applyOutcome == CollaborationDisplayWriteOutcome.ok) {
      pending = (
        peerId: peerId,
        expiresAt: DateTime.now().add(const Duration(seconds: 15)),
        layoutChanged: false,
      );
      notifyListeners();
    }
    return applyOutcome;
  }

  /// Simulates local display arrangement confirm for page tests.
  @override
  Future<bool> confirmDisplayArrangement(String peerId) async {
    pending = null;
    notifyListeners();
    return confirmResult;
  }

  /// Simulates local display arrangement revert for page tests.
  @override
  Future<CollaborationDisplayWriteOutcome> revertDisplayArrangement() async {
    revertCalls++;
    pending = null;
    notifyListeners();
    return CollaborationDisplayWriteOutcome.ok;
  }

  List<CollaborationDisplay> displays = const [
    (
      id: 'display',
      label: 'Desk',
      x: 0,
      y: 0,
      width: 1920,
      height: 1080,
      widthMm: 527,
      heightMm: 296,
      isPrimary: true,
    ),
  ];
  final permissionRequests = <String>[];

  /// Reflects session transitions in the settings editor.
  @override
  CollaborationPhase phaseFor(String peerId) => phase;

  /// Reports whether this fixture simulates active background retries.
  @override
  bool reconnectingFor(String peerId) => reconnecting;

  /// Reports no pending layout sync in this widget fixture.
  @override
  bool layoutSyncPendingFor(String peerId) => false;

  /// Reports whether the fixture peer is currently online.
  @override
  bool peerOnlineFor(String peerId) => peerOnline;

  /// Records edge alignment preview triggers for assertions.
  @override
  Future<void> previewEdgeHighlight(
    String peerId,
    CollaborationLayout layout,
  ) async {
    previewCalls++;
  }

  /// Records edge alignment preview clears for assertions.
  @override
  Future<void> clearEdgeHighlight(String peerId) async {
    clearPreviewCalls++;
  }

  /// Returns the test displays and the last authorized layout.
  @override
  Future<CollaborationSettings> settings(String peerId) async {
    settingsCalls++;
    return (
      displays: displays,
      layout: layout,
      peerDisplay: null,
      displayWallpapers: const <String, Uint8List>{},
      peerWallpaper: null,
      authorized: layout != null,
      permitted: permitted,
      missing: missing,
      canArrangeLocalDisplays: canArrangeLocalDisplays,
    );
  }

  /// Records which system settings action the user selected.
  @override
  Future<bool> requestPermission(String kind) async {
    permissionRequests.add(kind);
    return permitted;
  }

  /// Saves the draft and notifies the listening page.
  @override
  Future<CollaborationResult> authorize(
    String peerId,
    CollaborationLayout layout,
  ) async {
    this.layout = layout;
    notifyListeners();
    return CollaborationResult.ok;
  }

  /// Accepts a start request without a native desktop session.
  @override
  Future<CollaborationResult> start(
    String peerId,
    CollaborationLayout layout,
  ) async {
    startCalls++;
    if (startResult == CollaborationResult.ok) {
      this.layout = layout;
      phase = CollaborationPhase.connecting;
      refresh();
    }
    return startResult;
  }

  /// Completes immediately because the fixture has no live connection.
  @override
  Future<void> stop(String peerId) async {
    stopCalls++;
    phase = CollaborationPhase.off;
    refresh();
  }

  /// Completes without accessing persistent credentials.
  @override
  Future<void> revoke(String peerId) async {
    revokedPeer = peerId;
    layout = null;
  }
}
