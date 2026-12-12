import 'package:connection_core/connection_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ssh_mobile/app/ssh_outbound_network.dart';
import 'package:ssh_mobile/app/ssh_outbound_network_page.dart';
import 'package:ssh_mobile/services/app_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const methodChannel = MethodChannel('ssh_mobile/macos_direct_socket');
  const eventChannel = EventChannel('ssh_mobile/macos_direct_socket_events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  ConnectionConfig config({
    SshOutboundNetworkMode mode = SshOutboundNetworkMode.followGlobal,
    String? interfaceName,
  }) => ConnectionConfig(
    id: 'srv-1',
    name: 'Lab',
    host: '192.168.1.50',
    port: 22,
    username: 'root',
    outboundNetworkMode: mode,
    outboundInterfaceName: interfaceName,
  );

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
