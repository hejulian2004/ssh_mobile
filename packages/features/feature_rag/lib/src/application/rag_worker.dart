part of 'rag_service.dart';

enum _RagTask { extract, restore, rebuild, add, search }

typedef _RagRequest = ({int id, _RagTask task, Object? input});
typedef _RagAnswer = ({
  int id,
  Object? result,
  Object? error,
  StackTrace? stack,
});
typedef _ExtractInput = ({
  String name,
  String documentId,
  String mimeType,
  Object bytes,
});
typedef _SearchInput = ({
  String query,
  int limit,
  List<RagCacheSource> sources,
  RagSearchMode mode,
  List<double> vector,
});
typedef _SearchResult = ({List<RagChunk> hits, Set<String> readIds});

/// Owns a single background index and reports worker errors to pending callers.
final class _RagWorker {
  final _pending = <int, Completer<Object?>>{};
  ReceivePort? _events;
  Isolate? _isolate;
  Completer<SendPort>? _ready;
  Future<SendPort>? _start;
  Bm25SearchEngine? _localIndex;
  int _nextId = 0;
  bool _closed = false;
  bool failed = false;

  bool get started => _start != null || _localIndex != null;

  Future<T> run<T>(_RagTask task, Object? input) async {
    if (_closed) throw StateError('RAG worker is closed.');
    if (kIsWeb) {
      final index = _localIndex ??= Bm25SearchEngine();
      return (await _runRagTask(index, task, input)) as T;
    }
    final port = await (_start ??= _spawn());
    if (_closed) throw StateError('RAG worker is closed.');
    final id = _nextId++;
    final result = Completer<Object?>();
    _pending[id] = result;
    try {
      port.send((id: id, task: task, input: input));
      return (await result.future) as T;
    } finally {
      _pending.remove(id);
    }
  }

  Future<SendPort> _spawn() {
    final events = ReceivePort();
    _events = events;
    final ready = Completer<SendPort>();
    _ready = ready;
    events.listen((Object? event) {
      if (event is SendPort) {
        ready.complete(event);
      } else if (event is _RagAnswer) {
        final pending = _pending[event.id];
        if (event.error case final error?) {
          pending?.completeError(error, event.stack);
        } else {
          pending?.complete(event.result);
        }
      } else {
        final error = StateError('RAG worker stopped unexpectedly.');
        _stop(error);
      }
    });
    unawaited(
      Isolate.spawn(
        _serveRagTasks,
        events.sendPort,
        onError: events.sendPort,
        onExit: events.sendPort,
      ).then<void>(
        (isolate) {
          if (identical(events, _events)) {
            _isolate = isolate;
          } else {
            isolate.kill();
          }
        },
        onError: (Object error, StackTrace stack) {
          if (identical(events, _events)) {
            _stop(StateError('RAG worker could not start.'));
          }
        },
      ),
    );
    return ready.future;
  }

  void close() {
    _closed = true;
    _localIndex = null;
    _stop(StateError('RAG worker is closed.'));
  }

  void _stop(StateError error) {
    final ready = _ready;
    _ready = null;
    if (ready != null && !ready.isCompleted) ready.completeError(error);
    _isolate?.kill();
    _isolate = null;
    _events?.close();
    _events = null;
    _start = null;
    failed = true;
    for (final pending in _pending.values) {
      if (!pending.isCompleted) pending.completeError(error);
    }
    _pending.clear();
    // A lost worker also lost its index. The owning service must reinitialize.
  }
}

Future<void> _serveRagTasks(SendPort events) async {
  final requests = ReceivePort();
  final index = Bm25SearchEngine();
  events.send(requests.sendPort);
  await for (final message in requests) {
    final request = message as _RagRequest;
    try {
      final result = await _runRagTask(index, request.task, request.input);
      events.send((id: request.id, result: result, error: null, stack: null));
    } catch (error, stack) {
      events.send((id: request.id, result: null, error: error, stack: stack));
    }
  }
}

Future<Object?> _runRagTask(
  Bm25SearchEngine index,
  _RagTask task,
  Object? input,
) async => switch (task) {
  _RagTask.extract => _extractRagChunks(input as _ExtractInput),
  _RagTask.restore => _restoreRagIndex(index, input as RagIndexMetadata?),
  _RagTask.rebuild => await _rebuildRagIndex(
    index,
    input as List<RagCacheSource>,
  ),
  _RagTask.add => await _addRagSource(index, input as RagCacheSource),
  _RagTask.search => await _searchRag(index, input as _SearchInput),
};

List<RagChunk> _extractRagChunks(_ExtractInput input) {
  final source = input.bytes;
  final bytes = source is TransferableTypedData
      ? source.materialize().asUint8List()
      : source as List<int>;
  final isPdf =
      input.name.toLowerCase().endsWith('.pdf') ||
      input.mimeType == 'application/pdf';
  final text = isPdf
      ? PdfTextExtractor.extractText(bytes)
      : utf8.decode(bytes, allowMalformed: true);
  if (text.trim().isEmpty) {
    throw ArgumentError('未在文档中提取到有效文本内容。');
  }
  if (text.length > RagService.maxExtractedTextChars) {
    throw ArgumentError('文档提取文本超过 RAG 允许的上限。');
  }
  final chunks = TextChunker.split(
    text: text,
    documentId: input.documentId,
    documentName: input.name,
    chunkSize: 600,
    chunkOverlap: 120,
  );
  if (chunks.isEmpty) throw StateError('文本切块失败。');
  if (chunks.length > RagService.maxChunksPerDocument) {
    throw ArgumentError('文档分块数量超过 RAG 允许的上限。');
  }
  return chunks;
}

Null _restoreRagIndex(Bm25SearchEngine engine, RagIndexMetadata? metadata) {
  engine.clear();
  if (metadata == null) return null;
  engine
    ..totalDocs = metadata.totalDocs
    ..avgDocLength = metadata.avgDocLength
    ..docLengths.addAll(metadata.docLengths)
    ..invertedIndex.addAll(metadata.invertedIndex);
  return null;
}

Future<RagIndexMetadata> _rebuildRagIndex(
  Bm25SearchEngine engine,
  List<RagCacheSource> sources,
) async {
  engine.clear();
  for (final source in sources) {
    engine
      ..addChunks(await readRagCache(source))
      ..chunks.clear();
  }
  return _ragIndexSnapshot(engine);
}

Future<RagIndexMetadata> _addRagSource(
  Bm25SearchEngine engine,
  RagCacheSource source,
) async {
  engine
    ..addChunks(await readRagCache(source))
    ..chunks.clear();
  return _ragIndexSnapshot(engine);
}

RagIndexMetadata _ragIndexSnapshot(Bm25SearchEngine engine) => RagIndexMetadata(
  totalDocs: engine.totalDocs,
  avgDocLength: engine.avgDocLength,
  docLengths: engine.docLengths,
  invertedIndex: engine.invertedIndex,
  updatedAt: DateTime.now(),
);

Future<_SearchResult> _searchRag(
  Bm25SearchEngine index,
  _SearchInput input,
) async {
  final isBm25 = input.mode == RagSearchMode.bm25;
  final candidateIds = <String>{};
  if (isBm25) {
    for (final token in index.tokenize(input.query)) {
      final matches = index.invertedIndex[token];
      if (matches != null) {
        candidateIds.addAll(matches.keys.map((id) => id.split('_c').first));
      }
    }
  }
  // Preserve candidate discovery order for BM25 score ties.
  final byId = {for (final source in input.sources) source.documentId: source};
  final candidates = isBm25 ? candidateIds : byId.keys;
  final chunks = <RagChunk>[];
  final readIds = <String>{};
  for (final id in candidates) {
    final source = byId[id];
    if (source == null) continue;
    final loaded = await readRagCache(source);
    if (loaded.isNotEmpty) {
      readIds.add(id);
      chunks.addAll(loaded);
    }
  }
  final limit = input.limit;
  if (isBm25 || (input.mode == RagSearchMode.hybrid && input.vector.isEmpty)) {
    final engine = Bm25SearchEngine()..addChunks(chunks);
    final hits = engine.search(input.query, limit: limit);
    return (hits: hits.map((item) => item.chunk).toList(), readIds: readIds);
  }
  if (input.vector.isEmpty) return (hits: const <RagChunk>[], readIds: readIds);
  final scored = <ScoredRagChunk>[];
  for (final chunk in chunks) {
    final raw = chunk.metadata['embedding'];
    if (raw is! List) continue;
    final embedding = [
      for (final value in raw)
        if (value is num) value.toDouble(),
    ];
    if (embedding.isNotEmpty) {
      scored.add(
        ScoredRagChunk(
          chunk: chunk,
          score: VectorMath.dotProduct(input.vector, embedding),
        ),
      );
    }
  }
  scored.sort((a, b) => b.score.compareTo(a.score));
  if (input.mode == RagSearchMode.vector) {
    final hits = scored.take(limit).map((item) => item.chunk).toList();
    return (hits: hits, readIds: readIds);
  }
  final engine = Bm25SearchEngine()..addChunks(chunks);
  final bm25 = engine
      .search(input.query, limit: limit * 4)
      .map((item) => item.chunk.id)
      .toList();
  final vector = scored.take(limit * 4).map((item) => item.chunk.id).toList();
  final fused = RrfMerger.merge(bm25Rank: bm25, vectorRank: vector);
  final byChunkId = {for (final chunk in chunks) chunk.id: chunk};
  final hits = [for (final id in fused.take(limit)) byChunkId[id]!];
  return (hits: hits, readIds: readIds);
}
