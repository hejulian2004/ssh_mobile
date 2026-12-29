// Lifecycle, executor, logger, identity, and runtime-adapter tests for Flow Link.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_core/app_core.dart';
import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:drift/native.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:flow_link/app/input_app_control_executor.dart';
import 'package:flow_link/app/input_app_identity.dart';
import 'package:flow_link/app/input_app_lan_ports.dart';
import 'package:flow_link/app/input_app_runtime.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_sdk/network_sdk.dart';
import 'package:network_transport/network_transport.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'flow_link_settings_test.dart';

/// In-memory FlutterSecureStorage double used by [InputAppIdentity] in tests.
final class _MemorySecureStorage implements FlutterSecureStorage {
  final Map<String, String> values = <String, String>{};

  /// Handles unstubbed members on this test double.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    final key = invocation.namedArguments[#key] as String?;
    switch (invocation.memberName) {
      case #read:
        return Future<String?>.value(key == null ? null : values[key]);
      case #write:
        final value = invocation.namedArguments[#value] as String?;
        if (key != null && value != null) values[key] = value;
        return Future<void>.value();
      case #delete:
        if (key != null) values.remove(key);
        return Future<void>.value();
      default:
        throw UnimplementedError('Unexpected call: $invocation');
    }
  }
}

/// Captures forwarded log records to verify secret redaction.
final class _RecordingLogger implements AppLogger {
  final List<LogRecord> records = <LogRecord>[];

  /// Test helper for `log`.
  @override
  void log(LogRecord record) => records.add(record);

  /// Handles unstubbed members on this test double.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Minimal gateway stub returning zero events and accepting commands.
final class _FakeGateway implements NetworkCommandGateway {
  final StreamController<Uint8List> _events =
      StreamController<Uint8List>.broadcast();
  TransportOperationStatus nextStatus = TransportOperationStatus.success;

  /// Test helper for `events`.
  @override
  Stream<Uint8List> get events => _events.stream;

  /// Test helper for `sendCommand`.
  @override
  TransportOperationStatus sendCommand(Uint8List command) => nextStatus;

  /// Test helper for `close`.
  Future<void> close() => _events.close();
}

/// Minimal [NetworkRuntime] double tracking capability and dispose calls.
final class _FakeNetworkRuntime implements NetworkRuntime {
  final _FakeGateway gateway = _FakeGateway();
  int ensureCalls = 0;
  int disposeCalls = 0;
  bool throwOnDispose = false;
  int? boundPort = 61234;

  /// Test helper for `ensureCapability`.
  @override
  Future<void> ensureCapability(NetworkCapability capability) async {
    ensureCalls++;
  }

  /// Test helper for `openCommandGateway`.
  @override
  Future<NetworkCommandGateway> openCommandGateway() async => gateway;

  /// Test helper for `dispose`.
  @override
  Future<void> dispose() async {
    disposeCalls++;
    await gateway.close();
    if (throwOnDispose) throw StateError('runtime close failed');
  }

  /// Test helper for `diagnostics`.
  @override
  NetworkRuntimeDiagnostics get diagnostics => NetworkRuntimeDiagnostics(
    state: NetworkRuntimeState.ready,
    activeConnections: 0,
    nativeHandles: 0,
    boundLocalPort: boundPort,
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

/// Test helper for `_openRuntime`.
Future<InputAppRuntime> _openRuntime({
  required _FakeNetworkRuntime fakeRuntime,
  required _MemorySecureStorage secure,
  required Directory tempDir,
  LanShareModule? module,
  bool configureFacade = false,
}) => InputAppRuntime.open(
  core: InputAppCoreDeps(
    logger: AppLoggerImpl(),
    networkRuntime: fakeRuntime,
    module:
        module ??
        LanShareModule(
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
    executor: _NoopExecutor(),
    configureFacade: configureFacade,
  ),
);

/// Runs the test suite.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'opens isolated Flow Link runtime, borrows facade, and disposes once',
    () async {
      SharedPreferences.setMockInitialValues({'flow_link.has_grant': false});
      final tempDir = await Directory.systemTemp.createTemp('flow-link-test-');
      addTearDown(() => tempDir.delete(recursive: true));
      final fakeRuntime = _FakeNetworkRuntime();
      final secure = _MemorySecureStorage();

      final runtime = await _openRuntime(
        fakeRuntime: fakeRuntime,
        secure: secure,
        tempDir: tempDir,
      );

      expect(
        await runtime.networkAccess.borrowFacade(),
        same(runtime.networkFacade),
      );
      expect(runtime.screenShare.canShareWith('peer'), isFalse);
      expect(runtime.screenShare.canReceiveScreenShareFrom('peer'), isFalse);
      await expectLater(
        runtime.screenShare.startScreenShare('peer'),
        throwsStateError,
      );
      expect(fakeRuntime.ensureCalls, greaterThanOrEqualTo(1));

      final identityMaterial = await runtime.identity.loadOrCreate();
      expect(identityMaterial.publicKey, hasLength(32));
      expect(identityMaterial.x25519PublicKey, hasLength(32));

      // Verify Relay is fail-closed through the registered LanShareNetworkRuntimePort.
      final runtimePort = runtime.module.coordinator.networkRuntime;
      await runtimePort.ensureRuntime();
      expect(runtimePort.boundLocalPort, 61234);
      await expectLater(
        runtimePort.ensureWebSocketRelay(),
        throwsUnsupportedError,
      );

      await runtime.dispose();
      await runtime.dispose();
      expect(runtime.isDisposed, isTrue);
      expect(fakeRuntime.disposeCalls, 1);
    },
  );

  test('dispose rethrows first error after closing remaining owners', () async {
    SharedPreferences.setMockInitialValues({'flow_link.has_grant': false});
    final tempDir = await Directory.systemTemp.createTemp('flow-link-err-');
    addTearDown(() => tempDir.delete(recursive: true));
    final fakeRuntime = _FakeNetworkRuntime()..throwOnDispose = true;
    final secure = _MemorySecureStorage();

    final runtime = await _openRuntime(
      fakeRuntime: fakeRuntime,
      secure: secure,
      tempDir: tempDir,
    );

    await expectLater(runtime.dispose(), throwsStateError);
    expect(fakeRuntime.disposeCalls, 1);
    expect(runtime.logger.isDisposed, isTrue);
  });

  test('open cleans up owners when facade configuration fails', () async {
    SharedPreferences.setMockInitialValues({'flow_link.has_grant': false});
    final tempDir = await Directory.systemTemp.createTemp('flow-link-fail-');
    addTearDown(() => tempDir.delete(recursive: true));
    final fakeRuntime = _FakeNetworkRuntime();
    fakeRuntime.gateway.nextStatus = TransportOperationStatus.failure;

    await expectLater(
      _openRuntime(
        fakeRuntime: fakeRuntime,
        secure: _MemorySecureStorage(),
        tempDir: tempDir,
        configureFacade: true,
      ),
      throwsStateError,
    );
    expect(fakeRuntime.disposeCalls, 1);
  });

  test('open cleans up owners when module initialize throws', () async {
    SharedPreferences.setMockInitialValues({'flow_link.has_grant': false});
    final tempDir = await Directory.systemTemp.createTemp('flow-link-modfail-');
    addTearDown(() => tempDir.delete(recursive: true));
    final fakeRuntime = _FakeNetworkRuntime();
    final failingModule = LanShareModule(
      receiverEnabled: false,
      databaseFactory: () => throw StateError('db open failed'),
    );

    await expectLater(
      _openRuntime(
        fakeRuntime: fakeRuntime,
        secure: _MemorySecureStorage(),
        tempDir: tempDir,
        module: failingModule,
      ),
      throwsStateError,
    );
    expect(fakeRuntime.disposeCalls, 1);
  });

  test('InputLanLogger redacts secrets and preserves safe logs', () {
    final target = _RecordingLogger();
    final logger = InputLanLogger(target);
    logger.info('peer connected', details: 'count=1');
    logger.warning('token = secret-value');
    logger.error('private key leaked', error: StateError('boom'));

    expect(target.records[0].message, 'peer connected');
    expect(target.records[0].details, 'count=1');
    expect(target.records[1].message, 'redacted');
    expect(target.records[1].details, isNull);
    expect(target.records[2].message, 'redacted');
    expect(target.records[2].error, isNull);
  });

  test(
    'InputControlExecutor handles bounded loopback HTTP responses',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        final body = await utf8.decoder.bind(req).join();
        req.response.headers.set('x-echo', 'ok');
        req.response.write('reply:$body');
        await req.response.close();
      });

      const smallExecutor = InputControlExecutor(maxResponseBytes: 4);
      const executor = InputControlExecutor(maxResponseBytes: 1024);
      final uri = Uri.parse('http://127.0.0.1:${server.port}/ping');

      final response = await executor.execute(
        SdkRequest(
          method: 'POST',
          uri: uri,
          headers: const {'content-length': '99', 'content-type': 'text/plain'},
          body: Uint8List.fromList(utf8.encode('hi')),
        ),
      );
      expect(response.statusCode, 200);
      expect(response.headers['x-echo'], 'ok');
      expect(utf8.decode(response.body), 'reply:hi');

      await expectLater(
        smallExecutor.execute(
          SdkRequest(method: 'GET', uri: uri, headers: const {}),
        ),
        throwsFormatException,
      );
    },
  );
}
