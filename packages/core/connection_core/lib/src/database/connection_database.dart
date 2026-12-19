import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

part 'connection_database.g.dart';
part 'tables/connection_table.dart';
part 'daos/connection_dao.dart';

/// Connection 模块独立数据库的名称。
const String connectionDatabaseName = 'connection';

bool _sqliteTempDirectoryConfigured = false;

/// 打开 Connection 数据库的执行器。
///
/// 全原生平台均在当前 isolate 打开，避免为每个独立库 `Isolate.spawn` 专属
/// worker isolate（桌面端会带来额外线程与每 isolate 堆开销，Android 冷启动实测
/// 也会产生 ~730ms 串行收敛）。库内都是列表级小事务，留在 UI isolate 不产生
/// 可测的帧延迟；同时通过 `PRAGMA cache_size = -512` 约束 SQLite 页缓存上限。
/// macOS 仍使用 Application Support 目录，其它原生平台使用 Documents 目录，
/// 文件名保持 `connection.sqlite` 不变；Web 保持 drift_flutter 路径。
///
/// [directoryProvider] 只给测试用；生产必须由平台给出对应目录。
QueryExecutor openConnectionDatabaseExecutor({
  @visibleForTesting Future<Directory> Function()? directoryProvider,
}) {
  if (kIsWeb) {
    return driftDatabase(name: connectionDatabaseName);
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
      File(p.join(directory.path, '$connectionDatabaseName.sqlite')),
      setup: (database) {
        database.execute('PRAGMA cache_size = -512;');
      },
    );
  });
}

/// 只保存 Connection 结构和 Host Key 元数据的 Drift 数据库。
///
/// 默认构造函数用 [openConnectionDatabaseExecutor] 打开 `connection.sqlite`
/// （Android 同 isolate，其它平台走 drift_flutter）；测试通过
/// [ConnectionDatabase.forTesting] 注入内存 QueryExecutor。数据库 Owner 是
/// AppRuntime，Repository 不得自行复制或关闭它。
@DriftDatabase(tables: [ConnectionTable], daos: [ConnectionDao])
final class ConnectionDatabase extends _$ConnectionDatabase
    implements Disposable {
  /// 打开当前平台的持久化 Connection 数据库。
  factory ConnectionDatabase({QueryExecutor? executor}) {
    return ConnectionDatabase._withExecutor(
      executor ?? openConnectionDatabaseExecutor(),
    );
  }

  ConnectionDatabase._withExecutor(super.executor);

  /// 使用调用方提供的 QueryExecutor，主要供单元测试使用。
  ConnectionDatabase.forTesting(super.executor);

  bool _disposed = false;

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => migrator.createAll(),
    onUpgrade: (migrator, from, to) async {
      if (from < 2) {
        await migrator.addColumn(
          connectionTable,
          connectionTable.outboundNetworkMode,
        );
        await migrator.addColumn(
          connectionTable,
          connectionTable.outboundInterfaceName,
        );
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// 关闭数据库连接，重复调用安全无副作用。
  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await close();
  }
}
