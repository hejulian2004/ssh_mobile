// Exercises background keep-alive, exponential backoff, discovery wakes,
// silent recovery, explicit-stop pause and dynamic setting updates.
import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:desktop_input_sharing/desktop_input_sharing.dart';

const _layout = InputSharingLayout(
  displayId: 'display',
  edge: InputSharingEdge.right,
);

/// Builds a serialized authorization payload for unit tests.
String _savedGrant({String peer = 'paired', String pairing = 'fp-1'}) =>
    jsonEncode({'peer': peer, 'pairing': pairing, 'layout': _layout.toJson()});

/// Returns the base duration unchanged for deterministic backoff assertions.
Duration _noJitter(Duration base) => base;

/// Waits briefly for pending microtasks and serialized controller operations.
Future<void> _flush(InputSharingCoordinator controller) async {
  await Future<void>.delayed(Duration.zero);
  await controller.settings('paired');
}

/// Runs all background keep-alive and auto-recovery test cases.
void main() {
  test(
    'launch with offline peer retries with backoff, probes discovery and never opens Bluetooth picker',
    () async {
      final discoveries = StreamController<String>.broadcast(sync: true);
      addTearDown(discoveries.close);
      final backend = _KeepAliveBackend(discoveries: discoveries.stream)
        ..autoConnect = true
        ..route = false
        ..priority = InputSharingRoute.lanFirst
        ..radio = false
        ..saved = _savedGrant();
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 5),
          reattachInterval: Duration(milliseconds: 10),
          reconnectBackoff: [
            Duration(milliseconds: 15),
            Duration(milliseconds: 25),
          ],
          probeWait: Duration(milliseconds: 10),
        ),
        applyJitter: _noJitter,
      );
      addTearDown(controller.close);

      await controller.restore();
      await _flush(controller);
      expect(controller.reconnectingFor('paired'), isTrue);
      expect(backend.trayStates.last, (active: true, reconnecting: true));

      await Future<void>.delayed(const Duration(milliseconds: 65));
      expect(backend.probes, greaterThanOrEqualTo(2));
      expect(backend.attempts, containsAll(['lan', 'bluetooth']));
      expect(backend.slots.single.prompts, isEmpty);

      // Bringing LAN back online lets the next backoff round connect cleanly.
      backend.route = true;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await _flush(controller);
      expect(controller.phaseFor('paired'), InputSharingPhase.connecting);

      backend.slots.single.currentPhase = InputSharingPhase.local;
      await backend.slots.single.nextPoll.future;
      await _flush(controller);
      expect(controller.phaseFor('paired'), InputSharingPhase.local);
      expect(controller.reconnectingFor('paired'), isFalse);
      expect(backend.trayStates.last, (active: true, reconnecting: false));
    },
  );

  test(
    'unexpected disconnect suppresses banner when keep-alive is on and warns when off',
    () async {
      final backend = _KeepAliveBackend()
        ..autoConnect = true
        ..saved = _savedGrant();
      final warnings = <InputSharingFailure>[];
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 5),
          reattachInterval: Duration(milliseconds: 10),
          reconnectBackoff: [Duration(milliseconds: 15)],
          probeWait: Duration.zero,
        ),
        applyJitter: _noJitter,
      )..onFailure = warnings.add;
      addTearDown(controller.close);

      await controller.restore();
      await _flush(controller);
      final slot = backend.slots.single;
      slot.currentPhase = InputSharingPhase.local;
      await slot.nextPoll.future;
      await _flush(controller);

      slot.currentPhase = InputSharingPhase.disconnected;
      await slot.nextPoll.future;
      await _flush(controller);
      expect(warnings, isEmpty);
      expect(controller.reconnectingFor('paired'), isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 35));
      expect(backend.slots.single.starts, greaterThanOrEqualTo(2));

      // Turning keep-alive off stops retries without ending an active session
      // and restores the disconnect warning banner.
      backend.autoConnect = false;
      await controller.onSettingsChanged();
      slot.currentPhase = InputSharingPhase.local;
      await slot.nextPoll.future;
      await _flush(controller);

      slot.currentPhase = InputSharingPhase.disconnected;
      await slot.nextPoll.future;
      await _flush(controller);
      expect(warnings, [InputSharingFailure.connection]);
      expect(controller.reconnectingFor('paired'), isFalse);
    },
  );

  test(
    'peer explicit stop pauses keep-alive until inbound session or retry',
    () async {
      final backend = _KeepAliveBackend()
        ..autoConnect = true
        ..saved = _savedGrant();
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 5),
          reconnectBackoff: [Duration(milliseconds: 15)],
          probeWait: Duration.zero,
        ),
        applyJitter: _noJitter,
      );
      addTearDown(controller.close);

      await controller.restore();
      await _flush(controller);
      final slot = backend.slots.single;
      slot.currentPhase = InputSharingPhase.local;
      await slot.nextPoll.future;
      await _flush(controller);
      final startsBeforeStop = slot.starts;

      // Peer explicit STOP returns ready (1), which pauses keep-alive.
      slot.currentPhase = InputSharingPhase.ready;
      await slot.nextPoll.future;
      await _flush(controller);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(controller.reconnectingFor('paired'), isFalse);
      expect(slot.starts, startsBeforeStop);

      // Inbound connection re-arms keep-alive so a later drop auto-recovers.
      slot.currentPhase = InputSharingPhase.standby;
      await slot.nextPoll.future;
      await _flush(controller);
      slot.currentPhase = InputSharingPhase.disconnected;
      await slot.nextPoll.future;
      await _flush(controller);
      expect(controller.reconnectingFor('paired'), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(slot.starts, greaterThan(startsBeforeStop));
    },
  );

  test(
    'local stop and tray toggle pause keep-alive even while slot is detached',
    () async {
      final backend = _KeepAliveBackend()
        ..autoConnect = true
        ..connected = false
        ..saved = _savedGrant();
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 5),
          reattachInterval: Duration(milliseconds: 15),
          reconnectBackoff: [Duration(milliseconds: 15)],
          probeWait: Duration.zero,
        ),
        applyJitter: _noJitter,
      );
      addTearDown(controller.close);

      await controller.restore();
      await _flush(controller);
      expect(controller.reconnectingFor('paired'), isTrue);

      expect(await controller.toggleSaved(), InputSharingResult.ok);
      expect(controller.reconnectingFor('paired'), isFalse);

      backend.connected = true;
      await Future<void>.delayed(const Duration(milliseconds: 35));
      // Still paused until explicit retry/start.
      expect(backend.slots.isEmpty || backend.slots.last.starts == 0, isTrue);

      expect(await controller.retrySaved(), isTrue);
      await _flush(controller);
      expect(backend.slots.last.starts, 1);
      expect(controller.phaseFor('paired'), InputSharingPhase.connecting);
    },
  );

  test(
    'slot loss from sleep or display change silently re-attaches and reconnects',
    () async {
      final backend = _KeepAliveBackend()
        ..autoConnect = true
        ..saved = _savedGrant();
      final warnings = <InputSharingFailure>[];
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 5),
          reattachInterval: Duration(milliseconds: 15),
          reconnectBackoff: [Duration(milliseconds: 15)],
          probeWait: Duration.zero,
        ),
        applyJitter: _noJitter,
      )..onFailure = warnings.add;
      addTearDown(controller.close);

      await controller.restore();
      await _flush(controller);
      final first = backend.slots.single;
      first.currentPhase = InputSharingPhase.local;
      await first.nextPoll.future;
      await _flush(controller);

      first.currentPhase = InputSharingPhase.off;
      await first.nextPoll.future;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await _flush(controller);

      expect(warnings, isEmpty);
      expect(backend.slots, hasLength(2));
      expect(backend.slots.last.starts, 1);
      expect(controller.phaseFor('paired'), InputSharingPhase.connecting);
    },
  );

  test(
    'peerDiscoveries wakes both active probeWait and sleeping backoff timer',
    () async {
      final discoveries = StreamController<String>.broadcast(sync: true);
      addTearDown(discoveries.close);
      final backend = _KeepAliveBackend(discoveries: discoveries.stream)
        ..autoConnect = true
        ..route = false
        ..saved = _savedGrant();
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 5),
          reconnectBackoff: [Duration(seconds: 30)],
          probeWait: Duration(seconds: 5),
        ),
        applyJitter: _noJitter,
      );
      addTearDown(controller.close);

      await controller.restore();
      await backend.probeStarted.future.timeout(const Duration(seconds: 1));
      // Returning peer wakes the in-flight probe window immediately.
      backend.route = true;
      discoveries.add('paired');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await _flush(controller);
      expect(controller.phaseFor('paired'), InputSharingPhase.connecting);

      // Simulate disconnect into long backoff, then wake immediately via discovery.
      final slot = backend.slots.single;
      backend.route = false;
      slot.currentPhase = InputSharingPhase.disconnected;
      await slot.nextPoll.future;
      await _flush(controller);
      expect(controller.reconnectingFor('paired'), isTrue);

      backend.route = true;
      discoveries.add('paired');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await _flush(controller);
      expect(controller.phaseFor('paired'), InputSharingPhase.connecting);
    },
  );

  test(
    'dynamic settings toggle and route priority change take effect immediately',
    () async {
      final backend = _KeepAliveBackend()
        ..autoConnect = false
        ..route = false
        ..saved = _savedGrant();
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 5),
          reconnectBackoff: [Duration(seconds: 30)],
          probeWait: Duration.zero,
        ),
        applyJitter: _noJitter,
      );
      addTearDown(controller.close);

      await controller.restore();
      await _flush(controller);
      expect(backend.slots.single.starts, 0);

      // Turning autoConnect on starts keep-alive right away and enters backoff.
      backend.autoConnect = true;
      await controller.onSettingsChanged();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await _flush(controller);
      expect(controller.reconnectingFor('paired'), isTrue);
      expect(backend.attempts, isNot(contains('bluetooth')));

      // Switching priority to lanFirst wakes backoff and tries silent Bluetooth.
      backend.priority = InputSharingRoute.lanFirst;
      backend.radio = true;
      await controller.onSettingsChanged();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await _flush(controller);
      expect(backend.attempts, contains('bluetooth'));
      expect(controller.phaseFor('paired'), InputSharingPhase.connecting);
    },
  );

  test(
    'manual start on offline peer, authorization change, revoke and close clean up timers',
    () async {
      final backend = _KeepAliveBackend()
        ..autoConnect = true
        ..route = false;
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 5),
          reconnectBackoff: [Duration(milliseconds: 20)],
          probeWait: Duration.zero,
        ),
        applyJitter: _noJitter,
      );

      // First-time authorize stays paused until explicit Start.
      expect(
        await controller.authorize('paired', _layout),
        InputSharingResult.ok,
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(backend.slots.single.starts, 0);

      // Explicit start against an offline peer enters keep-alive backoff.
      expect(
        await controller.start('paired', _layout),
        InputSharingResult.route,
      );
      expect(controller.reconnectingFor('paired'), isTrue);

      // Revoking clears saved grant and cancels keep-alive retries.
      await controller.revoke('paired');
      expect(controller.reconnectingFor('paired'), isFalse);
      expect(backend.saved, isNull);

      await controller.close();
      // Default jitter helper runs when no jitter override is injected.
      final jitterBackend = _KeepAliveBackend()
        ..autoConnect = true
        ..route = false
        ..throwOnProbe = true
        ..saved = _savedGrant();
      final jittered = InputSharingCoordinator(
        backend: jitterBackend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 5),
          reconnectBackoff: [Duration(milliseconds: 20)],
          probeWait: Duration(milliseconds: 5),
        ),
      );
      await jittered.restore();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(jittered.reconnectingFor('paired'), isTrue);
      await jittered.close();
    },
  );

  test(
    'restore and settings toggle drop replaced pairings and tolerate thrown probes',
    () async {
      final backend = _KeepAliveBackend()
        ..autoConnect = false
        ..fingerprint = 'rotated'
        ..saved = _savedGrant();
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 5),
          reconnectBackoff: [Duration(milliseconds: 15)],
          probeWait: Duration.zero,
        ),
        applyJitter: _noJitter,
      );
      addTearDown(controller.close);

      // Toggling autoConnect on loads saved peer ID and revokes stale pairing.
      backend.autoConnect = true;
      await controller.onSettingsChanged();
      expect(backend.saved, isNull);
      expect(controller.reconnectingFor('paired'), isFalse);

      // Re-save a stale grant and confirm restore invalidates it too.
      backend.saved = _savedGrant();
      await controller.restore();
      expect(backend.saved, isNull);
      expect(controller.reconnectingFor('paired'), isFalse);
    },
  );
}

final class _KeepAliveBackend implements InputSharingBackend {
  _KeepAliveBackend({Stream<String>? discoveries})
    : peerDiscoveries = discoveries ?? const Stream.empty();

  String? saved;
  String? fingerprint = 'fp-1';
  bool connected = true;
  bool route = true;
  bool radio = true;
  bool throwOnProbe = false;
  int probes = 0;
  final attempts = <String>[];
  final trayStates = <({bool active, bool reconnecting})>[];
  final slots = <_KeepAliveSlot>[];
  final Completer<void> probeStarted = Completer<void>();

  @override
  InputSharingRoute priority = InputSharingRoute.lanOnly;

  @override
  bool autoConnect = true;

  @override
  Stream<void> pairingChanges = const Stream.empty();

  @override
  final Stream<String> peerDiscoveries;

  /// Returns the in-memory serialized grant.
  @override
  Future<String?> load() async => saved;

  /// Records grant writes and deletions.
  @override
  Future<void> save(String? value) async => saved = value;

  /// Returns the configured pairing fingerprint.
  @override
  Future<String?> pairing(String peerId, {required bool activate}) async =>
      fingerprint;

  /// Records LAN attempts and returns [route].
  @override
  Future<bool> prepareDirect(
    String peerId,
    String pairing, {
    InputLanCandidate? candidate,
    bool Function()? isCurrent,
  }) async {
    attempts.add('lan');
    return route;
  }

  /// Reports input permissions as granted for keep-alive tests.
  @override
  Future<bool> permitted() async => true;

  /// Reports no missing permissions.
  @override
  Future<List<String>> missingPermissions() async => const [];

  /// Accepts permission requests without system UI.
  @override
  Future<bool> requestPermission(String kind) async => true;

  /// Exposes the fixture monitor only when [connected] is true.
  @override
  Future<List<InputSharingDisplay>> displays({String? preferred}) async => [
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
        isPrimary: true,
      ),
  ];

  /// Returns no wallpaper thumbnails in keep-alive fixtures.
  @override
  Future<Map<String, Uint8List>> displayWallpapers() async => const {};

  /// Reports no OS display writing capability in keep-alive tests.
  @override
  Future<bool> canArrangeDisplays() async => false;

  /// Stub apply returning unsupported in keep-alive tests.
  @override
  Future<DisplayArrangementOutcome> applyDisplayArrangement(
    List<InputDisplayOrigin> origins,
  ) async => DisplayArrangementOutcome.unsupported;

  /// Stub confirm returning false in keep-alive tests.
  @override
  Future<bool> confirmDisplayArrangement() async => false;

  /// Stub revert returning none in keep-alive tests.
  @override
  Future<DisplayArrangementOutcome> revertDisplayArrangement() async =>
      DisplayArrangementOutcome.none;

  /// Records each lightweight background discovery probe.
  @override
  Future<void> probeDiscovery() async {
    probes++;
    if (!probeStarted.isCompleted) probeStarted.complete();
    if (throwOnProbe) throw StateError('probe unavailable');
  }

  /// Records every tray keep-alive update emitted by the coordinator.
  @override
  Future<void> setKeepAliveState({
    required bool active,
    required bool reconnecting,
  }) async {
    trayStates.add((active: active, reconnecting: reconnecting));
  }

  /// Allocates a new fake desktop slot.
  @override
  Future<InputSharingSlot?> attach(
    String peerId,
    String pairing,
    InputSharingLayout layout,
  ) async {
    final slot = _KeepAliveSlot(this);
    slots.add(slot);
    return slot;
  }
}

final class _KeepAliveSlot implements InputSharingSlot {
  _KeepAliveSlot(this.backend);

  final _KeepAliveBackend backend;
  final prompts = <bool>[];
  int starts = 0;
  bool closed = false;
  @override
  bool displayChanged = false;
  InputSharingPhase currentPhase = InputSharingPhase.ready;
  Completer<void> nextPoll = Completer<void>();

  /// No LAN upgrade candidates are queued in keep-alive tests.
  @override
  InputLanCandidate? nextCandidate() => null;

  /// Ignores candidate verification tickets in keep-alive tests.
  @override
  void verified(int ticket) {}

  /// Records listener configuration without platform calls.
  @override
  Future<void> enableBluetooth(bool enabled) async {}

  /// Fails the test if background auto-connect ever invokes the OS picker.
  @override
  Future<BluetoothPreparation> prepareBluetooth({required bool choose}) async {
    prompts.add(choose);
    return BluetoothPreparation.ready;
  }

  /// Records silent Bluetooth dial attempts and advances phase on success.
  @override
  Future<bool> startBluetooth({bool selected = false}) async {
    backend.attempts.add('bluetooth');
    if (!backend.radio) return false;
    currentPhase = InputSharingPhase.connecting;
    return true;
  }

  /// Records LAN start requests and advances phase.
  @override
  Future<bool> start() async {
    starts++;
    currentPhase = InputSharingPhase.connecting;
    return true;
  }

  /// Returns to ready phase when stopped explicitly.
  @override
  Future<void> end() async {
    currentPhase = InputSharingPhase.ready;
  }

  /// Marks this slot as closed.
  @override
  Future<void> close() async {
    closed = true;
  }

  /// Returns the fixture phase and notifies poll waiters.
  @override
  Future<InputSharingPhase> phase() async {
    final current = nextPoll;
    nextPoll = Completer<void>();
    if (!current.isCompleted) current.complete();
    return currentPhase;
  }
}
