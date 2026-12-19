// Verifies one-time macOS storage migration from Documents to Application Support.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ssh_mobile/app/macos_storage_migration.dart';

/// Runs tests covering database, sidecar, sandbox, and idempotency behavior.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test(
    'creates missing support directory and records default preferences',
    () async {
      final docs = await Directory.systemTemp.createTemp('migration-create');
      addTearDown(() => docs.delete(recursive: true));
      final support = Directory(p.join(docs.path, 'support'));
      await migrateMacosDocumentsStorage(
        documentsDirectory: () async => docs,
        supportDirectory: () async => support,
      );
      expect(await support.exists(), isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(macosStorageMigratedPrefKey), isTrue);
    },
  );

  test('conflicting destination types leave originals intact', () async {
    final root = await Directory.systemTemp.createTemp('migration-conflict');
    addTearDown(() => root.delete(recursive: true));
    final docs = await Directory(p.join(root.path, 'docs')).create();
    final support = await Directory(p.join(root.path, 'support')).create();
    final original = await File(
      p.join(docs.path, 'connection.sqlite'),
    ).writeAsString('original');
    final sandbox = await Directory(
      p.join(docs.path, 'lan_share_sandbox'),
    ).create();
    await Directory(p.join(support.path, 'connection.sqlite')).create();
    final existing = await File(
      p.join(support.path, 'lan_share_sandbox'),
    ).writeAsString('existing');
    await migrateMacosDocumentsStorage(
      documentsDirectory: () async => docs,
      supportDirectory: () async => support,
    );
    expect(await original.readAsString(), 'original');
    expect(await sandbox.exists(), isTrue);
    expect(await existing.readAsString(), 'existing');
  });

  test(
    'moves sqlite files, sidecars, and sandbox once without overwriting',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'macos_migration_test',
      );
      addTearDown(() => root.delete(recursive: true));
      final docs = await Directory(p.join(root.path, 'docs')).create();
      final support = Directory(p.join(root.path, 'support'));

      await File(
        p.join(docs.path, 'connection.sqlite'),
      ).writeAsString('conn-db');
      await File(
        p.join(docs.path, 'connection.sqlite-wal'),
      ).writeAsString('wal');
      await File(
        p.join(docs.path, 'lan_share.sqlite'),
      ).writeAsString('old-lan');
      await File(p.join(docs.path, 'unrelated.txt')).writeAsString('keep');
      final oldSandbox = await Directory(
        p.join(docs.path, 'lan_share_sandbox'),
      ).create();
      await File(p.join(oldSandbox.path, 'file.bin')).writeAsString('payload');

      await support.create();
      await File(
        p.join(support.path, 'lan_share.sqlite'),
      ).writeAsString('new-lan');

      final prefs = await SharedPreferences.getInstance();
      await migrateMacosDocumentsStorage(
        documentsDirectory: () async => docs,
        supportDirectory: () async => support,
        preferences: prefs,
      );

      expect(prefs.getBool(macosStorageMigratedPrefKey), isTrue);
      expect(
        await File(p.join(support.path, 'connection.sqlite')).readAsString(),
        'conn-db',
      );
      expect(
        await File(
          p.join(support.path, 'connection.sqlite-wal'),
        ).readAsString(),
        'wal',
      );
      expect(
        await File(p.join(docs.path, 'connection.sqlite')).exists(),
        isFalse,
      );
      // Existing target DB must not be overwritten.
      expect(
        await File(p.join(support.path, 'lan_share.sqlite')).readAsString(),
        'new-lan',
      );
      // Unrelated user document must remain untouched in ~/Documents.
      expect(await File(p.join(docs.path, 'unrelated.txt')).exists(), isTrue);
      // LAN sandbox directory moved cleanly.
      expect(
        await File(
          p.join(support.path, 'lan_share_sandbox', 'file.bin'),
        ).readAsString(),
        'payload',
      );
      expect(await oldSandbox.exists(), isFalse);

      // Second run is a no-op once the preference flag is set.
      await File(p.join(docs.path, 'mcp.sqlite')).writeAsString('late');
      await migrateMacosDocumentsStorage(
        documentsDirectory: () async => docs,
        supportDirectory: () async => support,
        preferences: prefs,
      );
      expect(await File(p.join(support.path, 'mcp.sqlite')).exists(), isFalse);
    },
  );

  test(
    'handles identical directories and directory lookup failures safely',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'macos_migration_same',
      );
      addTearDown(() => root.delete(recursive: true));
      final prefs = await SharedPreferences.getInstance();

      await migrateMacosDocumentsStorage(
        documentsDirectory: () async =>
            throw const FileSystemException('denied'),
        supportDirectory: () async => root,
        preferences: prefs,
      );
      expect(prefs.getBool(macosStorageMigratedPrefKey), isNull);

      await migrateMacosDocumentsStorage(
        documentsDirectory: () async => root,
        supportDirectory: () async => root,
        preferences: prefs,
      );
      expect(prefs.getBool(macosStorageMigratedPrefKey), isTrue);
    },
  );
}
