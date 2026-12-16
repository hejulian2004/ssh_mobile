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
/// Android 冷启动实测：drift_flutter 的默认执行器给每个库 `Isolate.spawn` 一个
/// 专属 worker isolate，多个库并行打开仍要 ~730ms 且同时收敛。本库在启动波次里
/// 打开，改为同 isolate 后同一套迁移接近 0ms；库里是传输历史与配对元数据级的小
/// 事务，留在 UI isolate 不产生可测的帧延迟。其它平台保持 drift_flutter 原路径，
/// 行为不变。
///
/// [directoryProvider] 只给测试用；生产必须由平台给出文档目录。
QueryExecutor openLanShareDatabaseExecutor({
  @visibleForTesting Future<Directory> Function()? directoryProvider,
}) {
  if (defaultTargetPlatform != TargetPlatform.android) {
    return driftDatabase(
      name: lanShareDatabaseName,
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
      File(p.join(directory.path, '$lanShareDatabaseName.sqlite')),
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
