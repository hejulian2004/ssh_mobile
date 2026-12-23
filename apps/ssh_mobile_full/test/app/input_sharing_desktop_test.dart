// Tests the desktop channel, key maps, session phases and native lease release.
import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_transport/network_transport.dart';
import 'package:ssh_mobile/app/app_runtime.dart';
import 'package:ssh_mobile/app/input_sharing_coordinator.dart';
import 'package:ssh_mobile/app/input_sharing_desktop.dart';
import 'package:ssh_mobile/services/app_settings.dart';

import 'support/app_runtime_test_support.dart';

const _layout = CollaborationLayout(
  displayId: 'main',
  edge: CollaborationEdge.left,
  span: (low: 12, high: 60000),
);

final class _IdleRealtime extends Fake implements NetworkRealtimeGateway {
  /// Allows passive observation without creating a native media session.
  @override
  Stream<Never> get events => const Stream.empty();
}

final class _InputGateway
    implements NetworkCommandGateway, NetworkInputSharingGateway {
  _InputGateway(this._delegate);
  final NetworkCommandGateway _delegate;
  int leases = 0;

  /// Preserve the shared runtime's normal event subscription.
  @override
  Stream<Uint8List> get events => _delegate.events;

  /// Forward unrelated commands to the in-memory runtime.
  @override
  TransportOperationStatus sendCommand(Uint8List command) =>
      _delegate.sendCommand(command);

  /// Make any unauthorized attempt to allocate a native owner observable.
  @override
  NetworkInputLease createInputLease(String peerId, Uint8List pinnedKeys) {
    leases++;
    return _Lease();
  }
}

final class _Lease implements NetworkInputLease {
  int releases = 0;
  int offeredPort = 0;
  int verified = 0;

  /// Return a transient candidate only once a local control port is supplied.
  @override
  int lanCandidate(int port) {
    offeredPort = port;
    return port == 0 ? 0 : (7 << 48) | (0x0a010203 << 16) | 8080;
  }

  /// Record the ticket returned by the authenticated preflight.
  @override
  bool lanVerified(int ticket) {
    verified = ticket;
    return true;
  }

  /// Opaque fixture identifier returned to the runner.
  @override
  int get token => 42;

  /// Records exactly how many times ownership was relinquished.
  @override
  void close() => releases++;
}

/// Verifies the platform boundary without real input access or a listener.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = AppInputSharingDesktop.channel;
  late AppRuntime runtime;
  late FakeNetworkRuntime network;
  late AppInputSharingDesktop desktop;
  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    network = FakeNetworkRuntime(realtimeGateway: _IdleRealtime());
    final harness = await newRuntimeHarness(
      networkRuntime: network,
      disposeLogger: false,
      startPendingInitialization: false,
    );
    addTearDown(harness.close);
    runtime = await harness.createFuture;
    addTearDown(runtime.dispose);
    desktop = AppInputSharingDesktop(runtime);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });

  test(
    'an input-capable gateway cannot obtain a lease without a grant',
    () async {
      final gateway = _InputGateway(network.gateway);
      network.commandOverride = gateway;
      final before = network.openCommandGatewayCalls;
      expect(await desktop.attach('unknown', 'stale', _layout), isNull);
      expect(network.openCommandGatewayCalls, greaterThan(before));
      expect(gateway.leases, 0);
    },
  );

  test('no grant or gateway can bypass LAN authorization', () async {
    expect(await desktop.pairing('unknown', activate: false), isNull);
    expect(await desktop.prepareDirect('unknown', 'stale'), isFalse);
    expect(
      await desktop.prepareDirect(
        'unknown',
        'stale',
        candidate: (ticket: 1, ip: '10.1.2.3', port: 7123),
        isCurrent: () => false,
      ),
      isFalse,
    );
    expect(await desktop.attach('unknown', 'stale', _layout), isNull);
    await desktop.save('value');
    expect(await desktop.load(), 'value');
    await desktop.save(null);
    expect(await desktop.load(), isNull);
    expect(desktop.pairingChanges.isBroadcast, isTrue);
    expect(desktop.peerDiscoveries.isBroadcast, isTrue);
    await desktop.probeDiscovery();
    final trayCalls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      trayCalls.add(call);
      return null;
    });
    await desktop.setKeepAliveState(active: true, reconnecting: true);
    expect(trayCalls.single.method, 'setKeepAliveState');
    expect(trayCalls.single.arguments, {'active': true, 'reconnecting': true});
  });

  test(
    'desktop permissions fail closed and malformed displays are omitted',
    () async {
      for (final missing in [true, false]) {
        messenger.setMockMethodCallHandler(
          channel,
          missing
              ? null
              : (_) async => throw PlatformException(code: 'unavailable'),
        );
        expect(await desktop.permitted(), isFalse);
        expect(await desktop.missingPermissions(), isEmpty);
        expect(await desktop.requestPermission('listen'), isFalse);
        expect(await desktop.displays(), isEmpty);
      }
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => switch (call.method) {
          'permitted' => true,
          'missingPermissions' => ['listen'],
          'requestPermission' => call.arguments == 'listen',
          'displays' => [
            null,
            {'id': 'bad'},
            {
              'id': 'main',
              'label': 'Screen',
              'x': -100,
              'y': 0,
              'width': 100,
              'height': 200,
              'widthMm': 120,
            },
          ],
          _ => throw StateError(call.method),
        },
      );
      expect(await desktop.permitted(), isTrue);
      expect(await desktop.missingPermissions(), ['listen']);
      expect(await desktop.requestPermission('listen'), isTrue);
      final screen = (await desktop.displays()).single;
      expect(screen.id, 'main');
      expect(screen.widthMm, 120);
      expect(screen.heightMm, 0);
      expect(screen.x, -100);
    },
  );

  test(
    'candidate preflight keeps the ticket and local HTTPS port on one lease',
    () async {
      messenger.setMockMethodCallHandler(channel, (_) async => true);
      final lease = _Lease();
      final slot = (await DesktopInputSharingSlot.attach(
        lease,
        _layout,
        runtime.lanReceiverCoordinator.appSettings,
        controlPort: 7000,
      ))!;
      final candidate = slot.nextCandidate()!;
      expect(lease.offeredPort, 7000);
      expect(candidate.ip, '10.1.2.3');
      expect(candidate.port, 8080);
      final discovery = candidate.observation('known-peer');
      expect(discovery.deviceId, 'known-peer');
      expect(discovery.ip, '10.1.2.3');
      expect(discovery.controlPort, 8080);
      expect(discovery.advertisedNativePort, isNull);
      slot.verified(candidate.ticket);
      expect(lease.verified, candidate.ticket);
      await slot.close();
    },
  );

  test(
    'both runners receive physical Shift usages and release one lease',
    () async {
      for (final platform in [TargetPlatform.windows, TargetPlatform.macOS]) {
        debugDefaultTargetPlatformOverride = platform;
        final lease = _Lease();
        final calls = <MethodCall>[];
        var status = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return switch (call.method) {
            'start' || 'attach' => true,
            'status' => status,
            _ => null,
          };
        });
        final settings = runtime.lanReceiverCoordinator.appSettings;
        final slot = (await DesktopInputSharingSlot.attach(
          lease,
          _layout,
          settings,
        ))!;
        final args = calls.single.arguments as Map;
        expect(args['owner'], lease.token);
        expect(
          args['allowedNetworks'],
          settings.allowedNetworks.map((network) => network.cidr).toList(),
        );
        expect(args['low'], 0);
        expect(args['high'], 65535);
        final words = (args['keys'] as List).cast<int>();
        final keys = {
          for (var i = 0; i < words.length; i += 2) words[i]: words[i + 1],
        };
        expect(keys.values, containsAll([0xe1, 0xe5]));
        expect(lease.releases, 0);
        expect(await slot.start(), isTrue);
        await slot.enableBluetooth(true);
        expect(calls.last.method, 'enableBluetooth');
        expect(calls.last.arguments, isTrue);
        expect(await slot.startBluetooth(), isFalse);
        expect(calls.last.method, 'startBluetooth');
        for (final entry in {
          1: CollaborationPhase.ready,
          2: CollaborationPhase.connecting,
          3: CollaborationPhase.local,
          4: CollaborationPhase.crossing,
          5: CollaborationPhase.controlling,
          6: CollaborationPhase.receiving,
          7: CollaborationPhase.standby,
          -2: CollaborationPhase.disconnected,
          -3: CollaborationPhase.off,
          99: CollaborationPhase.off,
        }.entries) {
          status = entry.key;
          expect(await slot.phase(), entry.value);
          expect(
            slot.displayChanged,
            entry.key == -3 && platform == TargetPlatform.macOS,
          );
        }
        await slot.end();
        expect(lease.releases, 0);
        await slot.close();
        expect(lease.releases, 1);
        expect(calls.last.method, 'close');
      }
    },
  );

  test('the desktop reads the current route for each connection', () async {
    expect(desktop.priority, InputSharingRoute.lanOnly);
    for (final route in [
      InputSharingRoute.lanFirst,
      InputSharingRoute.lanOnly,
    ]) {
      await runtime.appSettings.setInputSharingRoute(route);
      expect(desktop.priority, route);
    }
  });

  test(
    'the system picker returns only a bounded outcome and consumes the selection',
    () async {
      final calls = <MethodCall>[];
      var reply = 'ready';
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'prepareBluetooth' ? reply : true;
      });
      final slot = (await DesktopInputSharingSlot.attach(
        _Lease(),
        _layout,
        runtime.lanReceiverCoordinator.appSettings,
      ))!;
      for (final outcome in BluetoothPreparation.values) {
        reply = outcome.name;
        expect(await slot.prepareBluetooth(choose: true), outcome);
        expect(calls.last.arguments, true);
      }
      reply = 'unknown';
      expect(
        await slot.prepareBluetooth(choose: false),
        BluetoothPreparation.failed,
      );
      expect(calls.last.arguments, false);
      expect(await slot.startBluetooth(selected: true), isTrue);
      expect(calls.last.arguments, true);
      await slot.close();
    },
  );

  test('missing or failed Bluetooth leaves the LAN lease usable', () async {
    for (final missing in [true, false]) {
      final lease = _Lease();
      final methods = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        if (call.method == 'prepareBluetooth' ||
            call.method == 'enableBluetooth' ||
            call.method == 'startBluetooth') {
          if (missing) throw MissingPluginException();
          throw PlatformException(code: 'radio_unavailable');
        }
        return true;
      });
      final slot = (await DesktopInputSharingSlot.attach(
        lease,
        _layout,
        runtime.lanReceiverCoordinator.appSettings,
      ))!;
      await slot.enableBluetooth(true);
      expect(
        await slot.prepareBluetooth(choose: true),
        BluetoothPreparation.failed,
      );
      expect(await slot.startBluetooth(), isFalse);
      expect(lease.releases, 0);
      expect(await slot.start(), isTrue);
      await slot.close();
      expect(lease.releases, 1);
      expect(methods, [
        'attach',
        'enableBluetooth',
        'prepareBluetooth',
        'startBluetooth',
        'start',
        'close',
      ]);
    }
  });

  test('native refusal and errors release the unattached lease', () async {
    for (final throws in [true, false]) {
      final lease = _Lease();
      messenger.setMockMethodCallHandler(channel, (_) async {
        if (throws) throw PlatformException(code: 'busy');
        return false;
      });
      expect(
        await DesktopInputSharingSlot.attach(
          lease,
          _layout,
          runtime.lanReceiverCoordinator.appSettings,
        ),
        isNull,
      );
      expect(lease.releases, 1);
    }
  });
}
