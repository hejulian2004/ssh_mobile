// Exercises input authorization, single-slot ownership and hot-plug recovery.
import 'dart:async';

import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ssh_mobile/app/input_sharing_coordinator.dart';
import 'package:ssh_mobile/app/input_sharing_entry.dart';
import 'package:ssh_mobile/services/app_settings.dart';

const _layout = CollaborationLayout(
  displayId: 'display',
  edge: CollaborationEdge.right,
);

/// Checks grant validation, session transitions and display recovery.
void main() {
  test(
    'tray, startup and revoked trust share one saved authorization',
    () async {
      final changes = StreamController<void>.broadcast(sync: true);
      addTearDown(changes.close);
      final backend = _Backend()..pairingChanges = changes.stream;
      final controller = AppInputSharingCoordinator(backend: backend);
      addTearDown(controller.close);
      expect(await controller.toggleSaved(), CollaborationResult.unavailable);
      expect(await controller.requestPermission('listen'), isTrue);
      await controller.authorize('paired', _layout);
      expect((await controller.settings('paired')).layout, _layout);
      await controller.autoConnectSaved(enabled: () => false);
      expect(backend.slots.single.starts, 0);
      await controller.autoConnectSaved(enabled: () => true);
      expect(backend.slots.single.starts, 1);
      expect(
        await controller.authorize('other', _layout),
        CollaborationResult.busy,
      );
      expect(await controller.toggleSaved(), CollaborationResult.ok);
      expect(controller.phaseFor('paired'), CollaborationPhase.ready);
      expect(await controller.toggleSaved(), CollaborationResult.ok);
      expect(backend.slots.single.starts, 2);
      backend.fingerprint = null;
      changes.add(null);
      expect((await controller.settings('paired')).authorized, isFalse);
      expect(backend.slots.single.closed, isTrue);
      expect(backend.saved, isNull);
    },
  );

  test(
    'restore drops corrupt or replaced approvals without attaching',
    () async {
      final backend = _Backend()..saved = '{';
      final controller = AppInputSharingCoordinator(backend: backend);
      addTearDown(controller.close);
      await controller.restore();
      expect(backend.slots, isEmpty);
      await controller.authorize('paired', _layout);
      backend.fingerprint = 'rotated';
      await controller.restore();
      expect(backend.saved, isNull);
      expect(backend.slots.single.closed, isTrue);
    },
  );

  test('active session loss warns once and manual stop stays quiet', () async {
    final backend = _Backend();
    final controller = AppInputSharingCoordinator(
      backend: backend,
      pollInterval: const Duration(milliseconds: 10),
    );
    addTearDown(controller.close);
    final warnings = <InputSharingFailure>[];
    var reported = Completer<void>();
    // Wait for actual poll results without relying on wall-clock scheduling.
    controller.onFailure = (failure) {
      warnings.add(failure);
      if (!reported.isCompleted) reported.complete();
    };
    await controller.authorize('paired', _layout);
    await controller.start('paired', _layout);
    final slot = backend.slots.single;
    slot.currentPhase = CollaborationPhase.disconnected;
    await reported.future.timeout(const Duration(seconds: 2));
    await slot.nextPoll.future.timeout(const Duration(seconds: 2));
    expect(warnings, [InputSharingFailure.connection]);

    await controller.start('paired', _layout);
    await controller.stop('paired');
    expect(controller.phaseFor('paired'), CollaborationPhase.ready);
    expect(warnings, hasLength(1));

    reported = Completer<void>();
    await controller.start('paired', _layout);
    slot.currentPhase = CollaborationPhase.off;
    await reported.future.timeout(const Duration(seconds: 2));
    expect(warnings.last, InputSharingFailure.desktop);

    reported = Completer<void>();
    await controller.start('paired', _layout);
    backend.slots.last.failPoll = true;
    await reported.future.timeout(const Duration(seconds: 2));
    expect(warnings, [
      InputSharingFailure.connection,
      InputSharingFailure.desktop,
      InputSharingFailure.status,
    ]);
  });

  testWidgets('desktop interruption is visible and dismissible in the client', (
    tester,
  ) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: key, home: const Scaffold()),
    );
    final strings = AppStrings(AppLanguage.zh);
    showInputSharingFailure(
      key.currentContext!,
      strings,
      InputSharingFailure.connection,
    );
    await tester.pumpAndSettle();
    expect(find.text(strings.inputSharingConnectionLost), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text(strings.inputSharingConnectionLost), findsNothing);
  });

  test(
    'remembered consent can receive after startup and starts only on intent',
    () async {
      final backend = _Backend();
      final first = AppInputSharingCoordinator(backend: backend);
      expect(await first.start('paired', _layout), CollaborationResult.trust);
      expect(backend.slots, isEmpty);
      expect(await first.authorize('paired', _layout), CollaborationResult.ok);
      expect(first.phaseFor('paired'), CollaborationPhase.ready);
      expect(backend.slots.single.starts, 0);
      await first.close();
      expect(backend.slots.single.closed, isTrue);

      final second = AppInputSharingCoordinator(backend: backend);
      addTearDown(second.close);
      await second.restore();
      expect(backend.slots, hasLength(2));
      expect(backend.slots.last.starts, 0);
      expect(second.phaseFor('paired'), CollaborationPhase.ready);
      expect(await second.start('paired', _layout), CollaborationResult.ok);
      expect(backend.slots.last.starts, 1);
      await second.revoke('paired');
      expect(backend.slots.last.closed, isTrue);
      expect(backend.saved, isNull);
    },
  );

  test(
    'a replaced pairing invalidates saved approval and active lease',
    () async {
      final backend = _Backend();
      final controller = AppInputSharingCoordinator(backend: backend);
      addTearDown(controller.close);
      expect(
        await controller.authorize('paired', _layout),
        CollaborationResult.ok,
      );
      backend.fingerprint = 'replacement-pairing';
      expect(
        await controller.start('paired', _layout),
        CollaborationResult.trust,
      );
      expect(backend.slots.single.closed, isTrue);
      expect(backend.slots.single.starts, 0);
      expect(backend.saved, isNull);
      expect((await controller.settings('paired')).authorized, isFalse);
    },
  );

  test(
    'fails closed on route, permissions, and disconnected display',
    () async {
      final backend = _Backend()..allowed = false;
      final controller = AppInputSharingCoordinator(backend: backend);
      addTearDown(controller.close);
      expect(
        await controller.authorize('paired', _layout),
        CollaborationResult.permission,
      );
      backend.allowed = true;
      backend.connected = false;
      expect(
        await controller.authorize('paired', _layout),
        CollaborationResult.layout,
      );
      backend.connected = true;
      expect(
        await controller.authorize('paired', _layout),
        CollaborationResult.ok,
      );
      backend.route = false;
      expect(
        await controller.start('paired', _layout),
        CollaborationResult.route,
      );
      expect(backend.slots.single.starts, 0);
    },
  );

  test(
    'automatically re-attaches after display hot-plug closes native slot',
    () async {
      final backend = _Backend();
      final controller = AppInputSharingCoordinator(
        backend: backend,
        pollInterval: const Duration(milliseconds: 20),
        reattachInterval: const Duration(milliseconds: 30),
      );
      addTearDown(controller.close);

      expect(
        await controller.authorize('paired', _layout),
        CollaborationResult.ok,
      );
      expect(backend.slots, hasLength(1));

      // Simulate native closing the slot on WM_DISPLAYCHANGE while the
      // selected display is still connected.
      backend.slots.single.currentPhase = CollaborationPhase.off;
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(backend.slots, hasLength(2));
      expect(controller.phaseFor('paired'), CollaborationPhase.ready);

      // Simulate selected display unplugged, then plugged back in later.
      backend.connected = false;
      backend.slots.last.currentPhase = CollaborationPhase.off;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(backend.slots, hasLength(2));
      expect(controller.phaseFor('paired'), CollaborationPhase.off);

      backend.connected = true;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(backend.slots, hasLength(3));
      expect(controller.phaseFor('paired'), CollaborationPhase.ready);
    },
  );
}

class _Backend implements AppInputSharingBackend {
  String? saved;
  String? fingerprint = 'current-pairing';
  bool allowed = true;
  bool connected = true;
  bool route = true;
  final slots = <_Slot>[];

  /// Keeps trust changes under explicit test control.
  @override
  Stream<void> pairingChanges = const Stream.empty();

  /// Returns the in-memory serialized grant.
  @override
  Future<String?> load() async => saved;

  /// Records grant updates and deletions for assertions.
  @override
  Future<void> save(String? value) async => saved = value;

  /// Simulates a rotated or removed pairing via the fixture fingerprint.
  @override
  Future<String?> pairing(String peerId, {required bool activate}) async =>
      fingerprint;

  /// Returns the configured route availability without opening a socket.
  @override
  Future<bool> prepareDirect(String peerId, String pairing) async => route;

  /// Reports the fixture's system access state.
  @override
  Future<bool> permitted() async => allowed;

  /// One closed kind while the fake desktop has not granted input access.
  @override
  Future<List<String>> missingPermissions() async =>
      allowed ? const [] : const ['listen'];

  /// Simulates the outcome without opening system settings.
  @override
  Future<bool> requestPermission(String kind) async => allowed;

  /// Omits the test display while it is unplugged.
  @override
  Future<List<CollaborationDisplay>> displays() async => [
    if (connected)
      (
        id: 'display',
        label: 'Test display',
        x: 0,
        y: 0,
        width: 1920,
        height: 1080,
        widthMm: 527,
        heightMm: 296,
      ),
  ];

  /// Records each attachment so tests can detect slot replacement.
  @override
  Future<AppInputSharingSlot?> attach(
    String peerId,
    String pairing,
    CollaborationLayout layout,
  ) async {
    final slot = _Slot();
    slots.add(slot);
    return slot;
  }
}

class _Slot implements AppInputSharingSlot {
  bool closed = false;
  bool failPoll = false;
  Completer<void> nextPoll = Completer<void>();
  int starts = 0;
  CollaborationPhase currentPhase = CollaborationPhase.ready;

  /// Records release of this specific slot.
  @override
  Future<void> close() async => closed = true;

  /// Leaves the simulated adapter available after a stop.
  @override
  Future<void> end() async => currentPhase = CollaborationPhase.ready;

  /// Exposes the phase selected by the test.
  @override
  Future<CollaborationPhase> phase() async {
    nextPoll.complete();
    nextPoll = Completer<void>();
    if (failPoll) throw StateError('unavailable');
    return currentPhase;
  }

  /// Counts accepted start requests.
  @override
  Future<bool> start() async {
    starts += 1;
    return true;
  }
}
