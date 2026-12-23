> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# feature_rag

RAG operations knowledge-base Feature. Exclusively owns `rag.db`, the document/index metadata repository, and bounded local chunk caching; the database stores neither large raw text nor vector bodies.

## Boundaries

- `RagModule` owns the lifecycle of the database, repository, cache store, and `RagService`.
- AI retrieves strictly through `RagCapability` without depending on pages or other Feature implementations.
- API keys, search mode, and logging come from App Shell-injected ports.
- Document cache enforces per-file/total size caps, TTL, and LRU eviction.
- Ingestion bounds source files, PDF page/stream counts, compressed/decompressed stream sizes, total extracted text, chunk counts, and embedding input characters; PDF decompression uses bounded output streams to reject zip bombs.
- On native targets, `RagService` spawns a worker isolate on demand for extraction, chunking, indexing, and retrieval computation, committing index and cache manifests serially and publishing saved document states.
- `RagService.close()` awaits cache, database, and embedding operations and shuts down the worker isolate before `RagModule` closes `rag.db`. Module generations prevent late initializers from re-attaching resources.
- Never reads or migrates legacy `rag_database.json`, `rag_metadata.json`, or legacy App databases.

App Shell may depend only on `package:feature_rag/feature_rag.dart`, never `src/`. Legacy App RAG pages, services, tests, and facades have been deleted, leaving only `rag_feature_adapters.dart`. Public entry exports pure knowledge-base route metadata; `RagViewModel` stays Route-scoped.

## Package contract

- Responsibility: document parsing, BM25/vector/Hybrid retrieval, metadata repository, and bounded cache.
- Non-goals: AI pages, concrete embedding/API-key implementations, legacy RAG migration, or other Feature code.
- Public API: `package:feature_rag/feature_rag.dart`, including `RagCapability` and route metadata.
- Dependencies: `app_core`, `app_ui`, Flutter, Drift, Provider, file/network parsing plugins, and caching SDKs.
- Database: `RagModule` owns `rag.db` (metadata only, no large bodies or vectors). On Android, `openRagDatabaseExecutor` stays on the current isolate; index JSON and retrieval compute run off the UI thread, and other platforms use `drift_flutter`.
- Lifecycle and resource owner: Module owns database, repository, cache store, service shutdown barrier, and init generation; Route Scope owns `RagViewModel`; `AppRuntime` injects settings, logger, and API key port.
- Test commands: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-pub`, `flutter test --no-pub`.
