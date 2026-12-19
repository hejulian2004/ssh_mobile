// Authenticated, E2E-metadata streaming media transfer for desktop
// collaboration (clipboard images, copied files, and dragged files).

part of 'lan_transfer_service.dart';

/// Kind of ephemeral media transferred during an active collaboration session.
enum LanCollaborationMediaKind { image, file, dragFile }

/// Completed batch of ephemeral collaboration media stored in the local
/// collaboration cache directory.
typedef LanCollaborationMediaEvent = ({
  String peerId,
  LanCollaborationMediaKind kind,
  String batchId,
  List<String> paths,
});

/// Real-time progress snapshot for an outgoing or incoming collaboration
/// image/file transfer.
typedef LanCollaborationTransferProgress = ({
  String peerId,
  String transferId,
  LanCollaborationMediaKind kind,
  String fileName,
  int fileIndex,
  int fileCount,
  int bytesTransferred,
  int totalBytes,
  bool isOutgoing,
  bool completed,
  String? savedDirectory,
  String? error,
});

/// Streaming collaboration media endpoints and client methods on
/// [LanTransferService].
extension LanTransferCollaborationMedia on LanTransferService {
  /// Maximum accepted byte length for a single clipboard image (32 MiB).
  static const int maxCollaborationImageBytes = 32 * 1024 * 1024;

  /// Maximum accepted byte length for a single copied/dragged file (512 MiB).
  static const int maxCollaborationFileBytes = 512 * 1024 * 1024;

  /// Maximum number of files permitted in a single collaboration batch.
  static const int maxCollaborationBatchFiles = 32;

  static const int _progressStrideBytes = 64 * 1024;

  /// Receives one authenticated, E2E-metadata collaboration image or file
  /// stream and writes it into the isolated collaboration cache directory.
  Future<void> _handleCollaborationTransferRequest(HttpRequest request) async {
    final senderDeviceId = await _protocolGuard.authorize(request);
    if (request.headers.value('x-e2e-pubkey') != '1') {
      throw const LanHttpException(
        HttpStatus.upgradeRequired,
        'Collaboration media requires application E2E encryption.',
      );
    }
    final meta = await _readCollaborationMeta(request);
    if (_closing || _closed) {
      throw const LanHttpException(
        HttpStatus.serviceUnavailable,
        'LAN transfer service is shutting down.',
      );
    }
    final targetDir = await _prepareCollaborationBatchDir(meta.batchId);
    final targetFile = await _reserveCollaborationFile(
      targetDir,
      meta.fileName,
    );
    final tempFile = File('${targetFile.path}.part');
    var received = 0;
    var lastReported = 0;
    _emitCollaborationProgress(
      _progressSnapshot(
        peerId: senderDeviceId,
        meta: meta,
        bytesTransferred: 0,
        status: (
          isOutgoing: false,
          completed: false,
          savedDir: null,
          error: null,
        ),
      ),
    );
    try {
      final sink = tempFile.openWrite();
      try {
        await for (final chunk in request) {
          received += chunk.length;
          if (received > meta.totalBytes || received > meta.maxBytes) {
            throw const LanHttpException(
              HttpStatus.requestEntityTooLarge,
              'Collaboration media payload exceeded declared limit.',
            );
          }
          sink.add(chunk);
          if (received - lastReported >= _progressStrideBytes ||
              received == meta.totalBytes) {
            lastReported = received;
            _emitCollaborationProgress(
              _progressSnapshot(
                peerId: senderDeviceId,
                meta: meta,
                bytesTransferred: received,
                status: (
                  isOutgoing: false,
                  completed: false,
                  savedDir: null,
                  error: null,
                ),
              ),
            );
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (received != meta.totalBytes) {
        throw const LanHttpException(
          HttpStatus.badRequest,
          'Collaboration media payload was truncated.',
        );
      }
      if (await targetFile.exists()) await targetFile.delete();
      await tempFile.rename(targetFile.path);
    } catch (_) {
      if (await tempFile.exists()) {
        try {
          await tempFile.delete();
        } catch (_) {}
      }
      if (await targetFile.exists()) {
        try {
          await targetFile.delete();
        } catch (_) {}
      }
      rethrow;
    }

    _recordReceivedBatchFile(
      peerId: senderDeviceId,
      meta: meta,
      savedPath: targetFile.path,
      savedDirectory: targetDir.path,
    );
    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType.json;
    request.response.write(
      jsonEncode({'ok': true, 'transferId': meta.transferId}),
    );
    await request.response.close();
  }

  /// Decrypts and validates the E2E collaboration metadata header.
  Future<_CollaborationMeta> _readCollaborationMeta(HttpRequest request) async {
    final encoded = request.headers.value('x-collab-meta');
    if (encoded == null || encoded.isEmpty || encoded.length > 8192) {
      throw const LanHttpException(
        HttpStatus.badRequest,
        'Missing collaboration media metadata.',
      );
    }
    try {
      final plainBytes = await securityService.decryptE2E(
        base64.decode(encoded),
      );
      final decoded = jsonDecode(utf8.decode(plainBytes));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid collaboration metadata object.');
      }
      final meta = _CollaborationMeta.fromJson(decoded);
      if (meta == null) {
        throw const FormatException('Invalid collaboration metadata fields.');
      }
      return meta;
    } on LanHttpException {
      rethrow;
    } catch (_) {
      throw const LanHttpException(
        HttpStatus.badRequest,
        'Invalid collaboration media metadata.',
      );
    }
  }

  /// Creates the isolated cache directory for one collaboration batch and
  /// prunes stale collaboration batches older than 24 hours.
  Future<Directory> _prepareCollaborationBatchDir(String batchId) async {
    final sandbox = await storageService.getSandboxDirectory();
    final root = Directory(
      '${sandbox.path}${Platform.pathSeparator}collaboration_files',
    );
    if (!await root.exists()) {
      await root.create(recursive: true);
    } else {
      unawaited(_pruneStaleCollaborationDirs(root));
    }
    final safeBatch = batchId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final dir = Directory('${root.path}${Platform.pathSeparator}$safeBatch');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Removes collaboration cache folders older than 24 hours.
  Future<void> _pruneStaleCollaborationDirs(Directory root) async {
    final cutoff = DateTime.now().subtract(const Duration(hours: 24));
    try {
      await for (final entity in root.list()) {
        final stat = await entity.stat();
        if (stat.modified.isBefore(cutoff)) {
          await entity.delete(recursive: true);
        }
      }
    } catch (_) {
      // Best-effort cache cleanup never blocks an active transfer.
    }
  }

  /// Reserves a collision-free file path inside [dir] for [fileName].
  Future<File> _reserveCollaborationFile(Directory dir, String fileName) async {
    final safeName = _sanitizeCollaborationFileName(fileName);
    var candidate = File('${dir.path}${Platform.pathSeparator}$safeName');
    if (!await candidate.exists()) return candidate;
    final dot = safeName.lastIndexOf('.');
    final stem = dot > 0 ? safeName.substring(0, dot) : safeName;
    final ext = dot > 0 ? safeName.substring(dot) : '';
    for (var i = 1; i <= 999; i++) {
      candidate = File('${dir.path}${Platform.pathSeparator}${stem}_$i$ext');
      if (!await candidate.exists()) return candidate;
    }
    return File(
      '${dir.path}${Platform.pathSeparator}${DateTime.now().microsecondsSinceEpoch}_$safeName',
    );
  }

  /// Records one received file into its batch and emits the batch completion
  /// event once all [fileCount] files have landed.
  void _recordReceivedBatchFile({
    required String peerId,
    required _CollaborationMeta meta,
    required String savedPath,
    required String savedDirectory,
  }) {
    final key = '$peerId:${meta.batchId}';
    final entries = _pendingCollaborationBatches.putIfAbsent(
      key,
      () => <int, String>{},
    );
    entries[meta.fileIndex] = savedPath;
    final done = entries.length >= meta.fileCount;
    _emitCollaborationProgress(
      _progressSnapshot(
        peerId: peerId,
        meta: meta,
        bytesTransferred: meta.totalBytes,
        status: (
          isOutgoing: false,
          completed: done,
          savedDir: savedDirectory,
          error: null,
        ),
      ),
    );
    if (!done) return;
    _pendingCollaborationBatches.remove(key);
    final ordered = [for (var i = 0; i < meta.fileCount; i++) ?entries[i]];
    if (ordered.isEmpty) return;
    _emit(_incomingCollaborationMediaController, (
      peerId: peerId,
      kind: meta.kind,
      batchId: meta.batchId,
      paths: ordered,
    ));
  }

  /// Emits one collaboration transfer progress snapshot safely.
  void _emitCollaborationProgress(LanCollaborationTransferProgress progress) {
    _emit(_collaborationTransferProgressController, progress);
  }

  /// Builds a normalized progress snapshot from [meta] and [status].
  static LanCollaborationTransferProgress _progressSnapshot({
    required String peerId,
    required _CollaborationMeta meta,
    required int bytesTransferred,
    required ({
      bool isOutgoing,
      bool completed,
      String? savedDir,
      String? error,
    })
    status,
  }) => (
    peerId: peerId,
    transferId: meta.transferId,
    kind: meta.kind,
    fileName: meta.fileName,
    fileIndex: meta.fileIndex,
    fileCount: meta.fileCount,
    bytesTransferred: bytesTransferred,
    totalBytes: meta.totalBytes,
    isOutgoing: status.isOutgoing,
    completed: status.completed,
    savedDirectory: status.savedDir,
    error: status.error,
  );

  /// Generates a short unique ID for one collaboration transfer batch.
  static String _newCollaborationId() {
    final now = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final hash = Object().hashCode.toUnsigned(32).toRadixString(36);
    return 'cb_${now}_$hash';
  }

  /// Extracts the final path component across POSIX and Windows paths.
  static String _basename(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  /// Removes path traversal and invalid filename characters.
  static String _sanitizeCollaborationFileName(String raw) {
    var name = _basename(raw).trim();
    name = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
    if (name.isEmpty || name == '.' || name == '..') return 'shared_file';
    if (name.length > 180) name = name.substring(0, 180);
    return name;
  }
}

/// Validated metadata header for one streamed collaboration image or file.
final class _CollaborationMeta {
  /// Creates validated collaboration stream metadata.
  const _CollaborationMeta({
    required this.ids,
    required this.file,
    required this.batch,
  });

  final ({String transferId, String batchId}) ids;
  final ({LanCollaborationMediaKind kind, String name, int totalBytes}) file;
  final ({int index, int count}) batch;

  /// Unique transfer identifier for this file.
  String get transferId => ids.transferId;

  /// Batch identifier grouping files sent together.
  String get batchId => ids.batchId;

  /// Media kind of this transfer.
  LanCollaborationMediaKind get kind => file.kind;

  /// Sanitized file name.
  String get fileName => file.name;

  /// Zero-based index inside the batch.
  int get fileIndex => batch.index;

  /// Total files in this batch.
  int get fileCount => batch.count;

  /// Expected byte length of the streamed body.
  int get totalBytes => file.totalBytes;

  /// Maximum permitted payload bytes for this [kind].
  int get maxBytes => kind == LanCollaborationMediaKind.image
      ? LanTransferCollaborationMedia.maxCollaborationImageBytes
      : LanTransferCollaborationMedia.maxCollaborationFileBytes;

  /// Serializes this metadata for E2E encryption in `x-collab-meta`.
  Map<String, Object> toJson() => {
    'transferId': transferId,
    'batchId': batchId,
    'kind': kind.name,
    'fileName': fileName,
    'fileIndex': fileIndex,
    'fileCount': fileCount,
    'totalBytes': totalBytes,
  };

  /// Parses and validates decrypted collaboration metadata JSON.
  static _CollaborationMeta? fromJson(Map<String, dynamic> json) {
    final transferId = json['transferId'];
    final batchId = json['batchId'];
    final kindName = json['kind'];
    final fileName = json['fileName'];
    final fileIndex = json['fileIndex'];
    final fileCount = json['fileCount'];
    final totalBytes = json['totalBytes'];
    final kind = LanCollaborationMediaKind.values
        .where((value) => value.name == kindName)
        .firstOrNull;
    if (transferId is! String ||
        transferId.isEmpty ||
        transferId.length > 128 ||
        batchId is! String ||
        batchId.isEmpty ||
        batchId.length > 128 ||
        kind == null ||
        fileName is! String ||
        fileName.isEmpty ||
        fileName.length > 240 ||
        fileIndex is! int ||
        fileCount is! int ||
        fileCount < 1 ||
        fileCount > LanTransferCollaborationMedia.maxCollaborationBatchFiles ||
        fileIndex < 0 ||
        fileIndex >= fileCount ||
        totalBytes is! int ||
        totalBytes <= 0) {
      return null;
    }
    final meta = _CollaborationMeta(
      ids: (transferId: transferId, batchId: batchId),
      file: (
        kind: kind,
        name: LanTransferCollaborationMedia._sanitizeCollaborationFileName(
          fileName,
        ),
        totalBytes: totalBytes,
      ),
      batch: (index: fileIndex, count: fileCount),
    );
    return totalBytes <= meta.maxBytes ? meta : null;
  }
}
