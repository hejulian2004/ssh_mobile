// Playbook Feature 的独立 Drift 数据库。
//
// Module 独占本数据库，避免 Playbook 继续把成长型数据写入共享业务数据库。
// 数据库失败必须向上抛出，不能静默退回内存数据库。

import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

part 'playbook_database.g.dart';
part 'tables/playbook_tables.dart';
part 'daos/playbook_dao.dart';

/// Native 文件名；Drift native 默认生成 `playbook.sqlite`。
const playbookDatabaseName = 'playbook';

bool _sqliteTempDirectoryConfigured = false;

/// 打开 Playbook 数据库的执行器。
///
/// Android 冷启动实测：drift_flutter 的默认执行器给每个库 `Isolate.spawn` 一个
/// 专属 worker isolate，多个库并行打开仍要 ~730ms 且同时收敛。本库在启动波次里
/// 打开，且 AI 侧的剧本读取依赖它，改为同 isolate 后同一套迁移接近 0ms；库里是
/// 剧本列表级的小事务，留在 UI isolate 不产生可测的帧延迟。其它平台保持
/// drift_flutter 原路径，行为不变。
///
/// [directoryProvider] 只给测试用；生产必须由平台给出文档目录。
QueryExecutor openPlaybookDatabaseExecutor({
  @visibleForTesting Future<Directory> Function()? directoryProvider,
}) {
  if (defaultTargetPlatform != TargetPlatform.android) {
    return driftDatabase(
      name: playbookDatabaseName,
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
      File(p.join(directory.path, '$playbookDatabaseName.sqlite')),
    );
  });
}

/// 测试可注入的数据库工厂。
typedef PlaybookDatabaseFactory = PlaybookDatabase Function();

@DriftDatabase(
  tables: [Playbooks, PlaybookRuns, PlaybookRunSteps],
  daos: [PlaybookDao],
)
final class PlaybookDatabase extends _$PlaybookDatabase implements Disposable {
  /// 创建生产数据库；文件句柄由 Module 关闭。
  PlaybookDatabase()
    : super(_configureExecutor(openPlaybookDatabaseExecutor()));

  /// 使用测试执行器创建数据库，不触碰平台文件系统。
  PlaybookDatabase.forTesting(QueryExecutor executor)
    : super(_configureExecutor(executor));

  static QueryExecutor _configureExecutor(QueryExecutor executor) {
    return executor;
  }

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
    },
    onUpgrade: (Migrator m, int from, int to) async {
      if (from < 2) {
        await m.addColumn(playbooks, playbooks.revision);
        // v1 duplicated user-authored metadata in plaintext even though the
        // canonical JSON was encrypted. Readers already use content_json, so
        // blank the compatibility columns during migration.
        await customStatement(
          "UPDATE playbooks SET name = '', description = ''",
        );
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  bool _disposed = false;

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await close();
  }
}
