// RAG Feature 的独立 Drift 数据库。
//
// rag.db 只归 RagModule 持有，Repository 不关闭数据库。正文和向量不入库，
// 以便数据库大小与文档缓存生命周期解耦。

import 'dart:convert';
import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../domain/rag_models.dart';

part 'rag_database.g.dart';
part 'tables/rag_tables.dart';
part 'daos/rag_dao.dart';

/// Drift 在平台目录中创建的数据库基名。
const String ragDatabaseName = 'rag';

bool _sqliteTempDirectoryConfigured = false;

/// 打开 RAG 数据库的执行器。
///
/// Android 冷启动实测：drift_flutter 的默认执行器给每个库 `Isolate.spawn` 一个
/// 专属 worker isolate，单独打开本库就要 ~1.1s，是启动波次最后的地板。本库只存
/// 文档元数据、索引 metadata 和缓存条目（正文与向量不入库），向量相似度计算本来
/// 就在 UI isolate 上跑，把这几条小查询也放同 isolate 不增加任何可测负担。其它
/// 平台保持 drift_flutter 原路径，行为不变。
///
/// [directoryProvider] 只给测试用；生产必须由平台给出文档目录。
QueryExecutor openRagDatabaseExecutor({
  @visibleForTesting Future<Directory> Function()? directoryProvider,
}) {
  if (defaultTargetPlatform != TargetPlatform.android) {
    return driftDatabase(
      name: ragDatabaseName,
      native: defaultTargetPlatform == TargetPlatform.macOS
          ? const DriftNativeOptions(
              databaseDirectory: getApplicationSupportDirectory,
            )
          : null,
    );
  }
  return LazyDatabase(() async {
    if (directoryProvider == null && !_sqliteTempDirectoryConfigured) {
      // sqlite3 默认往 /tmp 落临时文件，Android 上不可写；与 drift_flutter
      // 一样显式指向缓存目录。这是进程级全局设置，做一次即可。
      sqlite3.tempDirectory = (await getTemporaryDirectory()).path;
      _sqliteTempDirectoryConfigured = true;
    }
    final directory =
        await (directoryProvider ?? getApplicationDocumentsDirectory)();
    // 文件名与 drift_flutter 的默认布局保持一致，换执行器不得换存储位置。
    return NativeDatabase(
      File(p.join(directory.path, '$ragDatabaseName.sqlite')),
    );
  });
}

@DriftDatabase(
  tables: [RagDocuments, RagIndexMetadataTable, RagCacheEntries],
  daos: [RagDao],
)
final class RagDatabase extends _$RagDatabase implements Disposable {
  /// 打开生产 rag.db，或使用显式 Executor 供测试注入。
  factory RagDatabase({QueryExecutor? executor}) =>
      RagDatabase._(executor ?? openRagDatabaseExecutor());

  RagDatabase._(super.executor);

  /// 创建内存数据库，避免测试写入平台目录。
  RagDatabase.forTesting(super.executor);

  bool _disposed = false;

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => migrator.createAll(),
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// 关闭数据库句柄；重复关闭安全。
  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await close();
  }
}
