// 冷启动关键路径断言：Android 上 LAN Share 数据库不得由 worker isolate 托管，
// 且必须继续打开同一个 lan_share.sqlite 文件（换执行器不许换存储位置）。
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Directory> tempDirectory() async {
    final directory = await Directory.systemTemp.createTemp('lan-share-db');
    addTearDown(() => directory.delete(recursive: true));
    return directory;
  }

  test('Android 执行器留在当前 isolate，不派生 worker', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final executor = openLanShareDatabaseExecutor(
      directoryProvider: tempDirectory,
    );

    expect(executor, isA<LazyDatabase>());
    expect(executor, isNot(isA<DatabaseConnection>()));
    expect(await (executor as LazyDatabase).opener(), isA<NativeDatabase>());
  });

  test('非 Android 平台保持 drift_flutter 原路径', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    // drift_flutter 会立刻去要平台目录，单测里必须把通道 mock 掉。
    final directory = await tempDirectory();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => directory.path,
        );

    final executor = openLanShareDatabaseExecutor();
    expect(executor, isA<DatabaseConnection>());
    await (executor as DatabaseConnection).close();
  });

  test('同 isolate 执行器打开同名文件并真实落盘可读回', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final directory = await tempDirectory();

    final db = LanShareDatabase.forTesting(
      openLanShareDatabaseExecutor(directoryProvider: () async => directory),
    );
    addTearDown(db.close);

    await db.customStatement('CREATE TABLE probe (x INTEGER NOT NULL)');
    await db.customStatement('INSERT INTO probe (x) VALUES (7)');
    final rows = await db.customSelect('SELECT x FROM probe').get();

    expect(rows.single.data['x'], 7);
    expect(
      await File(
        '${directory.path}${Platform.pathSeparator}lan_share.sqlite',
      ).exists(),
      isTrue,
    );
  });
}
