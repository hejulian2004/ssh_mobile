// RAG 应用服务。
//
// Service 负责文档解析、分块、Embedding、索引和检索编排；元数据写入
// RagRepository，正文/向量写入 RagCacheStore。这样数据库、缓存和 AI 能力
// 的生命周期都能由 RagModule 明确管理。

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/cache/rag_cache_codec.dart';
import '../data/cache/rag_cache_store.dart';
import '../data/repositories/rag_repository.dart';
import '../domain/rag_models.dart';
import '../domain/rag_ports.dart';
import '../processing/bm25_search.dart';
import '../processing/pdf_text_extractor.dart';
import '../processing/text_chunker.dart';
import '../processing/vector_search_utils.dart';

part 'rag_retrieval.dart';
part 'rag_worker.dart';

/// RAG Service 的业务边界和并发安全实现。
final class RagService extends ChangeNotifier
    with RagRetrievalMixin
    implements RagCapability {
  static const int embeddingBatchSize = 20;
  static const int maxExtractedTextChars = 2 * 1024 * 1024;
  static const int maxChunksPerDocument = 4096;
  static const int maxEmbeddingInputChars = 2 * 1024 * 1024;

  RagService({
    required this._repository,
    required this._settings,
    required this._logger,
    RagCacheStore? cacheStore,
    RagEmbeddingFactory? embeddingClientFactory,
  }) : _cacheStore = cacheStore ?? RagCacheStore(),
       _embeddingClientFactory =
           embeddingClientFactory ??
           (({required String apiKey, RagLoggerPort? logger}) =>
               AliyunEmbeddingClient(apiKey: apiKey, logger: logger));

  @override
  final RagRepository _repository;
  @override
  final RagSettingsPort _settings;
  @override
  final RagLoggerPort _logger;
  @override
  final RagCacheStore _cacheStore;
  @override
  final RagEmbeddingFactory _embeddingClientFactory;
  @override
  final _RagWorker _worker = _RagWorker();
  @override
  final List<RagDocumentMetadata> _documents = [];
  @override
  final Map<String, RagCacheMetadata> _cacheEntries = {};

  Future<void>? _initFuture;
  bool _isLoading = false;
  bool _isInitialized = false;
  bool _disposed = false;
  bool _notifierDisposed = false;
  Future<void> _operationTail = Future<void>.value();
  Future<void>? _closeFuture;

  /// 当前已保存的文档元数据；列表副本防止 UI 绕过 Service 修改状态。
  List<RagDocumentMetadata> get documents => List.unmodifiable(_documents);

  bool get isLoading => _isLoading;

  bool get isInitialized => _isInitialized;

  /// 幂等初始化数据库快照；force 只重新加载当前 rag.db，不读取旧文件。
  Future<void> init({bool force = false}) {
    _ensureNotDisposed();
    if (!force && _isInitialized && !_worker.failed) {
      return Future<void>.value();
    }
    return _initFuture ??= _trackOperation(() async {
      try {
        await (force ? _initialize() : _initializeIfNeeded());
      } finally {
        _initFuture = null;
      }
    });
  }

  @override
  Future<void> _initializeIfNeeded() =>
      _isInitialized && !_worker.failed ? Future<void>.value() : _initialize();

  Future<void> _initialize() async {
    _setLoading(true);
    try {
      final snapshot = await _repository.loadSnapshot();
      final entries = {
        for (final entry in snapshot.cacheEntries) entry.documentId: entry,
      };
      final evicted = await _evictableEntries(entries);
      final index = snapshot.index;
      if (evicted.isNotEmpty || index == null) {
        final rebuilt = await _rebuildIndex(entries.values);
        await _saveState(snapshot.documents, rebuilt, entries);
        await _deleteCacheEntries(evicted);
      } else if (index.totalDocs > 0 || _worker.started) {
        await _worker.run<void>(_RagTask.restore, index);
      }
      _documents
        ..clear()
        ..addAll(snapshot.documents);
      _cacheEntries
        ..clear()
        ..addAll(entries);
      _worker.failed = false;
      _isInitialized = true;
      _logger.info(
        'RAG service initialized',
        details: 'loadedDocs=${_documents.length}',
      );
    } catch (error, stackTrace) {
      _logger.error(
        'RAG service initialization failed',
        error: error,
        stackTrace: stackTrace,
      );
      _isInitialized = false;
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  /// 解析并索引文档；大文件和过大的序列化缓存会在边界处拒绝。
  Future<RagDocumentMetadata> addDocument({
    required String name,
    required List<int> bytes,
    required String mimeType,
  }) => _trackOperation(
    () => _addDocument(name: name, bytes: bytes, mimeType: mimeType),
  );

  Future<RagDocumentMetadata> _addDocument({
    required String name,
    required List<int> bytes,
    required String mimeType,
  }) async {
    await _initializeIfNeeded();
    _ensureNotDisposed();
    if (bytes.length > _cacheStore.policy.maxSourceBytes) {
      throw ArgumentError('文档大小超过 RAG 缓存允许的上限。');
    }

    _setLoading(true);
    final documentId = const Uuid().v4();
    RagCacheMetadata? cacheEntry;
    try {
      final chunks = await _worker.run<List<RagChunk>>(_RagTask.extract, (
        documentId: documentId,
        name: name,
        mimeType: mimeType,
        bytes: kIsWeb
            ? bytes
            : TransferableTypedData.fromList([
                if (bytes is Uint8List) bytes else Uint8List.fromList(bytes),
              ]),
      ));

      await _attachEmbeddings(chunks);
      cacheEntry = await _cacheStore.write(
        documentId: documentId,
        chunks: chunks,
      );
      final metadata = RagDocumentMetadata(
        id: documentId,
        name: name,
        mimeType: mimeType,
        sizeBytes: bytes.length,
        uploadedAt: DateTime.now(),
        chunkCount: chunks.length,
      );

      final documents = [..._documents, metadata];
      final entries = {..._cacheEntries, documentId: cacheEntry};
      final evicted = await _evictableEntries(entries);
      final index = evicted.isEmpty
          ? await _worker.run<RagIndexMetadata>(
              _RagTask.add,
              await _cacheStore.sourceFor(cacheEntry),
            )
          : await _rebuildIndex(entries.values);
      await _saveState(documents, index, entries);
      _documents.add(metadata);
      _cacheEntries
        ..clear()
        ..addAll(entries);
      await _deleteCacheEntries(evicted);

      _logger.info(
        'RAG document added successfully',
        details: 'docId=$documentId chunks=${chunks.length}',
      );
      return metadata;
    } catch (error, stackTrace) {
      if (cacheEntry != null) await _deleteCacheEntries([cacheEntry]);
      // The worker may have staged changes. Reopen the committed index on retry.
      _isInitialized = false;
      _logger.error(
        'RAG add document failed',
        error: error,
        stackTrace: stackTrace,
        details: 'docId=$documentId',
      );
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  /// 删除文档、缓存和对应索引；操作重复执行安全。
  Future<void> deleteDocument(String documentId) =>
      _trackOperation(() => _deleteDocument(documentId));

  Future<void> _deleteDocument(String documentId) async {
    await _initializeIfNeeded();
    _ensureNotDisposed();
    _setLoading(true);
    try {
      final documents = _documents
          .where((doc) => doc.id != documentId)
          .toList();
      final entries = {..._cacheEntries};
      final entry = entries.remove(documentId);
      final index = await _rebuildIndex(entries.values);
      await _saveState(documents, index, entries);
      _documents.removeWhere((doc) => doc.id == documentId);
      _cacheEntries.remove(documentId);
      if (entry != null) await _deleteCacheEntries([entry]);
      _logger.info(
        'RAG document deleted successfully',
        details: 'docId=$documentId',
      );
    } catch (error, stackTrace) {
      _isInitialized = false;
      _logger.error(
        'RAG delete document failed',
        error: error,
        stackTrace: stackTrace,
        details: 'docId=$documentId',
      );
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  @override
  void dispose() {
    if (_notifierDisposed) return;
    _notifierDisposed = true;
    _disposed = true;
    _worker.close();
    _initFuture = null;
    _documents.clear();
    _cacheEntries.clear();
    super.dispose();
  }

  /// Stops accepting new work and joins all cache/database/embedding
  /// operations before the Module closes rag.db.
  Future<void> close() => _closeFuture ??= _closeResources();

  Future<void> _closeResources() async {
    _disposed = true;
    await _operationTail;
    dispose();
  }

  @override
  Future<T> _trackOperation<T>(Future<T> Function() action) {
    _ensureNotDisposed();
    final operation = _operationTail.then((_) => action());
    _operationTail = operation.then<void>((_) {}, onError: (_, _) {});
    return operation;
  }

  Future<void> _attachEmbeddings(List<RagChunk> chunks) async {
    final apiKey = (await _settings.getAliyunApiKey() ?? '').trim();
    if (apiKey.isEmpty) return;
    final embeddingChars = chunks.fold<int>(
      0,
      (total, chunk) => total + chunk.text.length,
    );
    if (embeddingChars > maxEmbeddingInputChars) {
      throw ArgumentError('Embedding 输入超过 RAG 允许的上限。');
    }

    try {
      final client = _embeddingClientFactory(apiKey: apiKey, logger: _logger);
      final texts = chunks.map((chunk) => chunk.text).toList();
      final embeddings = <List<double>>[];
      for (var start = 0; start < texts.length; start += embeddingBatchSize) {
        final end = (start + embeddingBatchSize).clamp(0, texts.length);
        embeddings.addAll(
          await client.getEmbeddings(
            texts.sublist(start, end),
            textType: 'document',
          ),
        );
      }
      for (
        var index = 0;
        index < chunks.length && index < embeddings.length;
        index++
      ) {
        final embedding = embeddings[index];
        if (embedding.isEmpty) continue;
        final chunk = chunks[index];
        chunks[index] = RagChunk(
          id: chunk.id,
          documentId: chunk.documentId,
          documentName: chunk.documentName,
          text: chunk.text,
          pageNumber: chunk.pageNumber,
          charStartIndex: chunk.charStartIndex,
          charEndIndex: chunk.charEndIndex,
          metadata: {...chunk.metadata, 'embedding': embedding},
        );
      }
    } catch (error, stackTrace) {
      _logger.warning(
        'RAG embedding generation failed; falling back to BM25',
        details: '$error',
      );
      _logger.error(
        'RAG embedding diagnostic',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _saveState(
    List<RagDocumentMetadata> documents,
    RagIndexMetadata index,
    Map<String, RagCacheMetadata> entries,
  ) => _repository.saveState(
    documents: documents,
    index: index,
    cacheEntries: entries.values.toList(),
  );

  Future<RagIndexMetadata> _rebuildIndex(
    Iterable<RagCacheMetadata> entries,
  ) async {
    if (entries.isEmpty) {
      if (_worker.started) await _worker.run<void>(_RagTask.restore, null);
      return RagIndexMetadata(
        totalDocs: 0,
        avgDocLength: 0,
        docLengths: const {},
        invertedIndex: const {},
        updatedAt: DateTime.now(),
      );
    }
    return _worker.run<RagIndexMetadata>(_RagTask.rebuild, [
      for (final entry in entries) await _cacheStore.sourceFor(entry),
    ]);
  }

  Future<List<RagCacheMetadata>> _evictableEntries(
    Map<String, RagCacheMetadata> entries,
  ) async {
    final evicted = <RagCacheMetadata>[];
    final now = DateTime.now();
    final ordered = entries.values.toList()
      ..sort((a, b) => a.lastAccessedAt.compareTo(b.lastAccessedAt));
    var retainedBytes = 0;
    for (final entry in ordered) {
      if (entry.expiresAt.isBefore(now) || !await _cacheStore.exists(entry)) {
        entries.remove(entry.documentId);
        evicted.add(entry);
      } else {
        retainedBytes += entry.sizeBytes;
      }
    }
    for (final entry in ordered) {
      if (retainedBytes <= _cacheStore.policy.maxTotalBytes) break;
      if (entries.remove(entry.documentId) == null) continue;
      retainedBytes -= entry.sizeBytes;
      evicted.add(entry);
    }
    return evicted;
  }

  Future<void> _deleteCacheEntries(Iterable<RagCacheMetadata> entries) async {
    for (final entry in entries) {
      try {
        await _cacheStore.delete(entry);
      } catch (error, stackTrace) {
        _logger.error(
          'RAG cache cleanup failed',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  void _setLoading(bool value) {
    if (_disposed) return;
    _isLoading = value;
    notifyListeners();
  }

  void _ensureNotDisposed() {
    if (_disposed) throw StateError('RagService has been disposed.');
  }
}
