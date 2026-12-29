// Widget and unit tests covering FlowLinkTheme, InputSharingApp shell,
// InputAppHomePage states, InputAppStrings bilingual contract,
// InputAppProtection error edges, and MacosSingleKeychainVaultPlatform edges.

import 'dart:async';
import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:drift/native.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:flow_link/app/flow_link_sidebar.dart';
import 'package:flow_link/app/flow_link_theme.dart';
import 'package:flow_link/app/flow_link_window_chrome.dart';
import 'package:flow_link/app/input_app.dart';
import 'package:flow_link/app/input_app_home_page.dart';
import 'package:flow_link/app/input_app_identity.dart';
import 'package:flow_link/app/input_app_protection.dart';
import 'package:flow_link/app/input_app_runtime.dart';
import 'package:flow_link/app/input_app_strings.dart';
import 'package:flow_link/app/macos_single_keychain_vault.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:network_sdk/network_sdk.dart';
import 'package:network_transport/network_transport.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'flow_link_settings_test.dart';

final class _MemSecure implements FlutterSecureStorage {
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

final class _MemKeychainPlatform extends FlutterSecureStoragePlatform {
  /// Test helper for `containsKey`.
  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => false;

  /// Test helper for `delete`.
  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {}

  /// Test helper for `deleteAll`.
  @override
  Future<void> deleteAll({required Map<String, String> options}) async {}

  /// Test helper for `read`.
  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async => null;

  /// Test helper for `readAll`.
  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async => const {};

  /// Test helper for `write`.
  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {}
}

final class _IdleGateway implements NetworkCommandGateway {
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

final class _IdleRuntime implements NetworkRuntime {
  final _gateway = _IdleGateway();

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

final class _NoopExecutor implements SdkRequestExecutor {
  /// Test helper for `execute`.
  @override
  Future<SdkResponse> execute(SdkRequest request) async =>
      SdkResponse(statusCode: 503, headers: const {}, body: Uint8List(0));
}

final class _TestViewModel extends ChangeNotifier implements LanShareViewModel {
  _TestViewModel(this.peers);

  List<LanPeerViewState> peers;
  int scans = 0;
  final List<String> forgotten = <String>[];
  final _requests = StreamController<LanPairingRequest>.broadcast();

  /// Test helper for `peerStates`.
  @override
  List<LanPeerViewState> get peerStates => peers;

  /// Test helper for `pairingRequestStream`.
  @override
  Stream<LanPairingRequest> get pairingRequestStream => _requests.stream;

  /// Test helper for `startScanning`.
  @override
  Future<NetworkResult<void>> startScanning() async {
    scans++;
    return const NetworkSuccess<void>(null);
  }

  /// Test helper for `forgetDevice`.
  @override
  Future<NetworkResult<void>> forgetDevice(String deviceId) async {
    forgotten.add(deviceId);
    return const NetworkSuccess<void>(null);
  }

  /// Test helper for `close`.
  Future<void> close() => _requests.close();

  /// Handles unstubbed members on this test double.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Test helper for `_createRuntime`.
Future<({Directory dir, InputAppRuntime runtime})> _createRuntime() async {
  SharedPreferences.setMockInitialValues({'flow_link.has_grant': false});
  final dir = await Directory.systemTemp.createTemp('flow-link-ui-');
  final secure = _MemSecure();
  final runtime = await InputAppRuntime.open(
    core: InputAppCoreDeps(
      logger: AppLoggerImpl(),
      networkRuntime: _IdleRuntime(),
      module: LanShareModule(
        receiverEnabled: false,
        databaseFactory: () =>
            LanShareDatabase.forTesting(NativeDatabase.memory()),
      ),
    ),
    storage: InputAppStorageDeps(
      secrets: MemoryInputSecretStore(),
      identity: InputAppIdentity(secureStorage: secure),
      receiveDirectory: dir.path,
      grantStore: dis.DesktopInputSharingGrantStore(
        storageKey: 'flow_link_grant_v1',
        presencePrefKey: 'flow_link.has_grant',
        storage: secure,
      ),
    ),
    options: InputAppOpenOptions(
      executor: _NoopExecutor(),
      configureFacade: false,
    ),
  );
  return (dir: dir, runtime: runtime);
}

/// Runs the test suite.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('FlowLinkTheme palette copyWith, lerp, and dark theme work', () {
    final light = FlowLinkTheme.light();
    final dark = FlowLinkTheme.dark();
    expect(light.brightness, Brightness.light);
    expect(dark.brightness, Brightness.dark);

    final copied = FlowLinkPalette.light.copyWith(
      status: (
        accent: Colors.purple,
        positive: FlowLinkPalette.light.positive,
        warning: FlowLinkPalette.light.warning,
        danger: FlowLinkPalette.light.danger,
      ),
    );
    expect(copied.accent, Colors.purple);
    final lerped = FlowLinkPalette.light.lerp(FlowLinkPalette.dark, 0.5);
    expect(lerped.accent, isNot(FlowLinkPalette.light.accent));
    expect(FlowLinkPalette.light.lerp(null, 0.5), FlowLinkPalette.light);
  });

  test(
    'InputAppProtection handles plaintext passthrough and bad input',
    () async {
      final protection = InputAppProtection(MemoryInputSecretStore());
      expect(
        await protection.encryptString(''),
        '${InputAppProtection.prefix}.',
      );
      expect(
        await protection.decryptString('${InputAppProtection.prefix}.'),
        '',
      );
      expect(await protection.decryptString('plain'), 'plain');
      await expectLater(
        protection.decryptString(
          '${InputAppProtection.prefix}not-valid-base64!!!',
        ),
        throwsA(isA<Object>()),
      );
    },
  );

  test('InputAppStrings exposes localized copy for zh and en', () {
    const zh = InputAppStrings(LanShareLanguage.zh);
    const en = InputAppStrings(LanShareLanguage.en);
    expect(zh.isEnglish, isFalse);
    expect(en.isEnglish, isTrue);
    expect(zh.languageNameZh, '简体中文');
    expect(en.languageNameEn, 'English');
    expect(zh.appSubtitle, isNot(en.appSubtitle));
    expect(zh.thisMacSection, isNotEmpty);
    expect(en.thisMacSection, isNotEmpty);
    expect(en.networkIncomingTransferDescription('a', 'b', '1B'), 'a: b (1B)');
    expect(en.filePreviewTooLargeHint(10), contains('10'));
    expect(zh.lanShareWebShare, isEmpty);
    expect(en.lanShareWebShare, isEmpty);
    // Exercise both bundles' public labels so translations stay consistent.
    for (final s in [zh, en]) {
      expect(s.accept, isNotEmpty);
      expect(s.cancel, isNotEmpty);
      expect(s.close, isNotEmpty);
      expect(s.connected, isNotEmpty);
      expect(s.copy, isNotEmpty);
      expect(s.disconnected, isNotEmpty);
      expect(s.delete, isNotEmpty);
      expect(s.deleteConnectionConfirm, isNotEmpty);
      expect(s.externalPreviewContentBlocked, isNotEmpty);
      expect(s.filePreviewRenderFailed, isNotEmpty);
      expect(s.filePreviewRenderFailedHint, isNotEmpty);
      expect(s.filePreviewResourceLimit, isNotEmpty);
      expect(s.filePreviewResourceLimitHint, isNotEmpty);
      expect(s.filePreviewTooLarge, isNotEmpty);
      expect(s.hostAddress, isNotEmpty);
      expect(s.htmlPreviewUnavailable, isNotEmpty);
      expect(s.htmlPreviewUnavailableHint, isNotEmpty);
      expect(s.imagePreviewLabel, isNotEmpty);
      expect(s.invalidPort, isNotEmpty);
      expect(s.loadingFilePreview, isNotEmpty);
      expect(s.moreActions, isNotEmpty);
      expect(s.networkIncomingTransferTitle, isNotEmpty);
      expect(s.port, isNotEmpty);
      expect(s.reject, isNotEmpty);
      expect(s.retry, isNotEmpty);
      expect(s.save, isNotEmpty);
      expect(s.unknown, isNotEmpty);
      expect(s.unsupportedPreview, isNotEmpty);
      expect(s.unsupportedPreviewTitle, isNotEmpty);
      expect(s.lanCameraPermission, isNotEmpty);
      expect(s.lanDeviceId, isNotEmpty);
      expect(s.lanNotificationPermission, isNotEmpty);
      expect(s.lanPermissions, isNotEmpty);
      expect(s.lanRelayClear, isNotEmpty);
      expect(s.lanRelayConnect, isNotEmpty);
      expect(s.lanRelayConnecting, isNotEmpty);
      expect(s.lanRelayDisconnect, isNotEmpty);
      expect(s.lanRelayEnrollmentRequired, isNotEmpty);
      expect(s.lanRelayEnrollmentToken, isNotEmpty);
      expect(s.lanRelayEnrollmentTokenHint, isNotEmpty);
      expect(s.lanRelayFailed, isNotEmpty);
      expect(s.lanRelayServer, isNotEmpty);
      expect(s.lanRouteDirect, isNotEmpty);
      expect(s.lanRouteRelay, isNotEmpty);
      expect(s.lanRouteUnknown, isNotEmpty);
      expect(s.lanShare, isNotEmpty);
      expect(s.lanShareClipboard, isNotEmpty);
      expect(s.lanShareCopyAll, isNotEmpty);
      expect(s.lanShareDeleteMessage, isNotEmpty);
      expect(s.lanShareDeviceList, isNotEmpty);
      expect(s.lanShareDeviceOfflineHint, isNotEmpty);
      expect(s.lanShareExport, isNotEmpty);
      expect(s.lanShareFileExpired, isNotEmpty);
      expect(s.lanShareDeviceAliasOrTitle, isNotEmpty);
    }
  });

  test(
    'MacosSingleKeychainVaultPlatform handles edge master-key paths',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'flow-link-vault-edge-',
      );
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/secure_vault.enc').writeAsBytes(const []);

      final emptyVault = MacosSingleKeychainVaultPlatform(
        delegate: _MemKeychainPlatform(),
        supportDirectoryProvider: () async => dir,
        readMasterKey: () async => null,
      );
      expect(await emptyVault.read(key: 'missing', options: const {}), isNull);

      await File('${dir.path}/secure_vault.enc').writeAsBytes([1, 2, 3]);
      final missingKeyVault = MacosSingleKeychainVaultPlatform(
        delegate: _MemKeychainPlatform(),
        supportDirectoryProvider: () async => dir,
        readMasterKey: () async => null,
      );
      await expectLater(
        missingKeyVault.read(key: 'k', options: const {}),
        throwsStateError,
      );

      final badKeyVault = MacosSingleKeychainVaultPlatform(
        delegate: _MemKeychainPlatform(),
        supportDirectoryProvider: () async => dir,
        readMasterKey: () async => 'AA',
      );
      await expectLater(
        badKeyVault.read(key: 'k', options: const {}),
        throwsStateError,
      );
    },
  );

  testWidgets(
    'InputAppHomePage renders empty state, paired row, unpair dialog, and compact switcher',
    (tester) async {
      final setup = await tester.runAsync(_createRuntime);
      final runtime = setup!.runtime;
      final dir = setup.dir;
      final vm = _TestViewModel(const []);
      try {
        await tester.runAsync(
          () => runtime.settings.setLanguage(LanShareLanguage.en),
        );
        tester.view.physicalSize = const Size(1024, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ListenableProvider<LanShareSettingsPort>.value(
                value: runtime.settings,
              ),
              ChangeNotifierProvider<LanShareViewModel>.value(value: vm),
            ],
            child: MaterialApp(
              theme: FlowLinkTheme.light(),
              home: InputAppHomePage(
                runtime: runtime,
                viewModel: vm,
                permissionProbe: () async => const FlowLinkPermissionStatus(
                  supported: true,
                  missing: ['listen', 'post'],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(MacDisplayLinkGlyph), findsOneWidget);
        expect(find.text('No computers found'), findsOneWidget);

        await tester.tap(find.text('Scan LAN'));
        await tester.pump();
        expect(vm.scans, 1);

        // Populate a paired peer and verify unpair confirmation cancels/confirms.
        vm.peers = [
          LanPeerViewState(
            trust: LanPeerTrustRecord(
              deviceId: 'paired-1',
              certificateFingerprint: 'a' * 64,
              inboundAccessToken: 'in',
              outboundAccessToken: 'out',
              x25519PublicKey: Uint8List(32),
              networkIdentityPublicKey: Uint8List(32),
              createdAt: DateTime.now(),
              origin: PeerTrustOrigin.localPin,
              authorization: const PeerRouteAuthorization(
                localDirect: true,
                relay: false,
              ),
            ),
            discovery: LanDiscoveredPeer(
              deviceId: 'paired-1',
              alias: 'Studio Mac',
              ip: '192.168.1.9',
              controlPort: 53317,
              deviceType: LanDeviceType.desktop,
              os: 'macos',
              lastSeen: DateTime.now(),
            ),
          ),
        ];
        vm.notifyListeners();
        await tester.pump();
        expect(find.text('Studio Mac'), findsOneWidget);
        expect(find.byType(MacStatusPill), findsOneWidget);

        // Open overflow menu and confirm unpair.
        await tester.tap(find.byIcon(Icons.more_horiz_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.text('Unpair device'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.widgetWithText(FilledButton, 'Unpair'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(vm.forgotten, ['paired-1']);

        // Collapse below 680px and toggle into embedded Settings view.
        tester.view.physicalSize = const Size(520, 640);
        await tester.pump();
        await tester.tap(find.byIcon(Icons.tune_rounded));
        await tester.pump();
        expect(find.text('Identity'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await vm.close();
        vm.dispose();
        await tester.runAsync(() async {
          await runtime.dispose();
          await dir.delete(recursive: true);
        });
      }
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets(
    'InputSharingApp updates locale, handles failure notices, and shuts down',
    (tester) async {
      final setup = await tester.runAsync(_createRuntime);
      final runtime = setup!.runtime;
      final dir = setup.dir;
      final appKey = GlobalKey<InputSharingAppState>();
      try {
        await tester.pumpWidget(InputSharingApp(key: appKey, runtime: runtime));
        await tester.pump();

        await tester.runAsync(
          () => runtime.settings.setLanguage(LanShareLanguage.en),
        );
        await tester.pump();
        expect(find.text('Devices'), findsWidgets);

        runtime.onFailure?.call(dis.InputSharingFailure.connection);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byIcon(Icons.close));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));

        await tester.runAsync(() => appKey.currentState!.shutdown());
        await tester.pump();
        expect(runtime.isDisposed, isTrue);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() => dir.delete(recursive: true));
      }
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );
}

extension on InputAppStrings {
  /// Test helper for `lanShareDeviceAliasOrTitle`.
  String get lanShareDeviceAliasOrTitle => lanDeviceAlias;
}
