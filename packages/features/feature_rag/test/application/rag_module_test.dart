// RAG Module 和 Service 生命周期测试。
//
// 使用内存 Drift 和临时目录验证数据库/缓存 Owner、BM25 检索和幂等释放。

import 'dart:async';
import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:feature_rag/feature_rag.dart';

import '../fakes/rag_test_fakes.dart';

void main() {
  test('a failed import does not expose uncommitted documents', () async {
    final directory = await Directory.systemTemp.createTemp('rag-commit-test-');
    addTearDown(() => directory.delete(recursive: true));
    final repository = _FailingImportRepository();
    final service = RagService(
      repository: repository,
      settings: FakeRagSettings(),
      logger: RecordingRagLogger(),
      cacheStore: RagCacheStore(directoryFactory: () async => directory),
    );
    addTearDown(service.close);
    await service.init();

    final operation = service.addDocument(
      name: 'notes.txt',
      bytes: 'One synthetic note'.codeUnits,
      mimeType: 'text/plain',
    );
    final failure = expectLater(operation, throwsStateError);
    await repository.saving.future;
    final published = service.documents;
    repository.fail.complete();
    await failure;

    expect(published, isEmpty);
    expect(service.documents, isEmpty);
    expect(await service.retrieve(RagRetrievalRequest('synthetic')), isEmpty);
  });
  test('module owns rag database and service lifecycle', () async {
    final cacheDirectory = await Directory.systemTemp.createTemp(
      'rag-module-test-',
    );
    final settings = FakeRagSettings();
    final logger = RecordingRagLogger();
    final module = RagModule(
      databaseFactory: () => RagDatabase.forTesting(NativeDatabase.memory()),
      cacheStoreFactory: () =>
          RagCacheStore(directoryFactory: () async => cacheDirectory),
    );

    await module.register(
      ModuleContext.fromMap({RagSettingsPort: settings, RagLoggerPort: logger}),
    );
    await module.initialize();
    await module.activate();
    await module.service.init();

    final document = await module.service.addDocument(
      name: 'ops.txt',
      bytes: 'Use kubectl get pods to inspect the cluster.'.codeUnits,
      mimeType: 'text/plain',
    );
    expect(module.state, ModuleState.active);
    expect(module.service.documents.single.id, document.id);

    final results = await module.service.retrieve(
      RagRetrievalRequest('kubectl get pods'),
    );
    expect(results, isNotEmpty);
    expect(results.first.documentName, 'ops.txt');

    await module.service.init(force: true);
    expect(
      (await module.service.retrieve(
        RagRetrievalRequest('kubectl'),
      )).single.documentId,
      document.id,
    );

    await expectLater(
      module.service.addDocument(
        name: 'empty.pdf',
        bytes: '%PDF-1.5\n%%EOF'.codeUnits,
        mimeType: 'application/pdf',
      ),
      throwsArgumentError,
    );
    expect(
      (await module.service.retrieve(
        RagRetrievalRequest('kubectl'),
      )).single.documentId,
      document.id,
    );

    final other = await module.service.addDocument(
      name: 'other.txt',
      bytes: 'Synthetic backup documentation.'.codeUnits,
      mimeType: 'text/plain',
    );
    await module.service.deleteDocument(document.id);
    expect(module.service.documents.single.id, other.id);
    expect(
      await module.service.retrieve(RagRetrievalRequest('kubectl')),
      isEmpty,
    );
    expect(
      (await module.service.retrieve(
        RagRetrievalRequest('backup'),
      )).single.documentId,
      other.id,
    );

    await module.dispose();
    await module.dispose();
    expect(module.state, ModuleState.disposed);
    settings.dispose();
    await cacheDirectory.delete(recursive: true);
  });

  test('cache store rejects an oversized serialized document cache', () async {
    final cacheDirectory = await Directory.systemTemp.createTemp(
      'rag-cache-test-',
    );
    final store = RagCacheStore(
      directoryFactory: () async => cacheDirectory,
      policy: const RagCachePolicy(maxEntryBytes: 32),
    );

    expect(
      () => store.write(
        documentId: 'doc-oversized',
        chunks: [
          const RagChunk(
            id: 'doc-oversized_c0',
            documentId: 'doc-oversized',
            documentName: 'large.txt',
            text: 'This cache must be rejected.',
            charStartIndex: 0,
            charEndIndex: 28,
          ),
        ],
      ),
      throwsA(isA<RagCacheLimitExceededException>()),
    );

    await cacheDirectory.delete(recursive: true);
  });

  test('service supports injected vector and hybrid retrieval', () async {
    final cacheDirectory = await Directory.systemTemp.createTemp(
      'rag-search-test-',
    );
    final settings = FakeRagSettings(
      apiKey: 'test-key',
      mode: RagSearchMode.vector,
    );
    final logger = RecordingRagLogger();
    final module = RagModule(
      databaseFactory: () => RagDatabase.forTesting(NativeDatabase.memory()),
      cacheStoreFactory: () =>
          RagCacheStore(directoryFactory: () async => cacheDirectory),
      embeddingClientFactory: ({required apiKey, logger}) {
        if (apiKey == 'fixture-embedding-error') {
          throw StateError('fixture embedding unavailable');
        }
        return FakeRagEmbedding();
      },
    );

    await module.register(
      ModuleContext.fromMap({RagSettingsPort: settings, RagLoggerPort: logger}),
    );
    await module.initialize();
    await module.activate();
    final nginx = await module.service.addDocument(
      name: 'nginx.txt',
      bytes: 'systemctl restart nginx'.codeUnits,
      mimeType: 'text/plain',
    );
    await module.service.addDocument(
      name: 'pods.txt',
      bytes: 'kubectl get pods'.codeUnits,
      mimeType: 'text/plain',
    );

    final vectorResults = await module.service.retrieve(
      RagRetrievalRequest(
        'nginx',
        options: RagRetrievalOptions(searchMode: 'vector'),
      ),
    );
    expect(vectorResults.first.documentId, nginx.id);

    final hybridResults = await module.service.retrieve(
      RagRetrievalRequest(
        'pods',
        options: RagRetrievalOptions(searchMode: 'hybrid'),
      ),
    );
    expect(hybridResults.first.documentName, 'pods.txt');

    final scoped = await module.service.retrieve(
      RagRetrievalRequest(
        'pods',
        limit: 1,
        documentIds: {nginx.id},
        options: RagRetrievalOptions(searchMode: 'hybrid'),
      ),
    );
    expect(scoped.single.documentId, nginx.id);
    expect(
      await module.service.retrieve(
        RagRetrievalRequest('pods', documentIds: {'missing-document'}),
      ),
      isEmpty,
    );
    final fallback = await module.service.retrieve(
      RagRetrievalRequest(
        'pods',
        options: RagRetrievalOptions(searchMode: 'vector', aliyunApiKey: ''),
      ),
    );
    expect(fallback.first.documentName, 'pods.txt');

    final afterError = await module.service.retrieve(
      const RagRetrievalRequest(
        'pods',
        options: RagRetrievalOptions(
          searchMode: 'vector',
          aliyunApiKey: 'fixture-embedding-error',
        ),
      ),
    );
    expect(afterError.first.documentName, 'pods.txt');
    expect(logger.messages, contains('error:RAG retrieval failed'));

    await module.dispose();
    settings.dispose();
    await cacheDirectory.delete(recursive: true);
  });

  test('module disposal joins an in-flight embedding operation', () async {
    final cacheDirectory = await Directory.systemTemp.createTemp(
      'rag-close-test-',
    );
    final settings = FakeRagSettings(apiKey: 'test-key');
    final embedding = _GatedRagEmbedding();
    final module = RagModule(
      databaseFactory: () => RagDatabase.forTesting(NativeDatabase.memory()),
      cacheStoreFactory: () =>
          RagCacheStore(directoryFactory: () async => cacheDirectory),
      embeddingClientFactory: ({required apiKey, logger}) => embedding,
    );
    await module.register(
      ModuleContext.fromMap({
        RagSettingsPort: settings,
        RagLoggerPort: RecordingRagLogger(),
      }),
    );
    await module.initialize();

    final add = module.service.addDocument(
      name: 'pending.txt',
      bytes: 'bounded pending document'.codeUnits,
      mimeType: 'text/plain',
    );
    await embedding.started.future;
    var disposed = false;
    final closing = module.dispose().whenComplete(() => disposed = true);
    await Future<void>.delayed(Duration.zero);
    expect(disposed, isFalse);

    embedding.release.complete();
    await add;
    await closing;

    expect(module.state, ModuleState.disposed);
    settings.dispose();
    await cacheDirectory.delete(recursive: true);
  });
}

final class _FailingImportRepository implements RagRepository {
  final saving = Completer<void>();
  final fail = Completer<void>();

  @override
  Future<RagRepositorySnapshot> loadSnapshot() async =>
      const RagRepositorySnapshot(documents: [], index: null, cacheEntries: []);

  @override
  Future<void> saveState({
    required List<RagDocumentMetadata> documents,
    required RagIndexMetadata index,
    required List<RagCacheMetadata> cacheEntries,
  }) async {
    if (documents.isEmpty) return;
    saving.complete();
    await fail.future;
    throw StateError('synthetic persistence failure');
  }

  @override
  Future<void> updateCacheEntry(RagCacheMetadata entry) async {}

  @override
  Future<void> deleteCacheEntry(String documentId) async {}
}

final class _GatedRagEmbedding implements RagEmbeddingPort {
  final Completer<void> started = Completer<void>();
  final Completer<void> release = Completer<void>();

  @override
  Future<List<List<double>>> getEmbeddings(
    List<String> texts, {
    String textType = 'document',
  }) async {
    if (!started.isCompleted) started.complete();
    await release.future;
    return [
      for (final _ in texts) const [1, 0],
    ];
  }
}
