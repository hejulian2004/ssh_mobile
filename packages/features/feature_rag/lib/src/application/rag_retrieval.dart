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
  Future<List<RagChunk>> retrieve(RagRetrievalRequest request) =>
      _trackOperation(() async {
        await _initializeIfNeeded();
        final query = request.query;
        if (_documents.isEmpty || query.trim().isEmpty) return const [];
        final limit = request.limit.clamp(1, maxRetrieveLimit);
        final sources = await _sourcesFor(request.documentIds);
        if (sources.isEmpty) return const [];
        final fallback = (
          query: query,
          limit: limit,
          sources: sources,
          mode: RagSearchMode.bm25,
          vector: const <double>[],
        );
        try {
          final searchMode = request.options.searchMode;
          final mode = searchMode == null
              ? _settings.searchMode
              : RagSearchMode.fromValue(searchMode);
          final key = mode == RagSearchMode.bm25
              ? ''
              : (request.options.aliyunApiKey ??
                        await _settings.getAliyunApiKey() ??
                        '')
                    .trim();
          if (key.isEmpty) return await _search(fallback);

          final client = _embeddingClientFactory(apiKey: key, logger: _logger);
          final vectors = await client.getEmbeddings([
            query,
          ], textType: 'query');
          return await _search((
            query: query,
            limit: limit,
            sources: sources,
            mode: mode,
            vector: vectors.isEmpty ? const [] : vectors.first,
          ));
        } catch (error, stackTrace) {
          _logger.error(
            'RAG retrieval failed',
            error: error,
            stackTrace: stackTrace,
            details: 'queryLength=${query.length}',
          );
          try {
            return await _search(fallback);
          } catch (_) {
            return const [];
          }
        }
      });

  Future<List<RagCacheSource>> _sourcesFor(Set<String>? documentIds) async {
    final sources = <RagCacheSource>[];
    for (final doc in _documents) {
      if (documentIds != null &&
          documentIds.isNotEmpty &&
          !documentIds.contains(doc.id)) {
        continue;
      }
      final entry = _cacheEntries[doc.id];
      if (entry != null) sources.add(await _cacheStore.sourceFor(entry));
    }
    return sources;
  }

  Future<List<RagChunk>> _search(_SearchInput input) async {
    final result = await _worker.run<_SearchResult>(_RagTask.search, input);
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
