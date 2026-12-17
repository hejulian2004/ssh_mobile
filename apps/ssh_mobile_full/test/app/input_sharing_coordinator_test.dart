import 'dart:async';

import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/app/input_sharing_coordinator.dart';

const _layout = CollaborationLayout(
  displayId: 'display',
  edge: CollaborationEdge.right,
);

void main() {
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

  @override
  Stream<void> get pairingChanges => const Stream.empty();
  @override
  Future<String?> load() async => saved;
  @override
  Future<void> save(String? value) async => saved = value;
  @override
  Future<String?> pairing(String peerId, {required bool activate}) async =>
      fingerprint;
  @override
  Future<bool> prepareDirect(String peerId, String pairing) async => route;
  @override
  Future<bool> permitted() async => allowed;

  /// One closed kind while the fake desktop has not granted input access.
  @override
  Future<List<String>> missingPermissions() async =>
      allowed ? const [] : const ['listen'];
  @override
  Future<bool> requestPermission(String kind) async => allowed;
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
  int starts = 0;
  CollaborationPhase currentPhase = CollaborationPhase.ready;
  @override
  Future<void> close() async => closed = true;
  @override
  Future<void> end() async {}
  @override
  Future<CollaborationPhase> phase() async => currentPhase;
  @override
  Future<bool> start() async {
    starts += 1;
    return true;
  }
}
