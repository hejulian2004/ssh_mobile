part of 'rag_service.dart';

/// Coordinates cache access and optional remote embeddings with the worker.
mixin RagRetrievalMixin implements RagCapability {
  static const int maxRetrieveLimit = 50;

  RagRepository get _repository;
  RagSettingsPort get _settings;
  RagLoggerPort get _logger;
  RagCacheStore get _cacheStore;
  RagEmbeddingFactory get _embeddingClientFactory;
  _RagWorker get _worker;
  List<RagDocumentMetadata> get _documents;
  Map<String, RagCacheMetadata> get _cacheEntries;

  Future<void> _initializeIfNeeded();
  Future<T> _trackOperation<T>(Future<T> Function() action);

  @override
  Future<List<RagChunk>> retrieve(
    String query, {
    int limit = 3,
    Set<String>? filterDocumentIds,
    String? searchMode,
    String? aliyunApiKey,
  }) => _trackOperation(() async {
    await _initializeIfNeeded();
    if (_documents.isEmpty || query.trim().isEmpty) return const [];
    final effectiveLimit = limit.clamp(1, maxRetrieveLimit);
    final sources = <RagCacheSource>[
      for (final doc in _documents)
        if ((filterDocumentIds == null ||
                filterDocumentIds.isEmpty ||
                filterDocumentIds.contains(doc.id)) &&
            _cacheEntries.containsKey(doc.id))
          await _cacheStore.sourceFor(_cacheEntries[doc.id]!),
    ];
    if (sources.isEmpty) return const [];
    try {
      final mode = searchMode == null
          ? _settings.searchMode
          : RagSearchMode.fromValue(searchMode);
      final key = mode == RagSearchMode.bm25
          ? ''
          : (aliyunApiKey ?? await _settings.getAliyunApiKey() ?? '').trim();
      if (key.isEmpty) {
        return await _search(
          query,
          effectiveLimit,
          sources,
          RagSearchMode.bm25,
        );
      }
      final client = _embeddingClientFactory(apiKey: key, logger: _logger);
      final vectors = await client.getEmbeddings([query], textType: 'query');
      return await _search(
        query,
        effectiveLimit,
        sources,
        mode,
        vector: vectors.isEmpty ? const [] : vectors.first,
      );
    } catch (error, stackTrace) {
      _logger.error(
        'RAG retrieval failed',
        error: error,
        stackTrace: stackTrace,
        details: 'queryLength=${query.length}',
      );
      try {
        return await _search(
          query,
          effectiveLimit,
          sources,
          RagSearchMode.bm25,
        );
      } catch (_) {
        return const [];
      }
    }
  });

  Future<List<RagChunk>> _search(
    String query,
    int limit,
    List<RagCacheSource> sources,
    RagSearchMode mode, {
    List<double> vector = const [],
  }) async {
    final result = await _worker.run<_SearchResult>(_RagTask.search, (
      query: query,
      limit: limit,
      sources: sources,
      mode: mode,
      vector: vector,
    ));
    for (final id in result.readIds) {
      final entry = _cacheEntries[id];
      if (entry == null) continue;
      final touched = entry.copyWith(lastAccessedAt: DateTime.now());
      await _repository.updateCacheEntry(touched);
      _cacheEntries[id] = touched;
    }
    return result.hits;
  }
}
