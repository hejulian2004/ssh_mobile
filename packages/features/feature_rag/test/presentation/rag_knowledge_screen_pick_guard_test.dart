import 'dart:io';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:feature_rag/feature_rag.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../fakes/rag_test_fakes.dart';

/// 上限与实现同源：视图层的「读前拒绝」用 `RagCachePolicy.defaultMaxSourceBytes`，
/// 测试也从包公开出口取同一个常量，不另造数字。
const int _maxSourceBytes = RagCachePolicy.defaultMaxSourceBytes;
const String _tooLargeEnglish =
    'File is larger than the knowledge base limit (16 MB)';

void main() {
  testWidgets('超过上限的文档在读取任何字节之前就被拒绝', (tester) async {
    final harness = await _pumpRagScreen(tester);
    final picked = _PickedDocument(
      name: 'huge.txt',
      bytes: const <int>[],
      declaredLength: _maxSourceBytes + 1,
    );
    FilePickerPlatform.instance = _StubFilePicker(picked);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text(_tooLargeEnglish), findsOneWidget);
    // 这条优化的全部要点：拒绝发生在读之前，内存峰值不再取决于用户选了多大的文件。
    expect(picked.readCalls, 0);
    expect(harness.repository.savedDocuments, isEmpty);
  });

  testWidgets('正好等于上限的文档不被拒绝，字节照常读取', (tester) async {
    await _pumpRagScreen(tester);
    // 报出的长度取上限本身（严格大于才拒绝）；真实字节保持极小是刻意的——本条只
    // 关心读前闸门有没有放行，不想真的索引 16 MB。
    final picked = _PickedDocument(
      name: 'note.txt',
      bytes: const <int>[104, 105],
      declaredLength: _maxSourceBytes,
    );
    FilePickerPlatform.instance = _StubFilePicker(picked);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text(_tooLargeEnglish), findsNothing);
    // 读前闸门放行的证据：字节确实被读了（后续入库/索引由服务层自己的测试覆盖，
    // 这里不用真实异步 I/O 的完成时机做断言，避免把测试挂在计时上）。
    expect(picked.readCalls, 1);
  });

  testWidgets('选择器报不出大小时不臆测，交给读后校验兜底', (tester) async {
    await _pumpRagScreen(tester);
    final picked = _PickedDocument(
      name: 'unknown.txt',
      bytes: const <int>[104, 105],
      declaredLength: null,
    );
    FilePickerPlatform.instance = _StubFilePicker(picked);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // `lengthSync()` 与 `length()` 都给不出长度时不能凭空拒绝：必须照常读取，
    // 由服务层 `policy.maxSourceBytes` 的读后校验决定结果。
    expect(find.text(_tooLargeEnglish), findsNothing);
    expect(picked.readCalls, 1);
  });
}

class _RagHarness {
  const _RagHarness({required this.repository});

  final _RecordingRagRepository repository;
}

Future<_RagHarness> _pumpRagScreen(WidgetTester tester) async {
  final originalPicker = FilePickerPlatform.instance;
  addTearDown(() => FilePickerPlatform.instance = originalPicker);

  final repository = _RecordingRagRepository();
  final settings = FakeRagSettings()..isEnglish = true;
  final tempDir = Directory.systemTemp.createTempSync('rag-screen-guard-');
  addTearDown(() {
    // 放行的用例会留下尚未结束的缓存写入；Windows 可能短暂占用文件。
    try {
      tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // 交给系统清理临时目录。
    }
  });
  final service = RagService(
    repository: repository,
    settings: settings,
    logger: RecordingRagLogger(),
    cacheStore: RagCacheStore(directoryFactory: () async => tempDir),
  );
  final viewModel = RagKnowledgeViewModel(
    ragService: service,
    settings: settings,
  );

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: viewModel),
        ListenableProvider<RagSettingsPort>.value(value: settings),
      ],
      child: const MaterialApp(home: RagKnowledgeScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return _RagHarness(repository: repository);
}

/// 只覆写页面真正调用的 `pickFile`；基类对未覆写的方法抛 `UnimplementedError`。
final class _StubFilePicker extends FilePickerPlatform {
  _StubFilePicker(this._file);

  final PlatformFile? _file;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => _file;
}

/// 13.x 的 `PlatformFile` 是抽象基类：大小走 `lengthSync`/`length`，`path` 由
/// `uri` 推导。[readCalls] 让测试能直接断言「有没有真的读字节」。
final class _PickedDocument extends PlatformFile {
  _PickedDocument({
    required this.name,
    required List<int> bytes,
    required this.declaredLength,
  }) : _bytes = Uint8List.fromList(bytes),
       uri = Uri.file('/fixture/$name');

  @override
  final String name;
  @override
  final Uri uri;

  /// `null` 表示选择器报不出大小。
  final int? declaredLength;
  final Uint8List _bytes;

  int readCalls = 0;

  @override
  XFile get xFile => XFile(uri.toFilePath(), name: name);

  @override
  int? lengthSync() => declaredLength;

  @override
  Future<int?> length() async => declaredLength;

  @override
  Future<Uint8List> readAsBytes() async {
    readCalls += 1;
    return _bytes;
  }

  @override
  Stream<Uint8List> readAsByteStream() async* {
    readCalls += 1;
    yield _bytes;
  }
}

final class _RecordingRagRepository implements RagRepository {
  final List<RagDocumentMetadata> savedDocuments = <RagDocumentMetadata>[];

  @override
  Future<RagRepositorySnapshot> loadSnapshot() async {
    return const RagRepositorySnapshot(
      documents: [],
      index: null,
      cacheEntries: [],
    );
  }

  @override
  Future<void> saveState({
    required List<RagDocumentMetadata> documents,
    required RagIndexMetadata index,
    required List<RagCacheMetadata> cacheEntries,
  }) async {
    savedDocuments
      ..clear()
      ..addAll(documents);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
