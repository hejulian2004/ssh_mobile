part of 'sftp_service_io.dart';

class SftpDirectoryCacheEntry {
  final List<SftpEntry> entries;
  final DateTime cachedAt;

  SftpDirectoryCacheEntry(this.entries) : cachedAt = DateTime.now();

  bool get isExpired {
    return DateTime.now().difference(cachedAt) > const Duration(seconds: 30);
  }
}

class SftpDirectoryCache {
  final Map<String, Map<String, Map<String, SftpDirectoryCacheEntry>>> _cache =
      {};

  List<SftpEntry>? get(
    String connectionId,
    String targetFingerprint,
    String path,
  ) {
    final targetCache = _cache[connectionId]?[targetFingerprint];
    final entry = targetCache?[path];
    if (entry == null) return null;
    if (entry.isExpired) {
      targetCache!.remove(path);
      _prune(connectionId, targetFingerprint);
      return null;
    }
    return entry.entries;
  }

  void set(
    String connectionId,
    String targetFingerprint,
    String path,
    List<SftpEntry> entries,
  ) {
    final connectionCache = _cache.putIfAbsent(connectionId, () => {});
    final targetCache = connectionCache.putIfAbsent(
      targetFingerprint,
      () => {},
    );
    targetCache[path] = SftpDirectoryCacheEntry(entries);
  }

  void invalidate(
    String connectionId,
    String targetFingerprint, [
    String? path,
  ]) {
    if (path != null) {
      _cache[connectionId]?[targetFingerprint]?.remove(path);
      _prune(connectionId, targetFingerprint);
    } else {
      _cache[connectionId]?.remove(targetFingerprint);
      if (_cache[connectionId]?.isEmpty ?? false) {
        _cache.remove(connectionId);
      }
    }
  }

  void _prune(String connectionId, String targetFingerprint) {
    final connectionCache = _cache[connectionId];
    if (connectionCache == null) return;
    if (connectionCache[targetFingerprint]?.isEmpty ?? false) {
      connectionCache.remove(targetFingerprint);
    }
    if (connectionCache.isEmpty) {
      _cache.remove(connectionId);
    }
  }

  void clear() {
    _cache.clear();
  }
}

/// Identity of one cached remote file, scoped to an immutable target binding.
typedef SftpFileCacheKey = ({
  String connectionId,
  String targetFingerprint,
  String path,
});

/// Remote metadata that determines whether the cached bytes are still current.
typedef SftpFileCacheVersion = ({int? size, DateTime? modifiedAt});

class SftpFileCache {
  const SftpFileCache._();
  static const ToolSecretPolicy _secretPolicy = ToolSecretPolicy();

  static String _hash(String value) =>
      sha256.convert(utf8.encode(value)).toString();

  static String _getConnectionHash(String connectionId) => _hash(connectionId);

  static String _getTargetHash(String targetFingerprint) =>
      _hash(targetFingerprint);

  static String _getPathHash(String path) => _hash(path);

  static String _getLegacyPathHash(String connectionId, String path) =>
      _hash('$connectionId:$path');

  static bool isCacheablePath(String path) =>
      _secretPolicy.suspiciousPathReason(path) == null;

  static Future<File?> _findCachedFile(SftpFileCacheKey key) async {
    final (:connectionId, :targetFingerprint, :path) = key;
    try {
      final tempDir = await getTemporaryDirectory();
      final connectionHash = _getConnectionHash(connectionId);
      final targetHash = _getTargetHash(targetFingerprint);
      final pathHash = _getPathHash(path);
      final prefix = 'sftp_cache_${connectionHash}_${targetHash}_${pathHash}_';
      final legacyPathHash = _getLegacyPathHash(connectionId, path);
      final previousPrefix = 'sftp_cache_${connectionHash}_${legacyPathHash}_';
      final legacyPrefix = 'sftp_cache_${legacyPathHash}_';
      File? legacyFile;
      await for (final entity in tempDir.list()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (name.startsWith(prefix)) {
          return entity;
        }
        if (legacyFile == null &&
            (name.startsWith(previousPrefix) ||
                name.startsWith(legacyPrefix))) {
          legacyFile = entity;
        }
      }
      return legacyFile;
    } catch (_) {
      // ignore
    }
    return null;
  }

  static Future<Uint8List?> get(
    SftpFileCacheKey key,
    SftpFileCacheVersion version, {
    int? maxBytes,
  }) async {
    final (:connectionId, :path, targetFingerprint: _) = key;
    if (maxBytes != null && maxBytes < 0) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'must not be negative');
    }
    if (!isCacheablePath(path)) {
      await invalidate(key);
      return null;
    }
    try {
      final cachedFile = await _findCachedFile(key);
      if (cachedFile == null) return null;
      if (!_matchesCachedVersion(cachedFile, version)) {
        await cachedFile.delete();
        return null;
      }
      if (maxBytes != null &&
          await cachedFile.length() > (maxBytes * 2) + 512) {
        await cachedFile.delete();
        AppLogService.instance.warning(
          'SFTP cache entry exceeded the bounded read envelope',
          details: SftpLogSafety.details(
            operation: 'cache_envelope_rejected',
            connectionId: connectionId,
            path: path,
            maxBytes: maxBytes,
          ),
        );
        return null;
      }
      final encryptedBytes = await cachedFile.readAsBytes();
      if (!DataProtectionService.instance.isEncryptedBytes(encryptedBytes)) {
        await cachedFile.delete();
        return null;
      }
      try {
        final bytes = await DataProtectionService.instance.decryptBytes(
          encryptedBytes,
          maxPlaintextBytes: maxBytes,
        );
        AppLogService.instance.info(
          'SFTP preview Cache hit',
          details: SftpLogSafety.details(
            operation: 'cache_hit',
            connectionId: connectionId,
            path: path,
            bytes: bytes.length,
          ),
        );
        return bytes;
      } catch (_) {
        await cachedFile.delete();
        return null;
      }
    } catch (e) {
      AppLogService.instance.warning(
        'SFTP Cache read failed',
        details: SftpLogSafety.details(
          operation: 'cache_read',
          connectionId: connectionId,
          path: path,
          error: e,
        ),
      );
    }
    return null;
  }

  static bool _matchesCachedVersion(File file, SftpFileCacheVersion version) {
    final nameParts = p.basename(file.path).split('_');
    if (nameParts.length < 7) return false;
    final cachedSize = int.tryParse(nameParts[5]);
    final cachedTime = int.tryParse(nameParts[6]);
    return cachedSize == version.size &&
        cachedTime == (version.modifiedAt?.millisecondsSinceEpoch ?? 0);
  }

  static Future<void> put(
    SftpFileCacheKey key,
    SftpFileCacheVersion version,
    Uint8List bytes,
  ) async {
    final (:connectionId, :targetFingerprint, :path) = key;
    if (!isCacheablePath(path)) {
      await invalidate(key);
      AppLogService.instance.info(
        'SFTP preview Cache skipped for sensitive path',
        details: SftpLogSafety.details(
          operation: 'cache_sensitive_path_skipped',
          connectionId: connectionId,
          path: path,
        ),
      );
      return;
    }
    try {
      final stale = await _findCachedFile(key);
      if (stale != null) {
        await stale.delete();
      }

      final tempDir = await getTemporaryDirectory();
      final connectionHash = _getConnectionHash(connectionId);
      final targetHash = _getTargetHash(targetFingerprint);
      final pathHash = _getPathHash(path);
      final sizeStr = (version.size ?? 0).toString();
      final timeStr = (version.modifiedAt?.millisecondsSinceEpoch ?? 0)
          .toString();
      final file = File(
        p.join(
          tempDir.path,
          'sftp_cache_${connectionHash}_${targetHash}_${pathHash}_'
          '${sizeStr}_$timeStr',
        ),
      );
      final encryptedBytes = await DataProtectionService.instance.encryptBytes(
        bytes,
      );
      await file.writeAsBytes(encryptedBytes);
      AppLogService.instance.info(
        'SFTP preview Cache written',
        details: SftpLogSafety.details(
          operation: 'cache_write',
          connectionId: connectionId,
          path: path,
          bytes: bytes.length,
        ),
      );
    } catch (e) {
      AppLogService.instance.warning(
        'SFTP Cache write failed',
        details: SftpLogSafety.details(
          operation: 'cache_write',
          connectionId: connectionId,
          path: path,
          error: e,
        ),
      );
    }
  }

  static Future<void> invalidate(SftpFileCacheKey key) async {
    final (:connectionId, :path, targetFingerprint: _) = key;
    try {
      final cachedFile = await _findCachedFile(key);
      if (cachedFile != null) {
        await cachedFile.delete();
        AppLogService.instance.info(
          'SFTP preview Cache invalidated',
          details: SftpLogSafety.details(
            operation: 'cache_invalidate',
            connectionId: connectionId,
            path: path,
          ),
        );
      }
    } catch (_) {
      // ignore
    }
  }

  static Future<void> clearConnection(String connectionId) async {
    try {
      final tempDir = await getTemporaryDirectory();
      final connectionPrefix =
          'sftp_cache_${_getConnectionHash(connectionId)}_';
      await for (final entity in tempDir.list()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (name.startsWith(connectionPrefix) ||
            _isLegacyUnscopedCacheName(name)) {
          await entity.delete();
        }
      }
      AppLogService.instance.info(
        'SFTP preview Cache cleared for connection',
        details: 'connectionId=$connectionId',
      );
    } catch (_) {
      // ignore
    }
  }

  static Future<void> clearAll() async {
    try {
      final tempDir = await getTemporaryDirectory();
      await for (final entity in tempDir.list()) {
        if (entity is File &&
            p.basename(entity.path).startsWith('sftp_cache_')) {
          await entity.delete();
        }
      }
      AppLogService.instance.info('SFTP preview Cache cleared');
    } catch (_) {
      // ignore
    }
  }

  static bool _isLegacyUnscopedCacheName(String name) {
    if (!name.startsWith('sftp_cache_')) return false;
    final parts = name.split('_');
    return parts.length == 5;
  }
}
