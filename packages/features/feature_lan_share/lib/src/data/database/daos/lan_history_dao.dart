part of '../lan_share_database.dart';

/// 本次传输结果。未提供失败原因时保留旧值，重试可显式清空。
final class LanHistoryStatusUpdate {
  const LanHistoryStatusUpdate(
    this.status, {
    this.isRecalled,
    this.failureReason,
    this.clearFailureReason = false,
  });

  final String status;
  final bool? isRecalled;
  final String? failureReason;
  final bool clearFailureReason;

  Value<String?> get _failureReasonPatch {
    final reason = failureReason;
    if (reason != null) return Value(reason);
    return clearFailureReason ? const Value(null) : const Value.absent();
  }
}

/// 只更新本次已知的文件进度；省略的值保留现有记录。
final class LanHistoryProgressUpdate {
  const LanHistoryProgressUpdate({
    this.bytesTransferred,
    this.bytesTotal,
    this.localPath,
  });

  final int? bytesTransferred;
  final int? bytesTotal;
  final String? localPath;
}

/// 传输路由的可选数据库补丁。
final class LanHistoryRouteUpdate {
  const LanHistoryRouteUpdate({this.transport, this.routeType, this.avgRtt});

  final String? transport;
  final String? routeType;
  final int? avgRtt;
}

/// LAN 传输历史的查询和状态更新 DAO。
@DriftAccessor(tables: [LanTransferRecords])
class LanHistoryDao extends DatabaseAccessor<LanShareDatabase>
    with _$LanHistoryDaoMixin {
  LanHistoryDao(super.db);

  /// 按创建时间倒序读取历史。
  Future<List<LanTransferRecord>> getAllRecords() {
    return (select(lanTransferRecords)..orderBy([
          (t) => OrderingTerm(expression: t.createdAt, mode: OrderingMode.desc),
        ]))
        .get();
  }

  /// 监听历史变化。
  Stream<List<LanTransferRecord>> watchAllRecords() {
    return (select(lanTransferRecords)..orderBy([
          (t) => OrderingTerm(expression: t.createdAt, mode: OrderingMode.desc),
        ]))
        .watch();
  }

  /// 读取一条历史记录。
  Future<LanTransferRecord?> getRecord(String id) {
    return (select(
      lanTransferRecords,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  /// 插入或替换一条历史记录。
  Future<int> insertRecord(LanTransferRecordsCompanion record) {
    return into(
      lanTransferRecords,
    ).insert(record, mode: InsertMode.insertOrReplace);
  }

  /// 修复或升级敏感字段的加密表示。
  Future<bool> updateSensitiveFields(
    String id, {
    required Value<String?> textContent,
    required Value<String?> manifestJson,
    required Value<String?> sftpRemotePath,
  }) async {
    final count =
        await (update(lanTransferRecords)..where((t) => t.id.equals(id))).write(
          LanTransferRecordsCompanion(
            textContent: textContent,
            manifestJson: manifestJson,
            sftpRemotePath: sftpRemotePath,
          ),
        );
    return count > 0;
  }

  /// 更新传输状态和可选进度元数据。
  Future<bool> updateRecordStatus(
    String id,
    LanHistoryStatusUpdate state, {
    LanHistoryProgressUpdate? progress,
    LanHistoryRouteUpdate? route,
  }) async {
    final count =
        await (update(lanTransferRecords)..where((t) => t.id.equals(id))).write(
          LanTransferRecordsCompanion(
            status: Value(state.status),
            bytesTransferred: _presentIfKnown(progress?.bytesTransferred),
            isRecalled: _presentIfKnown(state.isRecalled),
            localPath: _presentIfKnown(progress?.localPath),
            transport: _presentIfKnown(route?.transport),
            routeType: _presentIfKnown(route?.routeType),
            avgRtt: _presentIfKnown(route?.avgRtt),
            bytesTotal: _presentIfKnown(progress?.bytesTotal),
            failureReason: state._failureReasonPatch,
          ),
        );
    return count > 0;
  }

  static Value<T> _presentIfKnown<T>(T? value) =>
      value == null ? const Value.absent() : Value(value);

  /// 删除一条历史记录。
  Future<int> deleteRecord(String id) =>
      (delete(lanTransferRecords)..where((t) => t.id.equals(id))).go();

  /// 删除指定时间之前的历史记录。
  Future<int> deleteExpiredRecords(int expiredBeforeTimestamp) => (delete(
    lanTransferRecords,
  )..where((t) => t.createdAt.isSmallerThanValue(expiredBeforeTimestamp))).go();

  /// 清空全部历史记录。
  Future<int> clearAllRecords() => delete(lanTransferRecords).go();
}
