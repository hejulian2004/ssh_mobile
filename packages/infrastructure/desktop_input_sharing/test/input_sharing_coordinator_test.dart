// Exercises input authorization, single-slot ownership and hot-plug recovery.
import 'dart:async';
import 'dart:typed_data';

import 'package:desktop_input_sharing/desktop_input_sharing.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';

const _layout = InputSharingLayout(
  displayId: 'display',
  edge: InputSharingEdge.right,
);

/// Checks grant validation, session transitions and display recovery.
void main() {
  test('stop during settings delivery cancels an in-flight start', () async {
    final backend = _Backend();
    final owner = InputSharingCoordinator(backend: backend);
    addTearDown(owner.close);
    await owner.authorize('peer', _layout);
    final pending = Completer<bool>();
    final started = Completer<void>();
    owner.sendLayout = (_, _, _) {
      started.complete();
      return pending.future;
    };
    final start = owner.start('peer', _layout.place(0, 1));
    await started.future;
    await owner.stop('peer');
    pending.complete(true);
    expect(await start, InputSharingResult.unavailable);
    expect(backend.attempts, isEmpty);
  });

  test(
    'incoming layout waits for the session to release its controls',
    () async {
      final backend = _Backend();
      final owner = InputSharingCoordinator(backend: backend);
      addTearDown(owner.close);
      await owner.authorize('peer', _layout);
      await owner.start('peer', _layout);
      final initial = backend.slots.single;
      final change = {
        'revision': 11,
        'edge': 3,
        'low': 123,
        'high': 65535,
        'offsetMm': 100,
        'displayWidthMm': 527,
        'displayHeightMm': 296,
        'pollingRateHz': 250,
        'edgeMapping': 1,
      };
      expect(await owner.receiveLayout('peer', change), isTrue);
      expect(initial.closed, isFalse);
      final saved = (await owner.settings('peer')).layout!;
      expect(saved.edge, InputSharingEdge.top);
      expect(saved.offsetMm, -100);
      expect(saved.low, 0);
      expect(saved.high, closeTo((427 / 527 * 65535).round(), 1));
      await owner.stop('peer');
      await owner.settings('peer');
      expect(initial.closed, isTrue);
      final latest = backend.slots.last;
      expect(
        await owner.receiveLayout('peer', {
          ...change,
          'revision': 10,
          'edge': 1,
        }),
        isFalse,
      );
      expect(latest.closed, isFalse);
      expect((await owner.settings('peer')).layout, saved);
      owner.sendLayout = (_, _, _) async => false;
      expect(await owner.authorize('peer', _layout), InputSharingResult.ok);
      owner.sendLayout = (_, _, _) async => throw StateError('offline');
      expect(await owner.authorize('peer', saved), InputSharingResult.ok);
    },
  );

  test(
    'two authorized desktops mirror layout on Save and Start without echo',
    () async {
      final a = _Backend();
      final b = _Backend();
      final win = InputSharingCoordinator(backend: a);
      final mac = InputSharingCoordinator(backend: b);
      addTearDown(win.close);
      addTearDown(mac.close);
      final received = <Map<String, int>>[];
      final sent = <Map<String, int>>[];
      win.sendLayout = (id, pairing, data) async {
        expect(id, 'mac');
        expect(pairing, a.fingerprint);
        sent.add(data);
        return mac.receiveLayout('win', data);
      };
      mac.sendLayout = (_, _, data) async {
        received.add(data);
        return win.receiveLayout('mac', data);
      };
      await win.authorize('mac', _layout);
      final local = _layout.place(-1, 0).withOptions(syncClipboard: false);
      await mac.authorize('win', local);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      sent.clear();
      received.clear();
      final edited = InputSharingLayout.aligned(
        displayId: _layout.displayId,
        edge: InputSharingEdge.right,
        alignment: (
          span: computeEdgeSpanFromOffsetMm(
            local: const (widthMm: 527, heightMm: 296),
            peer: const (widthMm: 527, heightMm: 296),
            edge: InputSharingEdge.right,
            offsetMm: 74,
          ),
          offsetMm: 74,
        ),
        options: (
          shortcuts: InputSharingShortcuts.physical,
          syncClipboard: true,
          pollingRateHz: 1000,
          edgeMapping: InputSharingEdgeMapping.aligned,
        ),
      );
      await win.authorize('mac', edited);
      final mirrorSnap = await mac.settings('win');
      final mirror = mirrorSnap.layout!;
      expect(mirrorSnap.peerDisplay, const (widthMm: 527, heightMm: 296));
      expect(mirror.edge, InputSharingEdge.left);
      expect(mirror.offsetMm, -74);
      expect(mirror.low, 0);
      expect(mirror.high, closeTo(65535 - edited.low, 1));
      expect(mirror.pollingRateHz, 1000);
      expect(mirror.edgeMapping, InputSharingEdgeMapping.aligned);
      expect(mirror.syncClipboard, isFalse);
      expect(
        sent.single.keys,
        unorderedEquals([
          'revision',
          'edge',
          'low',
          'high',
          'offsetMm',
          'displayWidthMm',
          'displayHeightMm',
          'pollingRateHz',
          'edgeMapping',
        ]),
      );
      expect(received, isEmpty);
      expect(await mac.receiveLayout('win', sent.single), isTrue);
      final second = InputSharingLayout.aligned(
        displayId: mirror.displayId,
        edge: InputSharingEdge.top,
        alignment: (
          span: computeEdgeSpanFromOffsetMm(
            local: const (widthMm: 527, heightMm: 296),
            peer: const (widthMm: 527, heightMm: 296),
            edge: InputSharingEdge.top,
            offsetMm: -211,
          ),
          offsetMm: -211,
        ),
        options: mirror.withOptions(pollingRateHz: 125).options,
      );
      await mac.start('win', second);
      final updated = (await win.settings('mac')).layout!;
      expect(updated.edge, InputSharingEdge.bottom);
      expect(updated.offsetMm, 211);
      expect(updated.low, closeTo(65535 - second.high, 1));
      expect(updated.high, 65535);
      expect(updated.pollingRateHz, 125);
      expect(updated.syncClipboard, isTrue);
      expect(received, hasLength(1));
      expect(sent, hasLength(1));
      await mac.receiveLayout('win', sent.single);
      expect((await mac.settings('win')).layout, second);
    },
  );

  test(
    'asymmetric Mac 14-inch and Win 27-inch converge physical sizes and spans',
    () async {
      final winBackend = _Backend()
        ..displayWidthMm = 597
        ..displayHeightMm = 336;
      final macBackend = _Backend()
        ..displayWidthMm = 302
        ..displayHeightMm = 196;
      final win = InputSharingCoordinator(backend: winBackend);
      final mac = InputSharingCoordinator(backend: macBackend);
      addTearDown(win.close);
      addTearDown(mac.close);
      await win.authorize('mac', _layout);
      await mac.authorize('win', _layout);
      win.sendLayout = (_, _, data) => mac.receiveLayout('win', data);
      mac.sendLayout = (_, _, data) => win.receiveLayout('mac', data);

      // Win places Mac bottom-aligned on its right edge (+70mm).
      const winSize = (widthMm: 597, heightMm: 336);
      const macSize = (widthMm: 302, heightMm: 196);
      final bottomAligned = InputSharingLayout.aligned(
        displayId: 'display',
        edge: InputSharingEdge.right,
        alignment: (
          span: computeEdgeSpanFromOffsetMm(
            local: winSize,
            peer: macSize,
            edge: InputSharingEdge.right,
            offsetMm: 70,
          ),
          offsetMm: 70,
        ),
      );
      await win.authorize('mac', bottomAligned);
      // Allow background one-shot local display advertisement from Mac to settle.
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final macSnap = await mac.settings('win');
      final winSnap = await win.settings('mac');
      expect(macSnap.peerDisplay, winSize);
      expect(winSnap.peerDisplay, macSize);
      expect(macSnap.layout!.edge, InputSharingEdge.left);
      expect(macSnap.layout!.offsetMm, -70);
      expect(macSnap.layout!.low, 0);
      expect(macSnap.layout!.high, 65535);
      expect(winSnap.layout!.edge, InputSharingEdge.right);
      expect(winSnap.layout!.offsetMm, 70);
      expect(winSnap.layout!.low, closeTo((140 / 336 * 65535).round(), 1));
      expect(winSnap.layout!.high, 65535);
    },
  );

  test(
    'restoring pre-existing grants without display sizes advertises and converges',
    () async {
      final winBackend = _Backend()
        ..displayWidthMm = 597
        ..displayHeightMm = 336
        ..saved =
            '{"peer":"mac","pairing":"current-pairing","layout":{"display":"display","edge":3,"low":0,"high":65535,"shortcuts":0,"clipboard":true,"pollingRateHz":1000,"edgeMapping":0},"revision":50,"syncedRevision":50}';
      final macBackend = _Backend()
        ..displayWidthMm = 286
        ..displayHeightMm = 179
        ..saved =
            '{"peer":"win","pairing":"current-pairing","layout":{"display":"display","edge":2,"low":0,"high":65535,"shortcuts":0,"clipboard":true,"pollingRateHz":1000,"edgeMapping":0},"revision":50,"syncedRevision":50}';
      final win = InputSharingCoordinator(backend: winBackend);
      final mac = InputSharingCoordinator(backend: macBackend);
      addTearDown(win.close);
      addTearDown(mac.close);
      win.sendLayout = (_, _, data) => mac.receiveLayout('win', data);
      mac.sendLayout = (_, _, data) => win.receiveLayout('mac', data);

      await win.restore();
      await mac.restore();
      await Future<void>.delayed(const Duration(milliseconds: 40));

      final winSnap = await win.settings('mac');
      final macSnap = await mac.settings('win');
      expect(winSnap.peerDisplay, const (widthMm: 286, heightMm: 179));
      expect(macSnap.peerDisplay, const (widthMm: 597, heightMm: 336));
    },
  );

  test(
    'retries failed display-size advertisement automatically while connected',
    () async {
      final winBackend = _Backend()
        ..displayWidthMm = 597
        ..displayHeightMm = 336;
      final macBackend = _Backend()
        ..displayWidthMm = 286
        ..displayHeightMm = 179;
      final win = InputSharingCoordinator(
        backend: winBackend,
        schedule: const InputSharingSchedule(
          reconnectBackoff: [Duration(milliseconds: 20)],
        ),
      );
      final mac = InputSharingCoordinator(
        backend: macBackend,
        schedule: const InputSharingSchedule(
          reconnectBackoff: [Duration(milliseconds: 20)],
        ),
      );
      addTearDown(win.close);
      addTearDown(mac.close);
      await win.authorize('mac', _layout);
      await mac.authorize('win', _layout);

      var macAttempts = 0;
      win.sendLayout = (_, _, data) => mac.receiveLayout('win', data);
      mac.sendLayout = (_, _, data) async {
        macAttempts++;
        // Simulate stale peer port on first attempt right after peer restart.
        if (macAttempts == 1) return false;
        return win.receiveLayout('mac', data);
      };

      await win.authorize('mac', _layout.withOptions(pollingRateHz: 500));
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(macAttempts, greaterThanOrEqualTo(2));
      expect((await win.settings('mac')).peerDisplay, const (
        widthMm: 286,
        heightMm: 179,
      ));
    },
  );

  test(
    'syncs local and peer wallpaper thumbnails once without echo loops',
    () async {
      final winThumb = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
      final macThumb = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 4, 5, 6]);
      final winBackend = _Backend()..wallpapers = {'display': winThumb};
      final macBackend = _Backend()..wallpapers = {'display': macThumb};
      final win = InputSharingCoordinator(backend: winBackend);
      final mac = InputSharingCoordinator(backend: macBackend);
      addTearDown(win.close);
      addTearDown(mac.close);
      var winSent = 0;
      var macSent = 0;
      win.sendWallpaper = (_, _, bytes) async {
        winSent++;
        return mac.receiveWallpaper('win', bytes);
      };
      mac.sendWallpaper = (_, _, bytes) async {
        macSent++;
        return win.receiveWallpaper('mac', bytes);
      };

      await win.authorize('mac', _layout);
      await mac.authorize('win', _layout);
      await win.settings('mac');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final winSnap = await win.settings('mac');
      final macSnap = await mac.settings('win');
      expect(winSnap.displayWallpapers['display'], winThumb);
      expect(winSnap.peerWallpaper, macThumb);
      expect(macSnap.displayWallpapers['display'], macThumb);
      expect(macSnap.peerWallpaper, winThumb);
      expect(winSent, 1);
      expect(macSent, 1);
    },
  );

  test(
    'HTTP 200 peerDisplay reply persists and recomputes span without being clobbered',
    () async {
      final winBackend = _Backend()
        ..displayWidthMm = 597
        ..displayHeightMm = 336
        ..saved =
            '{"peer":"mac","pairing":"current-pairing","layout":{"display":"display","edge":3,"low":0,"high":65535,"offsetMm":0,"shortcuts":0,"clipboard":true,"pollingRateHz":1000,"edgeMapping":1},"revision":50,"syncedRevision":50,"localDisplay":{"w":597,"h":336},"syncedLocalDisplay":{"w":597,"h":336}}';
      final win = InputSharingCoordinator(backend: winBackend);
      addTearDown(win.close);
      win.sendLayout = (peerId, _, _) async {
        // Simulate HTTP 200 response carrying Mac's 13-inch physical size
        // before sendLayout resolves and _markLayoutSynced runs.
        await win.receivePeerDisplay(peerId, 286, 179);
        return true;
      };

      await win.restore();
      await Future<void>.delayed(const Duration(milliseconds: 40));

      final snap = await win.settings('mac');
      expect(snap.peerDisplay, const (widthMm: 286, heightMm: 179));
      expect(
        snap.layout!.low,
        closeTo(((597 - 286) / 2 / 597 * 65535).round(), 2),
      );
      expect(
        snap.layout!.high,
        closeTo(((597 + 286) / 2 / 597 * 65535).round(), 2),
      );
    },
  );

  test('untrusted or malformed layout updates never replace a grant', () async {
    final backend = _Backend();
    final owner = InputSharingCoordinator(backend: backend);
    addTearDown(owner.close);
    final update = {
      'revision': 1,
      'edge': 2,
      'low': 0,
      'high': 60000,
      'offsetMm': 0,
      'displayWidthMm': 527,
      'displayHeightMm': 296,
      'pollingRateHz': 250,
      'edgeMapping': 1,
    };
    expect(await owner.receiveLayout('peer', update), isFalse);
    await owner.authorize('peer', _layout);
    final original = backend.saved;
    expect(await owner.receiveLayout('other', update), isFalse);
    for (final bad in [
      {'edge': 4},
      {'low': 61000},
      {'offsetMm': 20000},
      {'displayWidthMm': 10},
      {'displayHeightMm': 9999},
      {'edgeMapping': 2},
      {'pollingRateHz': 888},
      {'revision': -1},
      {'clipboard': 1},
    ]) {
      expect(await owner.receiveLayout('peer', {...update, ...bad}), isFalse);
    }
    backend.fingerprint = 'replaced';
    expect(await owner.receiveLayout('peer', update), isFalse);
    expect(backend.saved, original);
    expect(backend.slots, hasLength(1));
  });

  test(
    'LAN preflights run off the input queue and ignore late results',
    () async {
      final backend = _Backend()
        ..priority = InputSharingRoute.lanFirst
        ..route = false;
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 5),
        ),
      );
      addTearDown(controller.close);
      await controller.authorize('paired', _layout);
      await controller.start('paired', _layout);
      final slot = backend.slots.single..currentPhase = InputSharingPhase.local;
      slot.tickets.addAll([1, 2]);
      backend.check = Completer<bool>();
      await backend.started.future;
      await slot.nextPoll.future;
      expect(backend.checked, [1]);
      backend.check!.complete(false);
      backend.check = null;
      await slot.nextPoll.future;
      await slot.nextPoll.future;
      expect(slot.verifiedTickets, contains(2));
      backend.check = Completer<bool>();
      backend.started = Completer<void>();
      slot.tickets.add(4);
      await backend.started.future;
      await controller.stop('paired');
      expect(backend.stillCurrent!(), isFalse);
      backend.check!.complete(true);
      await controller.settings('paired');
      expect(slot.verifiedTickets, isNot(contains(4)));
    },
  );

  test('only an authorized manual start can open system pairing', () async {
    final backend = _Backend()
      ..priority = InputSharingRoute.lanFirst
      ..route = false;
    final controller = InputSharingCoordinator(
      backend: backend,
      schedule: const InputSharingSchedule(probeWait: Duration.zero),
    );
    addTearDown(controller.close);
    expect(
      await controller.pairAndStart('paired', _layout),
      InputSharingResult.trust,
    );
    await controller.authorize('paired', _layout);
    final slot = backend.slots.single;
    backend.autoConnect = true;
    await controller.restore();
    await controller.retrySaved();
    await Future<void>.delayed(Duration.zero);
    await controller.settings('paired');
    expect(slot.prompts, isEmpty);
    backend.autoConnect = false;
    await controller.stop('paired');
    await controller.toggleSaved();
    expect(slot.prompts, [false]);
    await controller.stop('paired');
    slot.outcome = BluetoothPreparation.selected;
    expect(
      await controller.toggleSaved(chooseBluetooth: true),
      InputSharingResult.ok,
    );
    expect(slot.prompts, [false, true]);
    expect(backend.attempts, [
      'lan',
      'lan',
      'bluetooth',
      'lan',
      'bluetooth',
      'selected',
    ]);
    await controller.stop('paired');
    backend.priority = InputSharingRoute.lanOnly;
    expect(
      await controller.pairAndStart('paired', _layout),
      InputSharingResult.unavailable,
    );
    expect(slot.prompts, hasLength(2));
  });

  test(
    'cancel does not dial, pairing errors can still fall back to LAN',
    () async {
      final backend = _Backend()..priority = InputSharingRoute.lanFirst;
      final controller = InputSharingCoordinator(backend: backend);
      addTearDown(controller.close);
      await controller.authorize('paired', _layout);
      final slot = backend.slots.single
        ..outcome = BluetoothPreparation.cancelled;
      expect(
        await controller.pairAndStart('paired', _layout),
        InputSharingResult.cancelled,
      );
      expect(backend.attempts, isEmpty);
      slot.outcome = BluetoothPreparation.failed;
      expect(
        await controller.pairAndStart('paired', _layout),
        InputSharingResult.ok,
      );
      expect(backend.attempts, ['lan']);
      await controller.stop('paired');
      backend.route = false;
      expect(
        await controller.pairAndStart('paired', _layout),
        InputSharingResult.pairing,
      );
    },
  );

  test(
    'a late OS selection cannot outlive a stop, revoke or changed grant',
    () async {
      for (final action in ['stop', 'revoke', 'replace', 'disable', 'close']) {
        final backend = _Backend()..priority = InputSharingRoute.lanFirst;
        final controller = InputSharingCoordinator(backend: backend);
        addTearDown(controller.close);
        await controller.authorize('paired', _layout);
        final slot = backend.slots.single
          ..pending = Completer<BluetoothPreparation>();
        final start = controller.pairAndStart('paired', _layout);
        await slot.pickerOpened.future;
        expect(
          await controller.start('paired', _layout),
          InputSharingResult.busy,
        );
        switch (action) {
          case 'stop':
            await controller.stop('paired');
          case 'revoke':
            await controller.revoke('paired');
          case 'replace':
            backend.fingerprint = 'different';
          case 'disable':
            backend.priority = InputSharingRoute.lanOnly;
          case 'close':
            await controller.close();
        }
        slot.pending!.complete(BluetoothPreparation.selected);
        expect(await start, isNot(InputSharingResult.ok));
        expect(backend.attempts, isEmpty);
      }
    },
  );

  test(
    'revocation during alternate route setup cannot resurrect the slot',
    () async {
      final backend = _Backend()..priority = InputSharingRoute.lanFirst;
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 10),
        ),
      );
      addTearDown(controller.close);
      await controller.authorize('paired', _layout);
      await controller.pairAndStart('paired', _layout);
      final slot = backend.slots.single;
      backend.fingerprint = null;
      slot.currentPhase = InputSharingPhase.disconnected;
      await slot.nextPoll.future;
      await controller.settings('paired');
      expect(controller.phaseFor('paired'), InputSharingPhase.off);
      expect(backend.saved, isNull);
      expect(slot.starts, 0);
      expect(slot.closed, isTrue);
    },
  );

  test(
    'LAN failure uses Bluetooth without restarting after session loss',
    () async {
      final backend = _Backend()
        ..route = false
        ..priority = InputSharingRoute.lanFirst;
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 10),
        ),
      );
      addTearDown(controller.close);
      await controller.authorize('paired', _layout);
      expect(await controller.start('paired', _layout), InputSharingResult.ok);
      expect(backend.attempts, ['lan', 'bluetooth']);
      final slot = backend.slots.single;
      slot.currentPhase = InputSharingPhase.local;
      await slot.nextPoll.future;
      await controller.settings('paired');
      slot.currentPhase = InputSharingPhase.disconnected;
      await slot.nextPoll.future;
      await controller.settings('paired');
      expect(backend.attempts, ['lan', 'bluetooth']);
    },
  );

  test(
    'LAN start and explicit radio pairing both fall back once on handshake failure',
    () async {
      for (final explicit in [true, false]) {
        final backend = _Backend()..priority = InputSharingRoute.lanFirst;
        final controller = InputSharingCoordinator(
          backend: backend,
          schedule: const InputSharingSchedule(
            pollInterval: Duration(milliseconds: 10),
          ),
        );
        addTearDown(controller.close);
        await controller.authorize('paired', _layout);
        expect(
          await controller.toggleSaved(chooseBluetooth: explicit),
          InputSharingResult.ok,
        );
        final slot = backend.slots.single;
        slot.currentPhase = InputSharingPhase.disconnected;
        await slot.nextPoll.future;
        await controller.settings('paired');
        expect(
          backend.attempts,
          explicit ? ['bluetooth', 'lan'] : ['lan', 'bluetooth'],
        );
        expect(controller.phaseFor('paired'), InputSharingPhase.connecting);
        await controller.stop('paired');
        await slot.nextPoll.future;
        expect(backend.attempts.length, 2);
      }
    },
  );

  test(
    'unavailable routes and replaced trust do not bypass authorization',
    () async {
      final backend = _Backend()
        ..priority = InputSharingRoute.lanFirst
        ..route = false;
      final controller = InputSharingCoordinator(backend: backend);
      addTearDown(controller.close);
      await controller.authorize('paired', _layout);
      expect(await controller.start('paired', _layout), InputSharingResult.ok);
      expect(backend.attempts, ['lan', 'bluetooth']);
      await controller.stop('paired');
      backend.radio = false;
      backend.route = true;
      expect(
        await controller.pairAndStart('paired', _layout),
        InputSharingResult.ok,
      );
      expect(backend.attempts, ['lan', 'bluetooth', 'bluetooth', 'lan']);
      await controller.stop('paired');
      backend.fingerprint = null;
      expect(
        await controller.start('paired', _layout),
        InputSharingResult.trust,
      );
      expect(backend.attempts.length, 4);
    },
  );

  test(
    'tray, startup and revoked trust share one saved authorization',
    () async {
      final changes = StreamController<void>.broadcast(sync: true);
      addTearDown(changes.close);
      final backend = _Backend()..pairingChanges = changes.stream;
      final controller = InputSharingCoordinator(backend: backend);
      addTearDown(controller.close);
      expect(await controller.toggleSaved(), InputSharingResult.unavailable);
      expect(await controller.requestPermission('listen'), isTrue);
      await controller.authorize('paired', _layout);
      expect((await controller.settings('paired')).layout, _layout);
      backend.autoConnect = false;
      await controller.restore();
      expect(backend.slots.single.starts, 0);
      backend.autoConnect = true;
      await controller.retrySaved();
      await controller.settings('paired');
      expect(backend.slots.single.starts, 1);
      backend.autoConnect = false;
      expect(
        await controller.authorize('other', _layout),
        InputSharingResult.busy,
      );
      expect(await controller.toggleSaved(), InputSharingResult.ok);
      expect(controller.phaseFor('paired'), InputSharingPhase.ready);
      expect(await controller.toggleSaved(), InputSharingResult.ok);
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
      final controller = InputSharingCoordinator(backend: backend);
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

  test(
    'status failure still warns and recovers when close also fails',
    () async {
      final backend = _Backend();
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 10),
          reattachInterval: Duration(milliseconds: 20),
        ),
      );
      addTearDown(controller.close);
      final warnings = <InputSharingFailure>[];
      controller.onFailure = warnings.add;
      await controller.authorize('paired', _layout);
      await controller.start('paired', _layout);
      final old = backend.slots.single;
      old.failClose = true;
      old.failPoll = true;
      await old.nextPoll.future.timeout(const Duration(seconds: 2));
      await controller.settings('paired');
      expect(warnings, [InputSharingFailure.status]);
      expect(old.closed, isTrue);
      expect(backend.slots, hasLength(2));
      expect(controller.phaseFor('paired'), InputSharingPhase.ready);
      expect(backend.slots.last.starts, 0);
    },
  );

  test('active session loss warns once and manual stop stays quiet', () async {
    final backend = _Backend();
    final controller = InputSharingCoordinator(
      backend: backend,
      schedule: const InputSharingSchedule(
        pollInterval: Duration(milliseconds: 10),
      ),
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
    slot.currentPhase = InputSharingPhase.disconnected;
    await reported.future.timeout(const Duration(seconds: 2));
    await slot.nextPoll.future.timeout(const Duration(seconds: 2));
    expect(warnings, [InputSharingFailure.connection]);

    await controller.start('paired', _layout);
    await controller.stop('paired');
    expect(controller.phaseFor('paired'), InputSharingPhase.ready);
    expect(warnings, hasLength(1));

    reported = Completer<void>();
    await controller.start('paired', _layout);
    slot.currentPhase = InputSharingPhase.off;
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

  test(
    'remembered consent can receive after startup and starts only on intent',
    () async {
      final backend = _Backend();
      final first = InputSharingCoordinator(backend: backend);
      expect(await first.start('paired', _layout), InputSharingResult.trust);
      expect(backend.slots, isEmpty);
      expect(await first.authorize('paired', _layout), InputSharingResult.ok);
      expect(first.phaseFor('paired'), InputSharingPhase.ready);
      expect(backend.slots.single.starts, 0);
      await first.close();
      expect(backend.slots.single.closed, isTrue);

      final second = InputSharingCoordinator(backend: backend);
      addTearDown(second.close);
      await second.restore();
      expect(backend.slots, hasLength(2));
      expect(backend.slots.last.starts, 0);
      expect(second.phaseFor('paired'), InputSharingPhase.ready);
      expect(await second.start('paired', _layout), InputSharingResult.ok);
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
      final controller = InputSharingCoordinator(backend: backend);
      addTearDown(controller.close);
      expect(
        await controller.authorize('paired', _layout),
        InputSharingResult.ok,
      );
      backend.fingerprint = 'replacement-pairing';
      expect(
        await controller.start('paired', _layout),
        InputSharingResult.trust,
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
      final controller = InputSharingCoordinator(backend: backend);
      addTearDown(controller.close);
      expect(
        await controller.authorize('paired', _layout),
        InputSharingResult.permission,
      );
      backend.allowed = true;
      backend.connected = false;
      expect(
        await controller.authorize('paired', _layout),
        InputSharingResult.layout,
      );
      backend.connected = true;
      expect(
        await controller.authorize('paired', _layout),
        InputSharingResult.ok,
      );
      backend.route = false;
      expect(
        await controller.start('paired', _layout),
        InputSharingResult.route,
      );
      expect(backend.slots.single.starts, 0);
    },
  );

  test(
    'Mac hot-plug resumes on the external display then falls back',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final backend = _Backend();
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 10),
          reattachInterval: Duration(milliseconds: 35),
        ),
      );
      final warnings = <InputSharingFailure>[];
      controller.onFailure = warnings.add;
      final layout = _layout
          .place(-1, .25)
          .withOptions(syncClipboard: false, pollingRateHz: 500);
      try {
        await controller.authorize('paired', layout);
        await controller.start('paired', layout);
        final saved = backend.saved;
        final first = backend.slots.single;
        first.currentPhase = InputSharingPhase.receiving;
        await first.nextPoll.future;
        await controller.settings('paired');
        backend.external = true;
        first.displayChanged = true;
        first.currentPhase = InputSharingPhase.off;
        await first.nextPoll.future;
        final screen = (await controller.settings('paired')).layout!;
        expect(screen.displayId, 'external');
        expect(screen.options, layout.options);
        expect(screen.span, layout.span);
        expect(screen.edge, layout.edge);
        expect(backend.attached.last, screen);
        expect(backend.slots.last.starts, 1);
        expect(first.closed, isTrue);
        expect(warnings, isEmpty);
        expect(backend.saved, saved);

        // A dock can briefly leave the desktop without any screens.
        backend.external = false;
        backend.connected = false;
        backend.slots.last
          ..displayChanged = true
          ..currentPhase = InputSharingPhase.off;
        await backend.slots.last.nextPoll.future;
        await controller.settings('paired');
        expect(controller.phaseFor('paired'), InputSharingPhase.off);
        backend.connected = true;
        await backend.nextAttach.future.timeout(const Duration(seconds: 2));
        await controller.settings('paired');
        expect(backend.attached.last, layout);
        expect(backend.slots.last.starts, 1);
        expect(backend.saved, saved);
        expect(warnings, isEmpty);
      } finally {
        await controller.close();
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  test(
    'Mac restores a missing external screen without losing the grant',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final backend = _Backend()..external = true;
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 10),
          reattachInterval: Duration(milliseconds: 35),
        ),
      );
      const dock = InputSharingLayout(
        displayId: 'external',
        edge: InputSharingEdge.top,
      );
      try {
        await controller.authorize('paired', dock);
        final saved = backend.saved;
        backend.external = false;
        backend.slots.single
          ..displayChanged = true
          ..currentPhase = InputSharingPhase.off;
        await backend.slots.last.nextPoll.future;
        await controller.settings('paired');
        expect(backend.attached.last.displayId, 'display');
        expect(backend.slots.last.starts, 0);
        backend.autoConnect = true;
        await controller.retrySaved();
        await controller.settings('paired');
        expect(backend.saved, saved);
        expect(backend.slots.last.starts, 1);
        await controller.stop('paired');
        backend.external = true;
        backend.slots.last
          ..displayChanged = true
          ..currentPhase = InputSharingPhase.off;
        await backend.slots.last.nextPoll.future;
        await controller.settings('paired');
        expect(backend.attached.last, dock);
        expect(backend.slots.last.starts, 0);
        expect(backend.saved, saved);
      } finally {
        await controller.close();
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  test(
    'Mac dock reconnect waits for LAN and cancels on explicit stop',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final backend = _Backend();
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 10),
          reattachInterval: Duration(milliseconds: 40),
        ),
      );
      try {
        await controller.authorize('paired', _layout);
        await controller.start('paired', _layout);
        backend.external = true;
        backend.route = false;
        backend.slots.single
          ..displayChanged = true
          ..currentPhase = InputSharingPhase.off;
        await backend.slots.last.nextPoll.future;
        await controller.settings('paired');
        expect(backend.slots.last.starts, 0);
        backend.route = true;
        await backend.nextAttach.future.timeout(const Duration(seconds: 2));
        await controller.settings('paired');
        expect(backend.slots.last.starts, 1);
        expect(backend.attached.last.displayId, 'external');

        backend.external = false;
        backend.connected = false;
        backend.slots.last
          ..displayChanged = true
          ..currentPhase = InputSharingPhase.off;
        await backend.slots.last.nextPoll.future;
        await controller.stop('paired');
        backend.connected = true;
        await backend.nextAttach.future.timeout(const Duration(seconds: 2));
        await controller.settings('paired');
        expect(backend.slots.last.starts, 0);
        expect(backend.attached.last, _layout);
      } finally {
        await controller.close();
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  test(
    'automatically re-attaches after display hot-plug closes native slot',
    () async {
      final backend = _Backend();
      final controller = InputSharingCoordinator(
        backend: backend,
        schedule: const InputSharingSchedule(
          pollInterval: Duration(milliseconds: 20),
          reattachInterval: Duration(milliseconds: 30),
        ),
      );
      addTearDown(controller.close);

      expect(
        await controller.authorize('paired', _layout),
        InputSharingResult.ok,
      );
      expect(backend.slots, hasLength(1));

      // Simulate native closing the slot on WM_DISPLAYCHANGE while the
      // selected display is still connected.
      backend.slots.single.currentPhase = InputSharingPhase.off;
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(backend.slots, hasLength(2));
      expect(controller.phaseFor('paired'), InputSharingPhase.ready);

      // Simulate selected display unplugged, then plugged back in later.
      backend.connected = false;
      backend.slots.last.currentPhase = InputSharingPhase.off;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(backend.slots, hasLength(2));
      expect(controller.phaseFor('paired'), InputSharingPhase.off);

      backend.connected = true;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(backend.slots, hasLength(3));
      expect(controller.phaseFor('paired'), InputSharingPhase.ready);
    },
  );
}

class _Backend implements InputSharingBackend {
  String? saved;
  String? fingerprint = 'current-pairing';
  bool allowed = true;
  bool connected = true;
  bool external = false;
  final attached = <InputSharingLayout>[];
  Completer<void> nextAttach = Completer<void>();
  bool route = true;
  bool radio = true;
  final attempts = <String>[];
  final checked = <int>[];
  bool Function()? stillCurrent;
  Completer<bool>? check;
  Completer<void> started = Completer<void>();
  @override
  InputSharingRoute priority = InputSharingRoute.lanOnly;
  @override
  bool autoConnect = false;
  final slots = <_Slot>[];

  /// Keeps trust changes under explicit test control.
  @override
  Stream<void> pairingChanges = const Stream.empty();

  /// Keeps peer discovery wake events under explicit test control.
  @override
  Stream<String> peerDiscoveries = const Stream.empty();

  /// No-op discovery probe in coordinator baseline unit tests.
  @override
  Future<void> probeDiscovery() async {}

  /// No-op tray state sync in coordinator baseline unit tests.
  @override
  Future<void> setKeepAliveState({
    required bool active,
    required bool reconnecting,
  }) async {}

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
  Future<bool> prepareDirect(
    String peerId,
    String pairing, {
    InputLanCandidate? candidate,
    bool Function()? isCurrent,
  }) async {
    if (candidate != null) {
      stillCurrent = isCurrent;
      checked.add(candidate.ticket);
      if (!started.isCompleted) started.complete();
      return check?.future ?? Future.value(true);
    }
    attempts.add('lan');
    return route;
  }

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
  int displayWidthMm = 527;
  int displayHeightMm = 296;

  @override
  Future<List<InputSharingDisplay>> displays({String? preferred}) async => [
    if (external)
      (
        id: 'external',
        label: 'Monitor',
        x: -1920,
        y: 0,
        width: 1920,
        height: 1080,
        widthMm: 0,
        heightMm: 0,
        isPrimary: false,
      ),
    if (connected)
      (
        id: 'display',
        label: 'Test display',
        x: 0,
        y: 0,
        width: 1920,
        height: 1080,
        widthMm: displayWidthMm,
        heightMm: displayHeightMm,
        isPrimary: true,
      ),
  ];

  /// Optional test wallpaper thumbnails keyed by display ID.
  Map<String, Uint8List> wallpapers = const {};

  /// Returns fixture wallpaper thumbnails for local displays.
  @override
  Future<Map<String, Uint8List>> displayWallpapers() async => wallpapers;

  /// Reports no OS display writing capability in legacy coordinator tests.
  @override
  Future<bool> canArrangeDisplays() async => false;

  /// Stub apply returning unsupported for legacy coordinator tests.
  @override
  Future<DisplayArrangementOutcome> applyDisplayArrangement(
    List<InputDisplayOrigin> origins,
  ) async => DisplayArrangementOutcome.unsupported;

  /// Stub confirm returning false for legacy coordinator tests.
  @override
  Future<bool> confirmDisplayArrangement() async => false;

  /// Stub revert returning none for legacy coordinator tests.
  @override
  Future<DisplayArrangementOutcome> revertDisplayArrangement() async =>
      DisplayArrangementOutcome.none;

  /// Records each attachment so tests can detect slot replacement.
  @override
  Future<InputSharingSlot?> attach(
    String peerId,
    String pairing,
    InputSharingLayout layout,
  ) async {
    nextAttach.complete();
    nextAttach = Completer<void>();
    attached.add(layout);
    final slot = _Slot(this);
    slots.add(slot);
    return slot;
  }
}

class _Slot implements InputSharingSlot {
  _Slot(this.backend);
  final _Backend backend;

  final tickets = <int>[];
  final verifiedTickets = <int>[];

  /// Return one address at a time as the authenticated radio would.
  @override
  InputLanCandidate? nextCandidate() => tickets.isEmpty
      ? null
      : (ticket: tickets.removeAt(0), ip: '10.1.2.3', port: 7123);

  /// Capture completed preflights for this session.
  @override
  void verified(int ticket) => verifiedTickets.add(ticket);

  BluetoothPreparation outcome = BluetoothPreparation.ready;
  final prompts = <bool>[];
  final pickerOpened = Completer<void>();
  Completer<BluetoothPreparation>? pending;

  /// Simulates returning from the native picker without pairing real devices.
  @override
  Future<BluetoothPreparation> prepareBluetooth({required bool choose}) async {
    prompts.add(choose);
    if (!pickerOpened.isCompleted) pickerOpened.complete();
    return pending == null ? outcome : await pending!.future;
  }

  /// Simulates a desktop accepting or refusing the radio operation.
  @override
  Future<bool> startBluetooth({bool selected = false}) async {
    backend.attempts.add(selected ? 'selected' : 'bluetooth');
    return backend.radio;
  }

  /// No physical radio is needed in this fixture.
  @override
  Future<void> enableBluetooth(bool enabled) async {}

  @override
  bool displayChanged = false;
  bool closed = false;
  bool failPoll = false;
  bool failClose = false;
  Completer<void> nextPoll = Completer<void>();
  int starts = 0;
  InputSharingPhase currentPhase = InputSharingPhase.ready;

  /// Records release of this specific slot.
  @override
  Future<void> close() async {
    closed = true;
    if (failClose) throw StateError('desktop unavailable');
  }

  /// Leaves the simulated adapter available after a stop.
  @override
  Future<void> end() async => currentPhase = InputSharingPhase.ready;

  /// Exposes the phase selected by the test.
  @override
  Future<InputSharingPhase> phase() async {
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
