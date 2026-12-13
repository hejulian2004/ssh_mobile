import 'dart:io';

import 'package:connection_core/connection_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/app/sftp_backend_adapters.dart' hide SftpService;
import 'package:ssh_mobile/app/sftp_io_backend_adapters.dart';

import 'sftp_transfer_test_support.dart';

/// 分块大小与实现里的 `chunkSize`（`sftp_transfer_downloads.dart`）同源：256 KB。
/// 200 块 = 50 MiB，足够让「每块请求一次通知」与「按时间合并」在数量上无法混淆。
const int _chunkBytes = 256 * 1024;
const int _chunkCount = 200;
const int _progressNotifyIntervalMs = 100;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp(
      'ssh_mobile_sftp_progress_',
    );
    FlutterSecureStorage.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          pathProviderChannel,
          (_) async => tempDir.path,
        );
    await SftpFileCache.clearAll();
  });

  tearDown(() async {
    await SftpFileCache.clearAll();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } on FileSystemException {
        // Windows 在异步日志写入后可能短暂占用 app.log。
      }
    }
  });

  test('下载按时间合并进度通知，不再每块请求一次广播', () async {
    final fixture = _makeCountingFixture();
    addTearDown(fixture.dispose);

    final stopwatch = Stopwatch()..start();
    await fixture.service.downloadFile(
      fixture.entry,
      localPath: '${tempDir.path}/big.bin',
    );
    stopwatch.stop();

    // 没有节流时是 _chunkCount + 2 次请求（每块一次 + 起止各一次）。节流后的上限
    // 是固定请求（开始/最后一块/终态/清理）+ 实测经过的 100ms 窗口数：慢机器不会
    // 因此假失败，快机器上 202 次会明确顶破上限。
    final allowed = _elapsedWindows(stopwatch.elapsedMilliseconds) + 4;
    expect(
      fixture.service.notifyRequests,
      lessThanOrEqualTo(allowed),
      reason:
          '$_chunkCount 个分块只请求了 ${fixture.service.notifyRequests} 次通知；'
          '逐块请求应为 ${_chunkCount + 2} 次（耗时 '
          '${stopwatch.elapsedMilliseconds}ms，上限 $allowed）',
    );
    // 合并只影响通知次数：字节仍按块累加并完整落盘。
    expect(
      await File('${tempDir.path}/big.bin').readAsBytes(),
      fixture.remote.fileBytes('/srv/big.bin'),
    );
  });

  test('最后一块与终态都立刻请求通知，进度不会停在最后一个节流点', () async {
    final fixture = _makeCountingFixture();
    addTearDown(fixture.dispose);

    await fixture.service.downloadFile(
      fixture.entry,
      localPath: '${tempDir.path}/big-last-chunk.bin',
    );

    final total = _chunkBytes * _chunkCount;
    // 开始传输的那一次请求进度为 0（不受节流影响）。
    expect(fixture.service.requestedBytes.first, 0);
    // 报满进度的请求至少两次：一次来自最后一块（`isLastChunk` 走立即请求分支），
    // 一次来自循环外的终态通知。去掉 `isLastChunk` 分支后只剩终态那一次，进度会
    // 停在最后一个节流窗口内，这条断言就会失败。
    expect(
      fixture.service.requestedBytes.where((value) => value == total).length,
      greaterThanOrEqualTo(2),
      reason:
          '最后一次节流窗口内的进度必须由最后一块补发：'
          '${fixture.service.requestedBytes}',
    );
    expect(fixture.service.hasActiveTransfer, isFalse);
    expect(fixture.service.state, SftpConnectionState.connected);
  });

  test('下载超出上限失败时立刻请求通知失败处的进度', () async {
    // 让条目不带已知大小（`size == null`），实现跳过前置的大小预检，在流式读取
    // 途中撞上 `maxBytes` 才抛出——这样「中途失败」由字节数决定，不依赖计时。
    final connection = makeConnection('server-1');
    final storage = NoopStorageService();
    final remote = MemorySftpClient()
      ..setFile('/srv/big.bin', Uint8List(_chunkBytes * _chunkCount));
    final service = _CountingSftpService(storage, remote, connection);
    addTearDown(() {
      service.dispose();
      storage.dispose();
    });

    const maxBytes = _chunkBytes * 5;
    await expectLater(
      service.downloadFile(
        makeFileEntry(connection, 'big.bin'),
        localPath: '${tempDir.path}/big-fail.bin',
        maxBytes: maxBytes,
      ),
      throwsA(isA<StateError>()),
    );

    // `catch` 分支先带着部分进度立刻请求通知（此刻 `_activeTransfer` 还没被清空），
    // 之后才在 finally 里清传输态并再请求一次；用户看到的进度不会少于实际读到的字节。
    expect(service.requestedBytes.last, -1, reason: '最后一次请求来自传输态清理');
    expect(
      service.requestedBytes[service.requestedBytes.length - 2],
      maxBytes,
      reason: '失败处的部分进度必须由 catch 分支立刻广播：${service.requestedBytes}',
    );
    expect(service.hasActiveTransfer, isFalse);
    // 非取消的失败按既有语义把会话标为 error，并伴随一次立即通知。
    expect(service.state, SftpConnectionState.error);
  });
}

/// 实测耗时里包含多少个 100 ms 节流窗口。
int _elapsedWindows(int elapsedMs) =>
    (elapsedMs / _progressNotifyIntervalMs).ceil();

/// 在「请求」入口计数，而不是在 UI 监听器里数回调：`SftpService.notifyListeners`
/// 自身还有一个 `_notifyCoalesceDelay` 合并窗口，会吞掉同一窗口内的后续请求，
/// 监听器看到的字节数只是定时器真正触发那一刻的值，量不到下载循环自己的 100 ms
/// 节流。计数放在测试侧子类里，不给生产类加计数器或回调缝隙（AGENTS：测试插桩
/// 留在 `test/`）。
final class _CountingSftpService extends SftpService {
  _CountingSftpService(
    NoopStorageService storage,
    MemorySftpClient remote,
    ConnectionConfig connection,
  ) : super.forTesting(
        repositories: (
          connectionRepository: storage.connectionRepository,
          credentialRepository: storage.credentialRepository,
          hostKeyRepository: storage.hostKeyRepository,
        ),
        sessionData: (
          connection: connection,
          sftpClient: remote,
          currentPath: '/srv',
        ),
      );

  /// 每次请求通知时的 `activeTransfer.bytesTransferred`；已清空时记 -1。
  final List<int> requestedBytes = <int>[];

  int get notifyRequests => requestedBytes.length;

  @override
  void notifyListeners() {
    requestedBytes.add(activeTransfer?.bytesTransferred ?? -1);
    super.notifyListeners();
  }
}

class _CountingFixture {
  const _CountingFixture({
    required this.service,
    required this.remote,
    required this.entry,
    required this.storage,
  });

  final _CountingSftpService service;
  final MemorySftpClient remote;
  final SftpEntry entry;
  final NoopStorageService storage;

  void dispose() {
    service.dispose();
    storage.dispose();
  }
}

_CountingFixture _makeCountingFixture() {
  final connection = makeConnection('server-1');
  final storage = NoopStorageService();
  final remote = MemorySftpClient()
    ..setFile('/srv/big.bin', Uint8List(_chunkBytes * _chunkCount));
  return _CountingFixture(
    service: _CountingSftpService(storage, remote, connection),
    remote: remote,
    entry: makeFileEntry(
      connection,
      'big.bin',
      size: _chunkBytes * _chunkCount,
    ),
    storage: storage,
  );
}
