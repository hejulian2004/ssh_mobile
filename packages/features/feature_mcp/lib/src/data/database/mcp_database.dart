// MCP Feature 的独立 Drift 数据库。
//
// MCP 活动记录属于 MCP Module，不再写入共享业务数据库。数据库异常必须向上抛出，
// 不能为了继续启动而静默退回内存实现。

import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

part 'mcp_database.g.dart';
part 'tables/mcp_activity_tables.dart';
part 'daos/mcp_activity_dao.dart';

/// Drift native 数据库名；平台文件名由 Drift 负责补充扩展名。
const mcpDatabaseName = 'mcp';

bool _sqliteTempDirectoryConfigured = false;

/// 打开 MCP 数据库的执行器。
///
/// Android 冷启动实测：drift_flutter 的默认执行器给每个库 `Isolate.spawn` 一个
/// 专属 worker isolate，多个库并行打开仍要 ~730ms 且同时收敛。本库在启动波次里
/// 打开，改为同 isolate 后同一套迁移接近 0ms；库里只有活动记录级的小事务，留在
/// UI isolate 不产生可测的帧延迟。其它平台保持 drift_flutter 原路径，行为不变。
///
/// [directoryProvider] 只给测试用；生产必须由平台给出文档目录。
QueryExecutor openMcpDatabaseExecutor({
  @visibleForTesting Future<Directory> Function()? directoryProvider,
}) {
  if (defaultTargetPlatform != TargetPlatform.android) {
    return driftDatabase(
      name: mcpDatabaseName,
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
      File(p.join(directory.path, '$mcpDatabaseName.sqlite')),
    );
  });
}

/// MCP 模块的数据库工厂类型，供 AppRuntime 测试注入内存执行器。
typedef McpDatabaseFactory = McpDatabase Function();

@DriftDatabase(tables: [McpActivityRecords], daos: [McpActivityDao])
final class McpDatabase extends _$McpDatabase implements Disposable {
  /// 创建生产数据库；关闭责任由 [McpModule] 承担。
  McpDatabase() : super(openMcpDatabaseExecutor());

  /// 使用测试执行器，避免测试访问平台文件系统。
  McpDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator migrator) async {
      await migrator.createAll();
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
