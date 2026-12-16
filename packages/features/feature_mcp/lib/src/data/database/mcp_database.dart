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
/// 全原生平台均在当前 isolate 打开，避免为每个独立库 `Isolate.spawn` 专属
/// worker isolate（降低桌面端常驻内存与线程数，并保持 Android 冷启动优势）。
/// 库里只有活动记录级的小事务，留在 UI isolate 不产生可测帧延迟；同时通过
/// `PRAGMA cache_size = -512` 约束 SQLite 页缓存上限。macOS 仍使用 Application
/// Support 目录，其它原生平台使用 Documents 目录，文件名不变。
///
/// [directoryProvider] 只给测试用；生产必须由平台给出对应目录。
QueryExecutor openMcpDatabaseExecutor({
  @visibleForTesting Future<Directory> Function()? directoryProvider,
}) {
  if (kIsWeb) {
    return driftDatabase(name: mcpDatabaseName);
  }
  return LazyDatabase(() async {
    if (defaultTargetPlatform == TargetPlatform.android &&
        directoryProvider == null &&
        !_sqliteTempDirectoryConfigured) {
      // sqlite3 默认往 /tmp 落临时文件，Android 上不可写；与 drift_flutter
      // 一样显式指向缓存目录。这是进程级全局设置，做一次即可。
      sqlite3.tempDirectory = (await getTemporaryDirectory()).path;
      _sqliteTempDirectoryConfigured = true;
    }
    final defaultDirectory = defaultTargetPlatform == TargetPlatform.macOS
        ? getApplicationSupportDirectory
        : getApplicationDocumentsDirectory;
    final directory = await (directoryProvider ?? defaultDirectory)();
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    // 文件名与 drift_flutter 的默认布局保持一致，换执行器不得换存储位置。
    return NativeDatabase(
      File(p.join(directory.path, '$mcpDatabaseName.sqlite')),
      setup: (database) {
        database.execute('PRAGMA cache_size = -512;');
      },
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
