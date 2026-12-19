// Authenticated streaming client methods for desktop collaboration images and
// files (clipboard images, copied files, and edge-dragged files).

part of 'lan_transfer_service.dart';

/// Outbound streaming client methods for collaboration media on
/// [LanTransferService].
extension LanTransferCollaborationClient on LanTransferService {
  /// Sends a PNG image payload to a paired peer over the authenticated
  /// streaming collaboration endpoint.
  Future<NetworkResult<void>> sendCollaborationImage(
    LanDiscoveredPeer device,
    Uint8List pngBytes, {
    required Uint8List recipientPubKeyBytes,
  }) async {
    if (pngBytes.isEmpty ||
        pngBytes.length >
            LanTransferCollaborationMedia.maxCollaborationImageBytes) {
      return NetworkFailure(
        NetworkError(
          code: NetworkErrorCode.invalidArgument,
          message: 'Collaboration image payload is empty or too large.',
          operation: NetworkOperation.sendMeta,
          peerId: device.deviceId,
        ),
      );
    }
    final batchId = LanTransferCollaborationMedia._newCollaborationId();
    final meta = _CollaborationMeta(
      ids: (transferId: batchId, batchId: batchId),
      file: (
        kind: LanCollaborationMediaKind.image,
        name: 'clipboard_image.png',
        totalBytes: pngBytes.length,
      ),
      batch: (index: 0, count: 1),
    );
    return _sendCollaborationStream(
      device: device,
      meta: meta,
      recipientPubKeyBytes: recipientPubKeyBytes,
      bodyStream: Stream<List<int>>.value(pngBytes),
    );
  }

  /// Sends one or more local files to a paired peer over the authenticated
  /// streaming collaboration endpoint, emitting real-time progress snapshots.
  Future<NetworkResult<void>> sendCollaborationFiles(
    LanDiscoveredPeer device,
    List<String> filePaths, {
    required Uint8List recipientPubKeyBytes,
    bool isDrag = false,
  }) async {
    final files = <({File file, String name, int length})>[];
    for (final rawPath in filePaths) {
      if (files.length >=
          LanTransferCollaborationMedia.maxCollaborationBatchFiles) {
        break;
      }
      final file = File(rawPath);
      if (!await file.exists()) continue;
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) continue;
      if (stat.size <= 0 ||
          stat.size > LanTransferCollaborationMedia.maxCollaborationFileBytes) {
        continue;
      }
      final name = LanTransferCollaborationMedia._sanitizeCollaborationFileName(
        LanTransferCollaborationMedia._basename(rawPath),
      );
      files.add((file: file, name: name, length: stat.size));
    }
    if (files.isEmpty) {
      return NetworkFailure(
        NetworkError(
          code: NetworkErrorCode.invalidArgument,
          message: 'No transferable files were found.',
          operation: NetworkOperation.sendMeta,
          peerId: device.deviceId,
        ),
      );
    }
    final batchId = LanTransferCollaborationMedia._newCollaborationId();
    final kind = isDrag
        ? LanCollaborationMediaKind.dragFile
        : LanCollaborationMediaKind.file;
    for (var i = 0; i < files.length; i++) {
      final entry = files[i];
      final meta = _CollaborationMeta(
        ids: (transferId: '${batchId}_$i', batchId: batchId),
        file: (kind: kind, name: entry.name, totalBytes: entry.length),
        batch: (index: i, count: files.length),
      );
      final result = await _sendCollaborationStream(
        device: device,
        meta: meta,
        recipientPubKeyBytes: recipientPubKeyBytes,
        bodyStream: entry.file.openRead(),
      );
      if (result is NetworkFailure<void>) return result;
    }
    return const NetworkSuccess<void>(null);
  }

  /// Streams one collaboration image or file payload with E2E metadata header.
  Future<NetworkResult<void>> _sendCollaborationStream({
    required LanDiscoveredPeer device,
    required _CollaborationMeta meta,
    required Uint8List recipientPubKeyBytes,
    required Stream<List<int>> bodyStream,
  }) async {
    _emitCollaborationProgress(
      LanTransferCollaborationMedia._progressSnapshot(
        peerId: device.deviceId,
        meta: meta,
        bytesTransferred: 0,
        status: (
          isOutgoing: true,
          completed: false,
          savedDir: null,
          error: null,
        ),
      ),
    );
    try {
      final url = _lanEndpoint(device, '/api/lan/collaboration_transfer');
      final client = await _createHttpClient(peerDeviceId: device.deviceId);
      try {
        final request = await client
            .postUrl(url)
            .timeout(const Duration(seconds: 6));
        request.followRedirects = false;
        final authorization = await addPairingAuthorization(
          request.headers,
          device.deviceId,
        );
        if (authorization is NetworkFailure<void>) return authorization;
        final encryptedMeta = await securityService.encryptE2EFor(
          Uint8List.fromList(utf8.encode(jsonEncode(meta.toJson()))),
          recipientPubKeyBytes,
        );
        request.headers.set('x-e2e-pubkey', '1');
        request.headers.set('x-collab-meta', base64.encode(encryptedMeta));
        request.headers.contentType = ContentType.binary;
        request.headers.contentLength = meta.totalBytes;

        var sent = 0;
        var lastReported = 0;
        await for (final chunk in bodyStream) {
          request.add(chunk);
          sent += chunk.length;
          if (sent - lastReported >=
                  LanTransferCollaborationMedia._progressStrideBytes ||
              sent == meta.totalBytes) {
            lastReported = sent;
            _emitCollaborationProgress(
              LanTransferCollaborationMedia._progressSnapshot(
                peerId: device.deviceId,
                meta: meta,
                bytesTransferred: sent,
                status: (
                  isOutgoing: true,
                  completed: false,
                  savedDir: null,
                  error: null,
                ),
              ),
            );
          }
        }
        final response = await request.close().timeout(
          const Duration(seconds: 30),
        );
        final json = await readBoundedJsonResponse(
          response,
          timeout: const Duration(seconds: 10),
        );
        if (response.statusCode != HttpStatus.ok || json['ok'] != true) {
          throw lanHttpException(
            response: LanHttpErrorResponse(
              statusCode: response.statusCode,
              body: json,
              peerId: device.deviceId,
              fallbackMessage: 'Collaboration media transfer was rejected.',
            ),
            operation: NetworkOperation.sendMeta,
          );
        }
        _emitCollaborationProgress(
          LanTransferCollaborationMedia._progressSnapshot(
            peerId: device.deviceId,
            meta: meta,
            bytesTransferred: meta.totalBytes,
            status: (
              isOutgoing: true,
              completed: true,
              savedDir: null,
              error: null,
            ),
          ),
        );
        return const NetworkSuccess<void>(null);
      } finally {
        client.close();
      }
    } catch (error) {
      _emitCollaborationProgress(
        LanTransferCollaborationMedia._progressSnapshot(
          peerId: device.deviceId,
          meta: meta,
          bytesTransferred: 0,
          status: (
            isOutgoing: true,
            completed: false,
            savedDir: null,
            error: 'transfer_failed',
          ),
        ),
      );
      return NetworkFailure(
        lanNetworkError(
          error,
          operation: NetworkOperation.sendMeta,
          peerId: device.deviceId,
        ),
      );
    }
  }
}
