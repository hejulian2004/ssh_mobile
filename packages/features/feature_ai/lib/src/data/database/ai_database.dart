// AI Feature 的独立 Drift 数据库。
//
// 聊天、Agent 运行指标和 trace 由 AiModule 共同持有在 ai.db 中，共享业务数据库
// 不再声明这些表。生产数据库异常必须向上抛出，禁止静默退回内存实现。

import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

part 'ai_database.g.dart';
part 'tables/ai_chat_tables.dart';
part 'tables/agent_metrics_tables.dart';
part 'tables/agent_trace_tables.dart';
part 'daos/ai_chat_dao.dart';
part 'daos/agent_metrics_dao.dart';
part 'daos/agent_trace_dao.dart';

/// Drift 在平台目录中创建的数据库基名。
const String aiDatabaseName = 'ai';

/// 打开 AI 数据库的执行器。
///
/// 全原生平台留在当前 isolate 打开并限制 SQLite 页缓存，避免为每个独立数据库
/// 派生后台 isolate；macOS 仍使用 Application Support 目录，其它原生平台使用
/// Documents 目录，文件名保持 `ai.sqlite` 不变。
QueryExecutor openAiDatabaseExecutor() {
  if (kIsWeb) {
    return driftDatabase(name: aiDatabaseName);
  }
  return LazyDatabase(() async {
    final directory = defaultTargetPlatform == TargetPlatform.macOS
        ? await getApplicationSupportDirectory()
        : await getApplicationDocumentsDirectory();
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return NativeDatabase(
      File('${directory.path}${Platform.pathSeparator}$aiDatabaseName.sqlite'),
      setup: (database) {
        database.execute('PRAGMA cache_size = -512;');
      },
    );
  });
}

/// AI Module 的独立数据库 Owner。
@DriftDatabase(
  tables: [
    AiChats,
    AiChatMessages,
    AgentRunMetricsTable,
    AgentTraceEventsTable,
  ],
  daos: [AiChatDao, AgentMetricsDao, AgentTraceDao],
)
final class AiDatabase extends _$AiDatabase implements Disposable {
  /// 创建生产 ai.db；关闭责任由 [AiModule] 承担。
  AiDatabase() : super(openAiDatabaseExecutor());

  /// 使用测试执行器，避免单元测试访问平台数据库目录。
  AiDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => migrator.createAll(),
    onUpgrade: (migrator, from, to) async {
      if (from < 2) {
        await migrator.addColumn(aiChats, aiChats.cloudExecution);
        await migrator.addColumn(aiChats, aiChats.contextStart);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  bool _disposed = false;

  /// 关闭数据库句柄；重复调用安全。
  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await close();
  }
}
