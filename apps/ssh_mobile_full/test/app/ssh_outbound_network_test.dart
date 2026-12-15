// Regression coverage for SSH outbound network.
import 'dart:async';
import 'package:app_core/app_core.dart' show OperationCancellation;
import 'dart:io';

import 'package:connection_core/connection_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ssh_mobile/app/ssh_outbound_network.dart';
import 'package:ssh_mobile/app/ssh_outbound_network_page.dart';
import 'package:ssh_mobile/services/app_settings.dart';

/// Exercise SSH outbound network behavior and failure cases.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const methodChannel = MethodChannel('ssh_mobile/macos_direct_socket');
  const eventChannel = EventChannel('ssh_mobile/macos_direct_socket_events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// Construct a connection fixture for the selected case.
  ConnectionConfig config({
    SshOutboundNetworkMode mode = SshOutboundNetworkMode.followGlobal,
    String? interfaceName,
  }) =>
      ConnectionConfig(
          id: 'srv-1',
          name: 'Lab',
          host: '192.168.1.50',
          username: 'root',
        )
        ..port = 22
        ..outboundNetworkMode = mode
        ..outboundInterfaceName = interfaceName;

  test('cancel interrupts the pending TCP task before the timeout', () async {
    final service = SshOutboundNetworkService();
    addTearDown(service.dispose);
    final started = Completer<void>();
    final waiting = Completer<Socket>();
    final attempt = OperationCancellation();
    final result = await IOOverrides.runZoned(
      () async {
        final open = attempt.run(
          () => service.connectSocket(
            config(),
            timeout: const Duration(seconds: 10),
            globalMode: SshOutboundNetworkMode.system,
          ),
        );
        await started.future;
        attempt.cancel();
        return open;
      },
      socketStartConnect: (host, port, {sourceAddress, sourcePort = 0}) async {
        started.complete();
        return ConnectionTask.fromSocket(waiting.future, () {
          waiting.completeError(const SocketException('cancelled'));
        });
      },
    );
    expect(result, isNull);
    expect(waiting.isCompleted, isTrue);
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  tearDown(() {
    messenger.setMockMethodCallHandler(methodChannel, null);
    messenger.setMockStreamHandler(eventChannel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('resolvePolicy applies global fallback and per-connection override', () {
    final followed = SshOutboundNetworkService.resolvePolicy(
      config: config(mode: SshOutboundNetworkMode.followGlobal),
      globalMode: SshOutboundNetworkMode.directPhysical,
    );
    expect(followed.mode, SshOutboundNetworkMode.directPhysical);
    expect(followed.interfaceName, isNull);

    final overridden = SshOutboundNetworkService.resolvePolicy(
      config: config(
        mode: SshOutboundNetworkMode.specificInterface,
        interfaceName: ' en0 ',
      ),
      globalMode: SshOutboundNetworkMode.system,
    );
    expect(overridden.mode, SshOutboundNetworkMode.specificInterface);
    expect(overridden.interfaceName, 'en0');

    final explicitSystem = SshOutboundNetworkService.resolvePolicy(
      config: config(mode: SshOutboundNetworkMode.system),
      globalMode: SshOutboundNetworkMode.directPhysical,
    );
    expect(explicitSystem.mode, SshOutboundNetworkMode.system);
  });

  test('isVirtualInterfaceName filters TUN/VPN/loopback interfaces', () {
    expect(SshOutboundNetworkService.isVirtualInterfaceName('utun3'), isTrue);
    expect(SshOutboundNetworkService.isVirtualInterfaceName('lo0'), isTrue);
    expect(SshOutboundNetworkService.isVirtualInterfaceName('awdl0'), isTrue);
    expect(SshOutboundNetworkService.isVirtualInterfaceName('en0'), isFalse);
    expect(SshOutboundNetworkService.isVirtualInterfaceName('en5'), isFalse);
  });

  test(
    'macOS connectSocket opens NWConnection channel, sends, receives, and closes',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final calls = <MethodCall>[];
      MockStreamHandlerEventSink? eventSink;

      messenger.setMockStreamHandler(
        eventChannel,
        MockStreamHandler.inline(
          onListen: (_, sink) => eventSink = sink,
          onCancel: (_) => eventSink = null,
        ),
      );
      messenger.setMockMethodCallHandler(methodChannel, (call) async {
        calls.add(call);
        if (call.method == 'open') return 'sock-42';
        return null;
      });

      final service = SshOutboundNetworkService();
      addTearDown(service.dispose);

      final socket = await service.connectSocket(
        config(mode: SshOutboundNetworkMode.directPhysical),
        timeout: const Duration(seconds: 5),
        globalMode: SshOutboundNetworkMode.system,
      );

      final received = <Uint8List>[];
      final sub = socket.stream.listen(received.add);
      addTearDown(sub.cancel);

      socket.sink.add(Uint8List.fromList([1, 2, 3]));
      await Future<void>.delayed(Duration.zero);
      eventSink?.success(<String, Object?>{
        'id': 'sock-42',
        'event': 'data',
        'bytes': Uint8List.fromList([9, 8]),
      });
      await Future<void>.delayed(Duration.zero);
      await socket.close();

      expect(received.single, Uint8List.fromList([9, 8]));
      expect(calls.map((c) => c.method), ['open', 'send', 'close']);
      final openArgs = calls.first.arguments as Map<Object?, Object?>;
      expect(openArgs['mode'], 'direct_physical');
    },
  );

  for (final event in ['closed', 'error', 'dispose']) {
    test('macOS socket settles on $event', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      late MockStreamHandlerEventSink events;
      final calls = <String>[];
      messenger.setMockStreamHandler(
        eventChannel,
        MockStreamHandler.inline(onListen: (_, sink) => events = sink),
      );
      messenger.setMockMethodCallHandler(methodChannel, (call) async {
        calls.add(call.method);
        return call.method == 'open' ? 'socket' : null;
      });
      final service = SshOutboundNetworkService();
      addTearDown(service.dispose);
      final socket = await service.connectSocket(
        config(),
        timeout: const Duration(seconds: 2),
        globalMode: SshOutboundNetworkMode.directPhysical,
      );
      final error = isA<SocketException>();
      final done = expectLater(
        socket.done,
        event == 'error' ? throwsA(error) : completes,
      );
      final incoming = expectLater(
        socket.stream,
        event == 'error'
            ? emitsInOrder([emitsError(error), emitsDone])
            : emitsDone,
      );
      if (event == 'dispose') {
        await service.dispose();
      } else {
        events.success({'id': 'socket', 'event': event});
      }
      await done;
      await incoming;
      await service.dispose();
      expect(calls, event == 'dispose' ? ['open', 'destroy'] : ['open']);
    });
  }

  test(
    'missing interface fails closed without falling back to system routing',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final service = SshOutboundNetworkService();
      addTearDown(service.dispose);
      await expectLater(
        service.connectSocket(
          config(
            mode: SshOutboundNetworkMode.specificInterface,
            interfaceName: 'nonexistent-test-interface',
          ),
          timeout: const Duration(seconds: 1),
          globalMode: SshOutboundNetworkMode.system,
        ),
        throwsA(
          isA<SocketException>().having(
            (e) => e.message,
            'reason',
            contains('unavailable'),
          ),
        ),
      );
    },
  );

  test(
    'desktop direct connection keeps the selected local source and transfers bytes',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final service = SshOutboundNetworkService();
      addTearDown(service.dispose);
      final interfaces = await service.listPhysicalInterfaces();
      expect(
        interfaces.every(
          (i) => !SshOutboundNetworkService.isVirtualInterfaceName(i.name),
        ),
        isTrue,
      );
      if (interfaces.isEmpty) {
        await expectLater(
          service.connectSocket(
            config(),
            timeout: const Duration(seconds: 3),
            globalMode: SshOutboundNetworkMode.directPhysical,
          ),
          throwsA(
            isA<SocketException>().having(
              (e) => e.message,
              'reason',
              contains('No active physical'),
            ),
          ),
        );
        return;
      }
      final iface = interfaces.first;
      final address = iface.addresses.firstWhere(
        (a) => InternetAddress(a).type == InternetAddressType.IPv4,
        orElse: () => iface.addresses.first,
      );
      final loopback = InternetAddress.loopbackIPv4;
      final server = await ServerSocket.bind(loopback, 0);
      addTearDown(server.close);
      final accepted = server.first;
      final client = await Socket.connect(loopback, server.port);
      addTearDown(client.destroy);
      final peer = await accepted;
      addTearDown(peer.destroy);
      // Check the requested source at the socket boundary. Keep all I/O on loopback.
      InternetAddress? selected;
      final socket = await IOOverrides.runZoned(
        () => service.connectSocket(
          ConnectionConfig(
            id: 'local',
            name: 'Local',
            host: loopback.address,
            username: 'test',
          )..port = server.port,
          timeout: const Duration(seconds: 3),
          globalMode: SshOutboundNetworkMode.specificInterface,
          globalInterfaceName: iface.name,
        ),
        socketConnect:
            (host, port, {sourceAddress, sourcePort = 0, timeout}) async {
              expect(host, loopback.address);
              expect(port, server.port);
              selected = sourceAddress as InternetAddress;
              return client;
            },
      );
      expect(selected?.address, address);
      addTearDown(socket.destroy);
      socket.sink.add([1]);
      await socket.flush();
      expect(await peer.first, [1]);
      peer.add([2]);
      await peer.flush();
      expect(await socket.stream.first, [2]);
      await socket.close();
      await socket.done;
    },
  );

  testWidgets('SshOutboundNetworkPage persists global mode and interface', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    messenger.setMockMethodCallHandler(methodChannel, (call) async {
      if (call.method == 'listInterfaces') {
        return <Object?>[
          <String, Object?>{
            'name': 'en0',
            'type': 'wifi',
            'addresses': <String>['192.168.1.20'],
          },
        ];
      }
      return null;
    });

    final settings = AppSettings();
    final service = SshOutboundNetworkService();
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SshOutboundNetworkPage(
          settings: settings,
          strings: const AppStrings(AppLanguage.en),
          service: service,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Force direct'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      settings.sshOutboundNetworkMode,
      SshOutboundNetworkMode.directPhysical,
    );

    await tester.tap(find.text('Interface'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('en0 (Wi-Fi · 192.168.1.20)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      settings.sshOutboundNetworkMode,
      SshOutboundNetworkMode.specificInterface,
    );
    expect(settings.sshOutboundInterfaceName, 'en0');
    debugDefaultTargetPlatformOverride = null;
  });
}
