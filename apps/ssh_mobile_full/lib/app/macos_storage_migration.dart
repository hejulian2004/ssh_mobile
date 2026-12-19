// One-time macOS migration moving app databases and LAN sandbox out of
// ~/Documents into Application Support for non-sandboxed desktop builds.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preference key marking that legacy ~/Documents storage has been migrated.
const String macosStorageMigratedPrefKey =
    'macos_storage_migrated_to_support_v1';

/// Known Drift database base names previously stored in ~/Documents on macOS.
const List<String> _databaseNames = <String>[
  'connection',
  'lan_share',
  'mcp',
  'playbook',
  'rag',
  'ai',
  'sftp',
  'terminal',
];

/// SQLite file suffixes moved together with each database file.
const List<String> _sqliteSuffixes = <String>[
  '.sqlite',
  '.sqlite-wal',
  '.sqlite-shm',
];

/// Legacy LAN Share receive sandbox directory name.
const String _lanSandboxFolderName = 'lan_share_sandbox';

/// Moves legacy app databases and LAN sandbox files from [documentsDirectory]
/// to [supportDirectory] once, then records completion in [SharedPreferences].
///
/// Existing destination files are never overwritten. Filesystem or permission
/// errors are absorbed so startup remains resilient if ~/Documents is blocked.
Future<void> migrateMacosDocumentsStorage({
  Future<Directory> Function()? documentsDirectory,
  Future<Directory> Function()? supportDirectory,
  SharedPreferences? preferences,
}) async {
  final prefs = preferences ?? await _loadPreferences();
  if (prefs?.getBool(macosStorageMigratedPrefKey) == true) return;

  final Directory docsDir;
  final Directory supportDir;
  try {
    docsDir = await (documentsDirectory ?? getApplicationDocumentsDirectory)();
    supportDir = await (supportDirectory ?? getApplicationSupportDirectory)();
  } on Object {
    return;
  }

  if (p.equals(docsDir.path, supportDir.path)) {
    await _markMigrated(prefs);
    return;
  }

  if (!await supportDir.exists()) {
    await supportDir.create(recursive: true);
  }

  for (final name in _databaseNames) {
    await _moveDatabaseGroup(docsDir, supportDir, name);
  }
  await _moveDirectoryIfAbsent(
    Directory(p.join(docsDir.path, _lanSandboxFolderName)),
    Directory(p.join(supportDir.path, _lanSandboxFolderName)),
  );
  await _markMigrated(prefs);
}

/// Moves one SQLite database and its WAL/SHM sidecars if absent in [targetDir].
Future<void> _moveDatabaseGroup(
  Directory sourceDir,
  Directory targetDir,
  String name,
) async {
  final mainTarget = File(p.join(targetDir.path, '$name.sqlite'));
  if (await mainTarget.exists()) return;
  for (final suffix in _sqliteSuffixes) {
    final source = File(p.join(sourceDir.path, '$name$suffix'));
    final target = File(p.join(targetDir.path, '$name$suffix'));
    await _moveFileIfAbsent(source, target);
  }
}

/// Moves [source] to [target] when [source] exists and [target] does not.
Future<void> _moveFileIfAbsent(File source, File target) async {
  try {
    if (!await source.exists() || await target.exists()) return;
    try {
      await source.rename(target.path);
    } on FileSystemException {
      await source.copy(target.path);
      await source.delete();
    }
  } on FileSystemException {
    // Ignore denied or transient filesystem errors so app startup continues.
  }
}

/// Moves [source] directory into [target] when [target] does not already exist.
Future<void> _moveDirectoryIfAbsent(Directory source, Directory target) async {
  try {
    if (!await source.exists() || await target.exists()) return;
    await source.rename(target.path);
  } on FileSystemException {
    // Ignore cross-volume or permission errors; new files will use target.
  }
}

/// Reads shared preferences without failing migration on storage error.
Future<SharedPreferences?> _loadPreferences() async {
  try {
    return await SharedPreferences.getInstance();
  } on Object {
    return null;
  }
}

/// Records the one-time migration completion flag on a best-effort basis.
Future<void> _markMigrated(SharedPreferences? prefs) async {
  if (prefs == null) return;
  try {
    await prefs.setBool(macosStorageMigratedPrefKey, true);
  } on Object {
    // Next startup will safely skip files that already exist in supportDir.
  }
}
