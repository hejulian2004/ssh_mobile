// Terminal 独立 Drift 数据库。
//
// 数据库 Owner 是 TerminalModule；Repository 不创建或关闭数据库。Terminal
// 历史数据已经由本 Module 独立持有，不再依赖旧统一业务数据库。

import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'terminal_database.g.dart';
part 'tables/terminal_history_table.dart';
part 'daos/terminal_history_dao.dart';

/// Terminal 数据库的稳定文件名。
const String terminalDatabaseName = 'terminal';

/// 打开 Terminal 数据库的执行器，在原生平台留在当前 isolate 并限制页缓存。
QueryExecutor openTerminalDatabaseExecutor() {
  if (kIsWeb) {
    return driftDatabase(name: terminalDatabaseName);
  }
  return LazyDatabase(() async {
    final directory = defaultTargetPlatform == TargetPlatform.macOS
        ? await getApplicationSupportDirectory()
        : await getApplicationDocumentsDirectory();
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return NativeDatabase(
      File(p.join(directory.path, '$terminalDatabaseName.sqlite')),
      setup: (database) {
        database.execute('PRAGMA cache_size = -512;');
      },
    );
  });
}

/// 只包含 Terminal 元数据的数据库。
@DriftDatabase(tables: [TerminalHistory], daos: [TerminalHistoryDao])
final class TerminalDatabase extends _$TerminalDatabase implements Disposable {
  /// 打开当前平台的 terminal.db。
  factory TerminalDatabase({QueryExecutor? executor}) {
    return TerminalDatabase._withExecutor(
      executor ?? openTerminalDatabaseExecutor(),
    );
  }

  TerminalDatabase._withExecutor(super.executor);

  /// 使用测试 QueryExecutor 创建内存数据库。
  TerminalDatabase.forTesting(super.executor);

  bool _disposed = false;

  /// 数据库 Owner 是否已经执行幂等关闭。
  bool get isDisposed => _disposed;

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => migrator.createAll(),
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// 关闭数据库；重复调用安全。
  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await close();
  }
}
