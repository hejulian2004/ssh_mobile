// LAN Share 独立 Drift 数据库。
//
// 数据库只承载传输历史和不含密钥、Token 的配对元数据；Module 独占并关闭
// 数据库句柄，ViewModel 和 Repository 不负责重复 close。

import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

part 'lan_share_database.g.dart';
part 'tables/lan_history_tables.dart';
part 'tables/lan_pairing_metadata_tables.dart';
part 'daos/lan_history_dao.dart';
part 'daos/lan_pairing_metadata_dao.dart';

/// Drift 使用的 LAN Share 数据库名称，对应平台文件 `lan_share.sqlite`。
const String lanShareDatabaseName = 'lan_share';

bool _sqliteTempDirectoryConfigured = false;

/// 打开 LAN Share 数据库的执行器。
///
/// 全原生平台均在当前 isolate 打开，避免为每个独立库 `Isolate.spawn` 专属
/// worker isolate（降低桌面端常驻内存与线程数，并保持 Android 冷启动优势）。
/// 库里是传输历史与配对元数据级的小事务，留在 UI isolate 不产生可测帧延迟；
/// 同时通过 `PRAGMA cache_size = -512` 约束 SQLite 页缓存上限。macOS 仍使用
/// Application Support 目录，其它原生平台使用 Documents 目录，文件名不变。
///
/// [directoryProvider] 只给测试用；生产必须由平台给出对应目录。
QueryExecutor openLanShareDatabaseExecutor({
  @visibleForTesting Future<Directory> Function()? directoryProvider,
}) {
  if (kIsWeb) {
    return driftDatabase(name: lanShareDatabaseName);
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
      File(p.join(directory.path, '$lanShareDatabaseName.sqlite')),
      setup: (database) {
        database.execute('PRAGMA cache_size = -512;');
      },
    );
  });
}

/// LAN Share 数据库及其 DAO 的唯一句柄 Owner。
@DriftDatabase(
  tables: [LanTransferRecords, LanPairingMetadata],
  daos: [LanHistoryDao, LanPairingMetadataDao],
)
final class LanShareDatabase extends _$LanShareDatabase implements Disposable {
  /// 打开平台默认路径中的独立数据库。
  factory LanShareDatabase({QueryExecutor? executor}) {
    return LanShareDatabase._withExecutor(
      executor ?? openLanShareDatabaseExecutor(),
    );
  }

  LanShareDatabase._withExecutor(super.executor);

  /// 使用测试 QueryExecutor 创建数据库。
  LanShareDatabase.forTesting(super.executor);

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

  /// 关闭数据库；重复调用安全。
  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await close();
  }
}
