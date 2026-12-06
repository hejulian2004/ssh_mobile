import 'dart:io';
import 'dart:typed_data';

import 'package:network_sdk/network_sdk.dart';
import 'package:path/path.dart' as p;

import '../../domain/lan_document_access.dart';
import 'lan_storage_service.dart';

/// A bounded document operation failed before it could be published.
final class LanDocumentTransferException implements Exception {
  const LanDocumentTransferException(this.code, this.message);

  final NetworkErrorCode code;
  final String message;

  @override
  String toString() => 'LanDocumentTransferException: $message';
}

/// 一次文档发送的来源、上限和取消条件。发送回调单独传入。
final class LanDocumentSendRequest {
  const LanDocumentSendRequest({
    required this.source,
    required this.maxBytes,
    required this.peerId,
    required this.isCancelled,
  });

  final LanDocumentSource source;
  final int maxBytes;
  final String peerId;
  final bool Function() isCancelled;
}

/// Borrows the existing sandbox owner; never creates a second transfer runtime.
final class LanDocumentExchange {
  LanDocumentExchange(this._storage);

  final LanStorageService _storage;
  static const int chunkBytes = 16 * 1024;
  static const int _spaceCheckBytes = 1024 * 1024;

  /// Copies completely before handing the file to the normal send/history path.
  /// Native acceptance is asynchronous: history and sandbox TTL retain the source
  /// after handoff, including failures that can be retried. Only an unsubmitted
  /// partial file belongs to this attempt's cleanup.
  Future<NetworkResult<TransferSession>> sendFromDocument(
    LanDocumentSendRequest request,
    Future<NetworkResult<TransferSession>> Function(String path)
    sendRegularFile,
  ) async {
    File? spill;
    RandomAccessFile? handle;
    var handedOff = false;
    var sourceClosed = false;
    try {
      final limit = _documentLimit(request);
      final declared = request.source.sizeBytes;
      await _checkSpace(declared ?? 0);
      _checkCancelled(request.isCancelled);
      spill = await _storage.getSandboxTargetFile(request.source.displayName);
      handle = await spill.open(mode: FileMode.writeOnly);
      await _copyDocumentChunks(request: request, handle: handle, limit: limit);
      await handle.flush();
      await handle.close();
      handle = null;
      sourceClosed = true;
      await request.source.close();
      _checkCancelled(request.isCancelled);
      handedOff = true;
      return await sendRegularFile(spill.path);
    } catch (error) {
      return _documentSendFailure(error, request);
    } finally {
      try {
        await handle?.close();
      } finally {
        try {
          if (!sourceClosed) await request.source.close();
        } catch (_) {
          // Closing an already-failed source must not skip sandbox cleanup.
        } finally {
          if (!handedOff && spill != null) {
            await _storage.deleteSandboxFile(spill.path);
          }
        }
      }
    }
  }

  /// Exports only a regular file whose lexical and resolved paths are contained
  /// in the sandbox. Every rejected or failed export aborts its selected sink.
  Future<void> exportSandboxFile({
    required File source,
    required LanDocumentSink sink,
    required bool Function() isCancelled,
  }) async {
    RandomAccessFile? handle;
    try {
      _checkCancelled(isCancelled);
      final sandbox = await _storage.getSandboxDirectory();
      if (!_within(sandbox.path, source.path) ||
          await FileSystemEntity.type(source.path, followLinks: false) !=
              FileSystemEntityType.file) {
        throw const LanDocumentTransferException(
          NetworkErrorCode.invalidArgument,
          'Only a regular sandbox file can be exported.',
        );
      }
      final root = await sandbox.resolveSymbolicLinks();
      final candidate = await source.resolveSymbolicLinks();
      if (!_within(root, candidate)) {
        throw const LanDocumentTransferException(
          NetworkErrorCode.invalidArgument,
          'Only a sandbox file can be exported.',
        );
      }
      _checkCancelled(isCancelled);
      handle = await File(candidate).open();
      final buffer = Uint8List(chunkBytes);
      while (true) {
        _checkCancelled(isCancelled);
        final count = await handle.readInto(buffer);
        if (count == 0) break;
        await sink.addChunk(Uint8List.sublistView(buffer, 0, count));
        _checkCancelled(isCancelled);
      }
      _checkCancelled(isCancelled);
      await sink.close();
    } catch (error) {
      try {
        await sink.abort();
      } catch (_) {}
      if (error is LanDocumentTransferException) rethrow;
      throw const LanDocumentTransferException(
        NetworkErrorCode.ioError,
        'Document export failed.',
      );
    } finally {
      await handle?.close();
    }
  }

  int _documentLimit(LanDocumentSendRequest request) {
    _checkCancelled(request.isCancelled);
    if (request.maxBytes < 0) {
      throw const LanDocumentTransferException(
        NetworkErrorCode.invalidArgument,
        'Document byte limit is invalid.',
      );
    }
    final limit = request.maxBytes < LanDocumentLimits.maxSendBytes
        ? request.maxBytes
        : LanDocumentLimits.maxSendBytes;
    final declared = request.source.sizeBytes;
    if (declared != null && (declared < 0 || declared > limit)) {
      throw _tooLarge;
    }
    return limit;
  }

  Future<void> _copyDocumentChunks({
    required LanDocumentSendRequest request,
    required RandomAccessFile handle,
    required int limit,
  }) async {
    var total = 0;
    var spaceBudget = 0;
    while (true) {
      _checkCancelled(request.isCancelled);
      final chunk = await request.source.readChunk();
      _checkCancelled(request.isCancelled);
      if (chunk == null) break;
      if (chunk.isEmpty) continue;
      if (chunk.length > limit - total) throw _tooLarge;
      if (chunk.length > spaceBudget) {
        spaceBudget = await _reserveDocumentSpace(
          request,
          limit: limit,
          total: total,
          chunkLength: chunk.length,
        );
      }
      await handle.writeFrom(chunk);
      total += chunk.length;
      spaceBudget -= chunk.length;
    }
  }

  Future<int> _reserveDocumentSpace(
    LanDocumentSendRequest request, {
    required int limit,
    required int total,
    required int chunkLength,
  }) async {
    final remaining = limit - total;
    final batch = remaining < _spaceCheckBytes ? remaining : _spaceCheckBytes;
    final budget = chunkLength > batch ? chunkLength : batch;
    await _checkSpace(budget);
    _checkCancelled(request.isCancelled);
    return budget;
  }

  NetworkFailure<TransferSession> _documentSendFailure(
    Object error,
    LanDocumentSendRequest request,
  ) {
    final failure = request.isCancelled()
        ? const LanDocumentTransferException(
            NetworkErrorCode.cancelled,
            'Document operation was cancelled.',
          )
        : error is LanDocumentTransferException
        ? error
        : const LanDocumentTransferException(
            NetworkErrorCode.ioError,
            'Document import failed.',
          );
    return NetworkFailure<TransferSession>(
      NetworkError(
        code: failure.code,
        message: failure.message,
        operation: NetworkOperation.sendFile,
        peerId: request.peerId,
      ),
    );
  }

  Future<void> _checkSpace(int requiredBytes) async {
    if (!await _storage.hasSufficientSpace(requiredBytes)) {
      throw const LanDocumentTransferException(
        NetworkErrorCode.resourceLimit,
        'Sandbox space is insufficient or unavailable.',
      );
    }
  }

  void _checkCancelled(bool Function() isCancelled) {
    if (isCancelled()) {
      throw const LanDocumentTransferException(
        NetworkErrorCode.cancelled,
        'Document operation was cancelled.',
      );
    }
  }

  bool _within(String root, String candidate) {
    var rootKey = p.normalize(p.absolute(root));
    var candidateKey = p.normalize(p.absolute(candidate));
    if (Platform.isWindows) {
      rootKey = rootKey.toLowerCase();
      candidateKey = candidateKey.toLowerCase();
    }
    return p.isWithin(rootKey, candidateKey);
  }

  static const _tooLarge = LanDocumentTransferException(
    NetworkErrorCode.resourceLimit,
    'Document is larger than the send limit.',
  );
}
