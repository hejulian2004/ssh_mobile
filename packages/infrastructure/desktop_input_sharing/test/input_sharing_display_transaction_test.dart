// Tests InputSharingCoordinator local OS display arrangement transactions:
// apply/confirm, 15s auto-revert, active-session suspend/reconnect, and sync.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:desktop_input_sharing/desktop_input_sharing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Covers apply, confirm, timeout revert, active reconnect, and failure rollback.
void main() {
  const builtIn = (
    id: 'builtin',
    label: 'Built-in',
    x: 0,
    y: 0,
    width: 1470,
    height: 956,
    widthMm: 291,
    heightMm: 189,
    isPrimary: true,
  );
  const extAbove = (
    id: 'u27',
    label: 'U27',
    x: -225,
    y: -1080,
    width: 1920,
    height: 1080,
    widthMm: 597,
    heightMm: 336,
    isPrimary: false,
  );
  const extRight = (
    id: 'u27',
    label: 'U27',
    x: 1470,
    y: 0,
    width: 1920,
    height: 1080,
    widthMm: 597,
    heightMm: 336,
    isPrimary: false,
  );

  /// Creates an authorized coordinator ready on `builtin` right edge.
  Future<
    ({
      InputSharingCoordinator coord,
      _TxBackend backend,
      List<Map<String, int>> sent,
    })
  >
  createReadyCoordinator() async {
    final backend = _TxBackend(displays: [builtIn, extAbove]);
    final sent = <Map<String, int>>[];
    final coord = InputSharingCoordinator(backend: backend)
      ..sendLayout = (_, _, layout) async {
        sent.add(layout);
        return true;
      };
    final result = await coord.authorize(
      'peer',
      const InputSharingLayout(
        displayId: 'builtin',
        edge: InputSharingEdge.right,
      ),
    );
    expect(result, InputSharingResult.ok);
    sent.clear();
    return (coord: coord, backend: backend, sent: sent);
  }

  test(
    'confirm persists and syncs auto-reassigned edge when blocked',
    () async {
      final ctx = await createReadyCoordinator();
      addTearDown(ctx.coord.close);
      final outcome = await ctx.coord.applyDisplayArrangement('peer', const [
        (id: 'builtin', x: 0, y: 0, width: 1470, height: 956),
        (id: 'u27', x: 1470, y: 0, width: 1920, height: 1080),
      ]);
      expect(outcome, DisplayArrangementOutcome.ok);
      expect(ctx.coord.pendingDisplayArrangement?.layoutChanged, isTrue);
      expect(ctx.sent, isEmpty);

      final confirmed = await ctx.coord.confirmDisplayArrangement('peer');
      expect(confirmed, isTrue);
      expect(ctx.coord.pendingDisplayArrangement, isNull);
      expect(ctx.sent, hasLength(1));
      expect(ctx.sent.single['edge'], isNot(InputSharingEdge.right.index));
    },
  );

  test(
    'active session suspends silently, reconnects, and reverts cleanly',
    () async {
      final ctx = await createReadyCoordinator();
      addTearDown(ctx.coord.close);
      final failures = <InputSharingFailure>[];
      ctx.coord.onFailure = failures.add;

      final start = await ctx.coord.start(
        'peer',
        const InputSharingLayout(
          displayId: 'builtin',
          edge: InputSharingEdge.right,
        ),
      );
      expect(start, InputSharingResult.ok);
      ctx.backend.lastSlot!.phaseValue = InputSharingPhase.local;
      ctx.sent.clear();

      final outcome = await ctx.coord.applyDisplayArrangement('peer', const [
        (id: 'builtin', x: 0, y: 0, width: 1470, height: 956),
        (id: 'u27', x: 1470, y: 0, width: 1920, height: 1080),
      ]);
      expect(outcome, DisplayArrangementOutcome.ok);
      expect(failures, isEmpty);
      expect(ctx.backend.lastSlot!.starts, 1);

      final reverted = await ctx.coord.revertDisplayArrangement();
      expect(reverted, DisplayArrangementOutcome.ok);
      expect(failures, isEmpty);
      expect(ctx.coord.pendingDisplayArrangement, isNull);
      expect(ctx.backend.currentDisplays[1].y, extAbove.y);
      expect(ctx.sent, isEmpty);
      expect(ctx.backend.lastSlot!.starts, 1);
    },
  );

  test('unconfirmed arrangement auto-reverts after 15 seconds', () async {
    Duration? armedDelay;
    void Function()? fireTimeout;
    await runZoned(
      () async {
        final ctx = await createReadyCoordinator();
        addTearDown(ctx.coord.close);
        final outcome = await ctx.coord.applyDisplayArrangement('peer', const [
          (id: 'builtin', x: 0, y: 0, width: 1470, height: 956),
          (id: 'u27', x: 1470, y: 0, width: 1920, height: 1080),
        ]);
        expect(outcome, DisplayArrangementOutcome.ok);
        expect(ctx.coord.pendingDisplayArrangement, isNotNull);
        expect(ctx.backend.currentDisplays, [builtIn, extRight]);
        expect(armedDelay, const Duration(seconds: 15));
        expect(fireTimeout, isNotNull);

        fireTimeout!();
        // Let the queued serial revert finish before asserting final state.
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(ctx.coord.pendingDisplayArrangement, isNull);
        expect(ctx.backend.revertCalls, 1);
        expect(ctx.backend.currentDisplays, [builtIn, extAbove]);
        expect(ctx.sent, isEmpty);
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          if (duration == const Duration(seconds: 15)) {
            armedDelay = duration;
            fireTimeout = callback;
            // Suppress wall-clock waiting; the test fires callback explicitly.
            return parent.createTimer(zone, duration, () {});
          }
          return parent.createTimer(zone, duration, callback);
        },
      ),
    );
  });

  test('apply failure restores previous slot without arming timer', () async {
    final ctx = await createReadyCoordinator();
    addTearDown(ctx.coord.close);
    ctx.backend.applyResult = DisplayArrangementOutcome.stale;
    final outcome = await ctx.coord.applyDisplayArrangement('peer', const [
      (id: 'builtin', x: 0, y: 0, width: 1470, height: 956),
      (id: 'u27', x: 1470, y: 0, width: 1920, height: 1080),
    ]);
    expect(outcome, DisplayArrangementOutcome.stale);
    expect(ctx.coord.pendingDisplayArrangement, isNull);
    expect(ctx.backend.lastSlot, isNotNull);
  });

  test('close reverts an unconfirmed pending display transaction', () async {
    final ctx = await createReadyCoordinator();
    await ctx.coord.applyDisplayArrangement('peer', const [
      (id: 'builtin', x: 0, y: 0, width: 1470, height: 956),
      (id: 'u27', x: 1470, y: 0, width: 1920, height: 1080),
    ]);
    expect(ctx.coord.pendingDisplayArrangement, isNotNull);
    await ctx.coord.close();
    expect(ctx.backend.revertCalls, 1);
  });

  test(
    'unauthorized peer still arms 15s revert timer and confirms cleanly',
    () async {
      Duration? armedDelay;
      void Function()? fireTimeout;
      await runZoned(
        () async {
          final backend = _TxBackend(displays: [builtIn, extAbove]);
          final coord = InputSharingCoordinator(backend: backend);
          addTearDown(coord.close);

          final outcome = await coord
              .applyDisplayArrangement('new-peer', const [
                (id: 'builtin', x: 0, y: 0, width: 1470, height: 956),
                (id: 'u27', x: 1470, y: 0, width: 1920, height: 1080),
              ]);
          expect(outcome, DisplayArrangementOutcome.ok);
          expect(coord.pendingDisplayArrangement, isNotNull);
          expect(coord.pendingDisplayArrangement!.peerId, 'new-peer');
          expect(coord.pendingDisplayArrangement!.layoutChanged, isFalse);
          expect(coord.pendingDisplayArrangement!.previewLayout, isNull);
          expect(armedDelay, const Duration(seconds: 15));
          expect(fireTimeout, isNotNull);

          // Confirm succeeds and clears native rollback without writing a grant.
          expect(await coord.confirmDisplayArrangement('new-peer'), isTrue);
          expect(coord.pendingDisplayArrangement, isNull);
          expect(backend.savedGrant, isNull);

          // Apply again and verify 15s timeout auto-reverts when unconfirmed.
          final second = await coord.applyDisplayArrangement('new-peer', const [
            (id: 'builtin', x: 0, y: 0, width: 1470, height: 956),
            (id: 'u27', x: -225, y: -1080, width: 1920, height: 1080),
          ]);
          expect(second, DisplayArrangementOutcome.ok);
          fireTimeout!();
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(coord.pendingDisplayArrangement, isNull);
          expect(backend.revertCalls, 1);
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) {
            if (duration == const Duration(seconds: 15)) {
              armedDelay = duration;
              fireTimeout = callback;
              return parent.createTimer(zone, duration, () {});
            }
            return parent.createTimer(zone, duration, callback);
          },
        ),
      );
    },
  );

  test(
    'confirm returns false when native confirm fails or nothing is pending',
    () async {
      final ctx = await createReadyCoordinator();
      addTearDown(ctx.coord.close);
      expect(await ctx.coord.confirmDisplayArrangement('peer'), isFalse);

      final outcome = await ctx.coord.applyDisplayArrangement('peer', const [
        (id: 'builtin', x: 0, y: 0, width: 1470, height: 956),
        (id: 'u27', x: 1470, y: 0, width: 1920, height: 1080),
      ]);
      expect(outcome, DisplayArrangementOutcome.ok);
      ctx.backend.confirmResult = false;
      expect(await ctx.coord.confirmDisplayArrangement('peer'), isFalse);
      expect(ctx.coord.pendingDisplayArrangement, isNull);
      expect(ctx.sent, isEmpty);
    },
  );

  test(
    'arrangement from another peer route still updates authorized grant on confirm',
    () async {
      final ctx = await createReadyCoordinator();
      addTearDown(ctx.coord.close);
      final outcome = await ctx.coord
          .applyDisplayArrangement('other-peer', const [
            (id: 'builtin', x: 0, y: 0, width: 1470, height: 956),
            (id: 'u27', x: 1470, y: 0, width: 1920, height: 1080),
          ]);
      expect(outcome, DisplayArrangementOutcome.ok);
      expect(ctx.coord.pendingDisplayArrangement?.peerId, 'other-peer');
      expect(ctx.coord.pendingDisplayArrangement?.layoutChanged, isTrue);

      expect(await ctx.coord.confirmDisplayArrangement('other-peer'), isTrue);
      expect(ctx.sent, hasLength(1));
      expect(ctx.sent.single['edge'], isNot(InputSharingEdge.right.index));
    },
  );

  test('single status poll timeout does not tear down live slot', () async {
    final backend = _TxBackend(displays: [builtIn, extAbove]);
    final failures = <InputSharingFailure>[];
    final coord = InputSharingCoordinator(
      backend: backend,
      schedule: const InputSharingSchedule(
        pollInterval: Duration(milliseconds: 20),
      ),
    )..onFailure = failures.add;
    addTearDown(coord.close);
    await coord.authorize(
      'peer',
      const InputSharingLayout(
        displayId: 'builtin',
        edge: InputSharingEdge.right,
      ),
    );
    backend.lastSlot!.phaseValue = InputSharingPhase.local;
    // Inject two TimeoutExceptions; third poll succeeds and keeps slot alive.
    backend.lastSlot!.remainingTimeouts = 2;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(failures, isEmpty);
    expect(coord.phaseFor('peer'), InputSharingPhase.local);
  });

  test(
    'post-move layout falls back to another display when all four edges are blocked',
    () async {
      const center = (
        id: 'center',
        label: 'Center',
        x: 0,
        y: 0,
        width: 1000,
        height: 800,
        widthMm: 300,
        heightMm: 240,
        isPrimary: true,
      );
      const left = (
        id: 'left',
        label: 'Left',
        x: -1000,
        y: 0,
        width: 1000,
        height: 800,
        widthMm: 300,
        heightMm: 240,
        isPrimary: false,
      );
      const right = (
        id: 'right',
        label: 'Right',
        x: 1000,
        y: 0,
        width: 1000,
        height: 800,
        widthMm: 300,
        heightMm: 240,
        isPrimary: false,
      );
      const top = (
        id: 'top',
        label: 'Top',
        x: 0,
        y: -800,
        width: 1000,
        height: 800,
        widthMm: 300,
        heightMm: 240,
        isPrimary: false,
      );
      const bottom = (
        id: 'bottom',
        label: 'Bottom',
        x: 0,
        y: 800,
        width: 1000,
        height: 800,
        widthMm: 300,
        heightMm: 240,
        isPrimary: false,
      );
      final backend = _TxBackend(displays: [center, left, right, top, bottom]);
      final sent = <Map<String, int>>[];
      final coord = InputSharingCoordinator(backend: backend)
        ..sendLayout = (_, _, layout) async {
          sent.add(layout);
          return true;
        };
      addTearDown(coord.close);
      await coord.authorize(
        'peer',
        const InputSharingLayout(
          displayId: 'center',
          edge: InputSharingEdge.top,
        ),
      );

      final outcome = await coord.applyDisplayArrangement('peer', const [
        (id: 'center', x: 0, y: 0, width: 1000, height: 800),
        (id: 'left', x: -1000, y: 0, width: 1000, height: 800),
        (id: 'right', x: 1000, y: 0, width: 1000, height: 800),
        (id: 'top', x: 0, y: -800, width: 1000, height: 800),
        (id: 'bottom', x: 0, y: 800, width: 1000, height: 800),
      ]);
      expect(outcome, DisplayArrangementOutcome.ok);
      expect(coord.pendingDisplayArrangement?.layoutChanged, isTrue);
      expect(await coord.confirmDisplayArrangement('peer'), isTrue);
      expect(backend.lastSlot?.layout.displayId, isNot('center'));
    },
  );
}

/// In-memory backend double tracking native display arrangement calls.
final class _TxBackend implements InputSharingBackend {
  /// Initializes the fake desktop with [displays].
  _TxBackend({required List<InputSharingDisplay> displays})
    : currentDisplays = List<InputSharingDisplay>.from(displays);

  List<InputSharingDisplay> currentDisplays;
  List<InputSharingDisplay>? rollback;
  String? savedGrant;
  DisplayArrangementOutcome applyResult = DisplayArrangementOutcome.ok;
  bool? confirmResult;
  int revertCalls = 0;
  _TxSlot? lastSlot;

  /// Defaults to LAN-only route priority.
  @override
  InputSharingRoute get priority => InputSharingRoute.lanOnly;

  /// Disables unrelated auto-connect noise for deterministic transaction checks.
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

  /// No-op tray state sync.
  @override
  Future<void> setKeepAliveState({
    required bool active,
    required bool reconnecting,
  }) async {}

  /// Loads the persisted grant string.
  @override
  Future<String?> load() async => savedGrant;

  /// Saves or clears the grant string.
  @override
  Future<void> save(String? value) async => savedGrant = value;

  /// Returns a fixed trusted pairing identifier.
  @override
  Future<String?> pairing(String peerId, {required bool activate}) async =>
      'pair-1';

  /// Accepts direct preflight immediately.
  @override
  Future<bool> prepareDirect(
    String peerId,
    String pairing, {
    InputLanCandidate? candidate,
    bool Function()? isCurrent,
  }) async => true;

  /// Reports permissions granted.
  @override
  Future<bool> permitted() async => true;

  /// Reports no missing permissions.
  @override
  Future<List<String>> missingPermissions() async => const [];

  /// Accepts permission requests.
  @override
  Future<bool> requestPermission(String kind) async => true;

  /// Returns live fake display list.
  @override
  Future<List<InputSharingDisplay>> displays({String? preferred}) async =>
      List<InputSharingDisplay>.from(currentDisplays);

  /// Returns no wallpaper thumbnails in display-transaction fixtures.
  @override
  Future<Map<String, Uint8List>> displayWallpapers() async => const {};

  /// Advertises local OS display arrangement support.
  @override
  Future<bool> canArrangeDisplays() async => true;

  /// Stores a rollback snapshot and updates [currentDisplays] on success.
  @override
  Future<DisplayArrangementOutcome> applyDisplayArrangement(
    List<InputDisplayOrigin> origins,
  ) async {
    if (applyResult != DisplayArrangementOutcome.ok) return applyResult;
    rollback = List<InputSharingDisplay>.from(currentDisplays);
    final byId = {for (final d in currentDisplays) d.id: d};
    currentDisplays = [
      for (final o in origins)
        (
          id: o.id,
          label: byId[o.id]!.label,
          x: o.x,
          y: o.y,
          width: o.width,
          height: o.height,
          widthMm: byId[o.id]!.widthMm,
          heightMm: byId[o.id]!.heightMm,
          isPrimary: byId[o.id]!.isPrimary,
        ),
    ];
    return DisplayArrangementOutcome.ok;
  }

  /// Clears the pending rollback copy.
  @override
  Future<bool> confirmDisplayArrangement() async {
    final had = rollback != null;
    rollback = null;
    return confirmResult ?? had;
  }

  /// Restores the saved rollback copy.
  @override
  Future<DisplayArrangementOutcome> revertDisplayArrangement() async {
    revertCalls++;
    if (rollback == null) return DisplayArrangementOutcome.none;
    currentDisplays = rollback!;
    rollback = null;
    return DisplayArrangementOutcome.ok;
  }

  /// Creates a new fake slot recording start/close calls.
  @override
  Future<InputSharingSlot?> attach(
    String peerId,
    String pairing,
    InputSharingLayout layout,
  ) async {
    final slot = _TxSlot(layout);
    lastSlot = slot;
    return slot;
  }
}

/// Minimal slot fake recording attach layout, starts, and phase.
final class _TxSlot implements InputSharingSlot {
  /// Creates a slot attached to [layout].
  _TxSlot(this.layout);

  final InputSharingLayout layout;
  InputSharingPhase phaseValue = InputSharingPhase.ready;
  int starts = 0;
  int remainingTimeouts = 0;

  /// Never marks hot-plug transitions in this fake.
  @override
  bool get displayChanged => false;

  /// Returns current fake phase.
  @override
  Future<InputSharingPhase> phase() async {
    if (remainingTimeouts > 0) {
      remainingTimeouts--;
      throw TimeoutException('simulated ui stall');
    }
    return phaseValue;
  }

  /// No-op Bluetooth toggle.
  @override
  Future<void> enableBluetooth(bool enabled) async {}

  /// Unused Bluetooth preparation stub.
  @override
  Future<BluetoothPreparation> prepareBluetooth({required bool choose}) async =>
      BluetoothPreparation.failed;

  /// Unused Bluetooth start stub.
  @override
  Future<bool> startBluetooth({bool selected = false}) async => false;

  /// No LAN candidates emitted by this fake.
  @override
  InputLanCandidate? nextCandidate() => null;

  /// No-op ticket verification.
  @override
  void verified(int ticket) {}

  /// Accepts start and enters connecting phase.
  @override
  Future<bool> start() async {
    starts++;
    phaseValue = InputSharingPhase.connecting;
    return true;
  }

  /// Ends active state back to ready.
  @override
  Future<void> end() async => phaseValue = InputSharingPhase.ready;

  /// Marks slot closed.
  @override
  Future<void> close() async => phaseValue = InputSharingPhase.off;
}
