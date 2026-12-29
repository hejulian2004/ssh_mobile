// Widget tests for Flow Link's home pairing flow, settings page, and failure
// notice UI without starting live mDNS or UDP discovery.

import 'dart:async';
import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:drift/native.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:flow_link/app/flow_link_sidebar.dart';
import 'package:flow_link/app/flow_link_theme.dart';
import 'package:flow_link/app/input_app_collaboration_adapter.dart';
import 'package:flow_link/app/input_app_home_page.dart';
import 'package:flow_link/app/input_app_identity.dart';
import 'package:flow_link/app/input_app_runtime.dart';
import 'package:flow_link/app/input_app_settings.dart';
import 'package:flow_link/app/input_app_settings_page.dart';
import 'package:flow_link/app/input_app_strings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:network_sdk/network_sdk.dart';
import 'package:network_transport/network_transport.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'flow_link_settings_test.dart';

final class _TestSecureStorage implements FlutterSecureStorage {
  final Map<String, String> values = <String, String>{};

  /// Handles unstubbed members on this test double.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    final key = invocation.namedArguments[#key] as String?;
    return switch (invocation.memberName) {
      #read => Future<String?>.value(key == null ? null : values[key]),
      #write => Future<void>.sync(() {
        final value = invocation.namedArguments[#value] as String?;
        if (key != null && value != null) values[key] = value;
      }),
      #delete => Future<void>.sync(() {
        if (key != null) values.remove(key);
      }),
      _ => throw UnimplementedError('Unexpected call: $invocation'),
    };
  }
}

final class _TestGateway implements NetworkCommandGateway {
  final _events = StreamController<Uint8List>.broadcast();

  /// Test helper for `events`.
  @override
  Stream<Uint8List> get events => _events.stream;

  /// Test helper for `sendCommand`.
  @override
  TransportOperationStatus sendCommand(Uint8List command) =>
      TransportOperationStatus.success;

  /// Test helper for `close`.
  Future<void> close() => _events.close();
}

final class _TestNetworkRuntime implements NetworkRuntime {
  final _gateway = _TestGateway();

  /// Test helper for `ensureCapability`.
  @override
  Future<void> ensureCapability(NetworkCapability capability) async {}

  /// Test helper for `openCommandGateway`.
  @override
  Future<NetworkCommandGateway> openCommandGateway() async => _gateway;

  /// Test helper for `dispose`.
  @override
  Future<void> dispose() => _gateway.close();

  /// Test helper for `diagnostics`.
  @override
  NetworkRuntimeDiagnostics get diagnostics => NetworkRuntimeDiagnostics(
    state: NetworkRuntimeState.ready,
    activeConnections: 0,
    nativeHandles: 0,
    readyCapabilities: const [NetworkCapability.runtime],
  );

  /// Handles unstubbed members on this test double.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _TestExecutor implements SdkRequestExecutor {
  /// Test helper for `execute`.
  @override
  Future<SdkResponse> execute(SdkRequest request) async =>
      SdkResponse(statusCode: 503, headers: const {}, body: Uint8List(0));
}

final class _FakeSecurityService implements LanSecurityService {
  /// Test helper for `getOrGenerate6DigitPin`.
  @override
  String getOrGenerate6DigitPin() => '123456';

  /// Test helper for `pinSecondsRemaining`.
  @override
  int get pinSecondsRemaining => 45;

  /// Handles unstubbed members on this test double.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeTransferService implements LanTransferService {
  final _handshakeSuccess = StreamController<LanDiscoveredPeer>.broadcast();
  final _directions = StreamController<LanPairingDirectionNotice>.broadcast();

  /// Test helper for `pairingDirectionFor`.
  @override
  LanPairingDirectionNotice? pairingDirectionFor(String peerId) => null;

  /// Test helper for `handshakeSuccessPeerStream`.
  @override
  Stream<LanDiscoveredPeer> get handshakeSuccessPeerStream =>
      _handshakeSuccess.stream;

  /// Test helper for `pairingDirectionStream`.
  @override
  Stream<LanPairingDirectionNotice> get pairingDirectionStream =>
      _directions.stream;

  /// Test helper for `closeControllers`.
  Future<void> closeControllers() async {
    await _handshakeSuccess.close();
    await _directions.close();
  }

  /// Handles unstubbed members on this test double.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeLanShareViewModel extends ChangeNotifier
    implements LanShareViewModel {
  _FakeLanShareViewModel(this.peers);

  final List<LanPeerViewState> peers;
  final List<LanDiscoveredPeer> requestedPeers = <LanDiscoveredPeer>[];
  final _requests = StreamController<LanPairingRequest>.broadcast();
  final _latest = <String, LanPairingRequest>{};
  NetworkResult<void> nextResult = const NetworkSuccess<void>(null);
  bool publishOnRequest = true;

  @override
  final LanSecurityService securityService = _FakeSecurityService();

  @override
  final _FakeTransferService transferService = _FakeTransferService();

  /// Test helper for `peerStates`.
  @override
  List<LanPeerViewState> get peerStates => peers;

  /// Test helper for `pairingRequestStream`.
  @override
  Stream<LanPairingRequest> get pairingRequestStream => _requests.stream;

  /// Test helper for `pairingRequestForSession`.
  @override
  LanPairingRequest? pairingRequestForSession(String sessionId) =>
      _latest[sessionId];

  /// Test helper for `requestPairing`.
  @override
  Future<NetworkResult<void>> requestPairing(LanDiscoveredPeer device) async {
    requestedPeers.add(device);
    if (nextResult is NetworkFailure<void> || !publishOnRequest) {
      return nextResult;
    }
    final request = LanPairingRequest(
      peer: LanPeerViewState(discovery: device),
      sessionId: 'session-${device.deviceId}',
      isIncoming: false,
      expiresAt: DateTime.now().add(const Duration(minutes: 1)),
    );
    _latest[request.sessionId] = request;
    _requests.add(request);
    return nextResult;
  }

  /// Test helper for `closeStreams`.
  Future<void> closeStreams() async {
    await _requests.close();
    await transferService.closeControllers();
  }

  /// Handles unstubbed members on this test double.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Runs the test suite.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'nearby tap opens a single pairing route and manual add uses port 53317',
    (tester) async {
      SharedPreferences.setMockInitialValues({'flow_link.has_grant': false});
      final setup = await tester.runAsync(() async {
        final tempDir = await Directory.systemTemp.createTemp(
          'flow-link-home-',
        );
        final secure = _TestSecureStorage();
        final runtime = await InputAppRuntime.open(
          core: InputAppCoreDeps(
            logger: AppLoggerImpl(),
            networkRuntime: _TestNetworkRuntime(),
            module: LanShareModule(
              receiverEnabled: false,
              databaseFactory: () =>
                  LanShareDatabase.forTesting(NativeDatabase.memory()),
            ),
          ),
          storage: InputAppStorageDeps(
            secrets: MemoryInputSecretStore(),
            identity: InputAppIdentity(secureStorage: secure),
            receiveDirectory: tempDir.path,
            grantStore: dis.DesktopInputSharingGrantStore(
              storageKey: 'flow_link_grant_v1',
              presencePrefKey: 'flow_link.has_grant',
              storage: secure,
            ),
          ),
          options: InputAppOpenOptions(
            executor: _TestExecutor(),
            configureFacade: false,
          ),
        );
        await runtime.settings.setLanguage(LanShareLanguage.en);
        return (tempDir: tempDir, runtime: runtime);
      });
      final tempDir = setup!.tempDir;
      final runtime = setup.runtime;

      final nearbyPeer = LanDiscoveredPeer(
        deviceId: 'full-app-peer-1',
        alias: 'Full App Desktop',
        ip: '192.168.1.25',
        controlPort: LanTransferService.defaultHttpPort,
        deviceType: LanDeviceType.desktop,
        os: 'windows',
        lastSeen: DateTime.now(),
      );
      final fakeVm = _FakeLanShareViewModel([
        LanPeerViewState(discovery: nearbyPeer),
      ]);
      try {
        tester.view.physicalSize = const Size(1024, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ListenableProvider<LanShareSettingsPort>.value(
                value: runtime.settings,
              ),
              ChangeNotifierProvider<LanShareViewModel>.value(value: fakeVm),
            ],
            child: MaterialApp(
              navigatorKey: navKey,
              theme: FlowLinkTheme.light(),
              builder: (context, child) => LanPairingNavigationHost(
                navigatorKey: navKey,
                initializeReceiver: false,
                child: child ?? const SizedBox.shrink(),
              ),
              home: InputAppHomePage(
                runtime: runtime,
                viewModel: fakeVm,
                permissionProbe: () async => const FlowLinkPermissionStatus(
                  supported: true,
                  missing: ['listen'],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Permissions needed to share input'), findsOneWidget);
        expect(find.text('Input Monitoring'), findsWidgets);

        await tester.tap(find.text('Pair'));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(fakeVm.requestedPeers, hasLength(1));
        expect(fakeVm.requestedPeers.single.deviceId, 'full-app-peer-1');
        expect(find.byType(LanPairingScreen), findsOneWidget);

        navKey.currentState!.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(LanPairingScreen), findsNothing);

        fakeVm.nextResult = const NetworkFailure<void>(
          NetworkError(
            code: NetworkErrorCode.ioError,
            message: 'Peer refused pairing invite.',
            operation: NetworkOperation.sendPairingInvite,
          ),
        );
        await tester.tap(find.byIcon(Icons.add_link));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        await tester.enterText(find.byType(TextField), '192.168.1.42');
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Pair'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(fakeVm.requestedPeers, hasLength(2));
        final manual = fakeVm.requestedPeers.last;
        expect(manual.deviceId, 'manual_192.168.1.42_53317');
        expect(manual.ip, '192.168.1.42');
        expect(manual.controlPort, LanTransferService.defaultHttpPort);
        expect(find.text('Peer refused pairing invite.'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await fakeVm.closeStreams();
        fakeVm.dispose();
        await tester.runAsync(() async {
          await runtime.dispose();
          await tempDir.delete(recursive: true);
        });
      }
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets(
    'settings page updates alias, auto-connect, route, and rejects invalid CIDR',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = InputAppSettings(secrets: MemoryInputSecretStore());
      await settings.setLanguage(LanShareLanguage.en);
      addTearDown(settings.dispose);
      await settings.ensureLanIdentity();

      await tester.pumpWidget(
        MaterialApp(
          theme: FlowLinkTheme.light(),
          home: InputAppSettingsPage(settings: settings),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Auto-reconnect in background'), findsOneWidget);

      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(settings.autoConnect, isFalse);

      final fields = find.byType(TextField);
      await tester.enterText(fields.last, 'bad-cidr');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Invalid CIDR list.'), findsOneWidget);

      await tester.enterText(fields.last, '192.168.1.0/24');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Invalid CIDR list.'), findsNothing);
      expect(settings.allowedNetworks.map((n) => n.cidr), ['192.168.1.0/24']);
    },
  );

  testWidgets('showFlowLinkFailure displays and dismisses localized notice', (
    tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>();
    const strings = InputAppStrings(LanShareLanguage.en);
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navKey, home: const Scaffold()),
    );

    final shown = showFlowLinkFailure(
      navKey.currentContext!,
      strings,
      dis.InputSharingFailure.connection,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(strings.inputSharingConnectionLost), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await shown;
    expect(find.text(strings.inputSharingConnectionLost), findsNothing);
  });
}
