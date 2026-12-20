import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:connection_core/connection_core.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:feature_ai/feature_ai.dart' as feature_ai;
import 'package:feature_lan_share/feature_lan_share.dart' as feature_lan_share;
import 'package:feature_mcp/feature_mcp.dart' as feature_mcp;
import 'package:feature_playbook/feature_playbook.dart' as feature_playbook;
import 'package:feature_rag/feature_rag.dart' as feature_rag;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:network_transport/network_transport.dart';
import 'package:ssh_mobile/app/app_runtime.dart';
import 'package:ssh_mobile/app/app_runtime_factory.dart';
import 'package:ssh_mobile/services/network/network_protocol_v2_codec.dart';

const _pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

/// 可注入的 NetworkRuntime 替身：记录 dispose 次数，可配置 dispose 抛错，
/// 便于确定性地验证回滚顺序和错误隔离，而不触碰 native handle。
final class FakeNetworkRuntime implements NetworkRuntime {
  FakeNetworkRuntime({this.realtimeGateway});

  NetworkRealtimeGateway? realtimeGateway;
  NetworkCommandGateway? commandOverride;
  Object? disposeError;
  int disposeCalls = 0;
  int ensureCapabilityCalls = 0;
  int openCommandGatewayCalls = 0;
  int openRealtimeGatewayCalls = 0;
  bool disposed = false;
  final FakeCommandGateway gateway = FakeCommandGateway();
  final Set<NetworkCapability> _readyCapabilities = <NetworkCapability>{};

  @override
  NetworkRuntimeState get state =>
      disposed ? NetworkRuntimeState.disposed : NetworkRuntimeState.idle;

  @override
  NetworkRuntimeDiagnostics get diagnostics => NetworkRuntimeDiagnostics(
    state: state,
    activeConnections: 0,
    nativeHandles: 0,
    readyCapabilities: const <NetworkCapability>[],
  );

  @override
  Future<void> ensureCapability(NetworkCapability capability) async {
    if (_readyCapabilities.contains(capability)) return;
    ensureCapabilityCalls++;
    _readyCapabilities.add(capability);
  }

  @override
  Future<NetworkCommandGateway> openCommandGateway() async {
    openCommandGatewayCalls++;
    return commandOverride ?? gateway;
  }

  @override
  Future<NetworkRealtimeGateway> openRealtimeGateway() async {
    openRealtimeGatewayCalls++;
    final gateway = realtimeGateway;
    if (gateway == null) {
      throw UnimplementedError('openRealtimeGateway is not expected in tests');
    }
    return gateway;
  }

  @override
  bool isCapabilityReady(NetworkCapability capability) => false;

  @override
  Future<void> dispose() async {
    disposeCalls++;
    disposed = true;
    await gateway.close();
    final error = disposeError;
    if (error != null) throw error;
  }
}

final class FakeCommandGateway implements NetworkCommandGateway {
  FakeCommandGateway({this.commandCompletion});

  final StreamController<Uint8List> _events =
      StreamController<Uint8List>.broadcast();
  final List<Uint8List> commands = <Uint8List>[];
  TransportOperationStatus sendStatus = TransportOperationStatus.success;
  final NetworkProtocolV2Codec _codec = const NetworkProtocolV2Codec();

  /// Test-only command gate. Returning false keeps the command pending until
  /// the test emits its own result frame.
  FutureOr<bool> Function(String commandId)? commandCompletion;

  @override
  Stream<Uint8List> get events => _events.stream;

  @override
  TransportOperationStatus sendCommand(Uint8List command) {
    commands.add(command);
    if (sendStatus != TransportOperationStatus.success) return sendStatus;
    final commandId = _codec.commandId(command);
    scheduleMicrotask(() async {
      final complete = await commandCompletion?.call(commandId) ?? true;
      if (complete && !_events.isClosed) {
        _events.add(_commandResultFrame(commandId));
      }
    });
    return TransportOperationStatus.success;
  }

  int countCommands(String prefix) => commands
      .map(_codec.commandId)
      .where((commandId) => commandId.startsWith(prefix))
      .length;

  String latestCommandId(String prefix) => commands
      .map(_codec.commandId)
      .lastWhere((commandId) => commandId.startsWith(prefix));

  void emitCommandResult(String commandId, {bool accepted = true}) {
    if (!_events.isClosed) {
      _events.add(_commandResultFrame(commandId, accepted: accepted));
    }
  }

  void emitEvent(Uint8List event) {
    if (!_events.isClosed) _events.add(event);
  }

  Future<void> close() => _events.close();
}

Uint8List _commandResultFrame(String commandId, {bool accepted = true}) =>
    Uint8List.fromList(
      _eventFrame(13, <int>[
        ..._bytesField(1, utf8.encode(commandId)),
        ..._varintField(2, accepted ? 1 : 0),
      ]),
    );

List<int> _eventFrame(int eventField, List<int> payload) => <int>[
  ..._bytesField(1, utf8.encode('event-a')),
  ..._varintField(2, 1),
  ..._varintField(3, 2),
  ..._bytesField(eventField, payload),
];

List<int> _varintField(int fieldNumber, int value) => <int>[
  ..._varint(fieldNumber << 3),
  ..._varint(value),
];

List<int> _bytesField(int fieldNumber, List<int> value) => <int>[
  ..._varint((fieldNumber << 3) | 2),
  ..._varint(value.length),
  ...value,
];

List<int> _varint(int value) {
  final bytes = <int>[];
  var remaining = value;
  do {
    final next = remaining & 0x7f;
    remaining >>= 7;
    bytes.add(remaining == 0 ? next : next | 0x80);
  } while (remaining != 0);
  return bytes;
}

/// ConnectionRepository 替身：initialize 永久挂起，用于证明构造失败回滚
/// 不会被一个永远不完成的启动任务阻塞。
final class HangingConnectionRepository implements ConnectionRepository {
  HangingConnectionRepository({
    this.initializationError,
    this.completeImmediately = false,
  });

  final bool completeImmediately;

  final Object? initializationError;
  int initializeCalls = 0;
  int catalogLoads = 0;

  @override
  List<ConnectionConfig> get connections => const <ConnectionConfig>[];

  @override
  Future<void> initialize() {
    initializeCalls++;
    if (completeImmediately) return Future<void>.value();
    final error = initializationError;
    if (error != null) return Future<void>.error(error);
    return Completer<void>().future;
  }

  @override
  Future<List<ConnectionConfig>> loadConnections() async {
    catalogLoads++;
    return const <ConnectionConfig>[];
  }

  @override
  Future<void> addConnection(ConnectionConfig config) async {}

  @override
  Future<void> updateConnection(ConnectionConfig config) async {}

  @override
  Future<void> deleteConnection(String id) async {}

  @override
  Future<void> deleteConnections(List<String> ids) async {}

  @override
  Future<void> reorderConnections(int oldIndex, int newIndex) async {}

  @override
  ConnectionConfig? getConnection(String id) => null;
}

/// HostKeyRepository 替身；仅用于让 [AppRuntimeFactory] 在注入自定义
/// ConnectionRepository 时通过 Host Key 解析。
final class FakeHostKeyRepository implements HostKeyRepository {
  @override
  Future<void> trustHostKey(
    String connectionId, {
    required String? algorithm,
    required String? fingerprint,
    required DateTime? trustedAt,
  }) async {}
}

/// 一次工厂调用所需的隔离资源：独立内存 Connection 数据库 + 独立 RAG 缓存目录。
final class RuntimeHarness {
  RuntimeHarness._(this.connectionDatabase, this.ragCacheDirectory);

  final ConnectionDatabase connectionDatabase;
  final Directory ragCacheDirectory;
  late final Future<AppRuntime> createFuture;

  /// 数据库是否已交给 [AppRuntime]。交出之后，销毁归 Runtime 的清理链所有，
  /// harness 不再从 `tearDown` 里 await 它——见 [close]。
  bool databaseHandedToRuntime = false;

  Future<void> close() async {
    // 数据库所有权：harness 只在「还没把它交给 AppRuntime」的路径上释放它
    // （工厂回滚/构造前失败）。一旦交给 Runtime，销毁归 Runtime 清理链所有，
    // 借用者不得释放所有者的数据库。
    //
    // 这里绝不能再 await 已交出数据库的 dispose：整壳用例第一次触碰 drift 是在
    // widget 测试的假时钟区内，该调用的回复只会被投递回那个区；用例结束、区停止
    // 驱动后，队列头永久卡住，之后任何 Zone 发起的调用（select 1 也一样）都排在
    // 它后面。本地与 CI 因此表现为 harness.close() 挂满 flutter_test 的 10 分钟
    // 默认超时、job 日志只剩沉默。内存测试库随测试进程回收。
    if (!databaseHandedToRuntime) {
      await connectionDatabase.dispose();
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProviderChannel, null);
    try {
      await ragCacheDirectory.delete(recursive: true);
    } on FileSystemException {
      // 已经由回滚/释放清理。
    }
  }
}

/// 构造一次 Runtime 工厂调用；所有内存数据库按测试隔离创建。
///
/// [disposeLogger] 默认 true，测试可以关闭它避免销毁跨用例共享的
/// `AppLogService` 全局单例。
Future<RuntimeHarness> newRuntimeHarness({
  ConnectionRepository? connectionRepository,
  HostKeyRepository? hostKeyRepository,
  NetworkRuntime? networkRuntime,
  feature_lan_share.LanShareDatabaseFactory? lanShareDatabaseFactory,
  bool lightweightMode = false,
  void Function()? beforeRagOpen,
  String relayEndpoint = '',
  String? relayCredential,
  String relayDeviceId = 'runtime-test-device',
  bool disposeLogger = true,
  bool usePlatformCredentials = false,
  bool startPendingInitialization = true,
  void Function(String event)? lifecycleObserver,
}) async {
  final preferences = <String, Object>{
    'relay_endpoint': relayEndpoint,
    if (lightweightMode) 'lightweight_mode': true,
  };
  final secureStorage = <String, String>{};
  if (relayCredential != null) {
    preferences['lan_device_id'] = relayDeviceId;
    secureStorage['lan_device_id'] = relayDeviceId;
    secureStorage['relay_device_credential_v1'] = jsonEncode({
      'endpoint': relayEndpoint,
      'device_id': relayDeviceId,
      'credential': relayCredential,
      'expires_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
      'protocol_version': 2,
    });
  }
  SharedPreferences.setMockInitialValues(preferences);
  FlutterSecureStorage.setMockInitialValues(secureStorage);
  DatabaseConnection memoryDb() => DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  );
  final connectionDatabase = ConnectionDatabase.forTesting(memoryDb());
  // Pre-open the in-memory Drift database in the root async zone (setUp) so
  // Drift's _openingLock (onCreate / beforeOpen) is released before any
  // testWidgets FakeAsync zone touches it.
  await connectionDatabase.customSelect('SELECT 1').get();
  final ragCacheDirectory = await Directory.systemTemp.createTemp(
    'app-runtime-rag-',
  );
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        _pathProviderChannel,
        (_) async => ragCacheDirectory.path,
      );
  final harness = RuntimeHarness._(connectionDatabase, ragCacheDirectory);
  // 数据库的所有权在这次工厂调用处移交；即便工厂回滚，也由工厂的清理链释放。
  harness.databaseHandedToRuntime = true;
  harness.createFuture = AppRuntimeFactory.create(
    connections: (
      database: connectionDatabase,
      repository: connectionRepository,
      credentials: usePlatformCredentials ? null : SecureCredentialRepository(),
      hostKeys: hostKeyRepository,
    ),
    network: (
      runtime: networkRuntime,
      identity: null,
      lanShareReceiverEnabled: false,
    ),
    storage: (
      lanShareDatabase:
          lanShareDatabaseFactory ??
          () => feature_lan_share.LanShareDatabase.forTesting(memoryDb()),
      aiDatabase: () => feature_ai.AiDatabase.forTesting(memoryDb()),
      playbookDatabase: () =>
          feature_playbook.PlaybookDatabase.forTesting(memoryDb()),
      ragDatabase: () {
        beforeRagOpen?.call();
        return feature_rag.RagDatabase.forTesting(memoryDb());
      },
      ragCacheStore: () => feature_rag.RagCacheStore(
        directoryFactory: () async => ragCacheDirectory,
      ),
      mcpDatabase: () => feature_mcp.McpDatabase.forTesting(memoryDb()),
    ),
    lifecycle: (
      logger: null,
      disposeLogger: disposeLogger,
      startPendingInitialization: startPendingInitialization,
      observer: lifecycleObserver,
    ),
  );
  return harness;
}

/// Handles the platform event stream while startup and shutdown subscribe.
void mockRuntimeConnectivityEvents(WidgetTester tester) {
  const channel = MethodChannel(
    'dev.fluttercommunity.plus/connectivity_status',
  );
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (_) async => null);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

/// 从 lifecycleObserver 事件中解析回滚优先级序列。
List<int> rollbackPriorities(List<String> events) {
  const prefix = 'rollback.priority-';
  return events
      .where((event) => event.startsWith(prefix))
      .map((event) => int.parse(event.substring(prefix.length)))
      .toList();
}
