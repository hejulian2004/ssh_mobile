// Authenticated, E2E-encrypted drag-and-drop file promise (offer + on-demand
// streaming fetch) protocol for desktop collaboration.

part of 'lan_transfer_service.dart';

/// Metadata for a single file offered in a cross-screen drag promise.
typedef LanDragOfferFile = ({int index, String name, int size});

/// Lightweight drag promise received from a paired peer before transfer starts.
typedef LanDragOfferEvent = ({
  String peerId,
  String offerId,
  List<LanDragOfferFile> files,
});

/// Parameters describing one promised file to fetch on drop.
typedef LanDragFetchRequest = ({
  String offerId,
  int fileIndex,
  String fileName,
  int fileCount,
  int totalBytes,
});

/// Stored local paths for an outbound drag promise awaiting peer drop.
final class _OutboundDragOffer {
  /// Creates an outbound offer entry with expiration timestamp.
  const _OutboundDragOffer({required this.paths, required this.expiresAt});

  /// Validated local regular file paths indexed by `fileIndex`.
  final List<String> paths;

  /// Expiration time after which fetch requests are rejected.
  final DateTime expiresAt;
}

/// Drag-and-drop file promise endpoints and client methods on
/// [LanTransferService].
extension LanTransferCollaborationDrag on LanTransferService {
  static const int _maxStoredOffers = 8;
  static const Duration _offerTtl = Duration(minutes: 5);

  /// Receives a lightweight E2E drag offer without transferring file bodies.
  Future<void> _handleDragOfferRequest(HttpRequest request) async {
    final senderDeviceId = await _protocolGuard.authorize(request);
    _recordAuthenticatedPeerIp(senderDeviceId, request);
    if (request.headers.value('x-e2e-pubkey') != '1') {
      throw const LanHttpException(
        HttpStatus.upgradeRequired,
        'Collaboration drag offer requires application E2E encryption.',
      );
    }
    final json = await _readEncryptedMetadata(request);
    final offerId = json['offerId'];
    final rawFiles = json['files'];
    if (offerId is! String ||
        offerId.isEmpty ||
        offerId.length > 128 ||
        rawFiles is! List ||
        rawFiles.isEmpty ||
        rawFiles.length >
            LanTransferCollaborationMedia.maxCollaborationBatchFiles) {
      throw const LanHttpException(
        HttpStatus.badRequest,
        'Invalid collaboration drag offer.',
      );
    }
    final files = <LanDragOfferFile>[];
    for (var i = 0; i < rawFiles.length; i++) {
      final item = rawFiles[i];
      if (item is! Map) {
        throw const LanHttpException(
          HttpStatus.badRequest,
          'Invalid drag offer file entry.',
        );
      }
      final name = item['name'];
      final size = item['size'];
      if (name is! String ||
          name.isEmpty ||
          name.length > 240 ||
          size is! int ||
          size <= 0 ||
          size > LanTransferCollaborationMedia.maxCollaborationFileBytes) {
        throw const LanHttpException(
          HttpStatus.badRequest,
          'Invalid drag offer file metadata.',
        );
      }
      files.add((
        index: i,
        name: LanTransferCollaborationMedia._sanitizeCollaborationFileName(
          name,
        ),
        size: size,
      ));
    }
    if (_closing || _closed) {
      throw const LanHttpException(
        HttpStatus.serviceUnavailable,
        'LAN transfer service is shutting down.',
      );
    }
    _emit(_incomingDragOfferController, (
      peerId: senderDeviceId,
      offerId: offerId,
      files: files,
    ));
    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode({'ok': true, 'offerId': offerId}));
    await request.response.close();
  }

  /// Streams one promised local file on demand when the peer drops the icon.
  Future<void> _handleDragFetchRequest(HttpRequest request) async {
    final senderDeviceId = await _protocolGuard.authorize(request);
    if (request.headers.value('x-e2e-pubkey') != '1') {
      throw const LanHttpException(
        HttpStatus.upgradeRequired,
        'Collaboration drag fetch requires application E2E encryption.',
      );
    }
    final json = await _readEncryptedMetadata(request);
    final offerId = json['offerId'];
    final fileIndex = json['fileIndex'];
    if (offerId is! String ||
        offerId.isEmpty ||
        fileIndex is! int ||
        fileIndex < 0) {
      throw const LanHttpException(
        HttpStatus.badRequest,
        'Invalid collaboration drag fetch request.',
      );
    }
    _pruneExpiredDragOffers();
    final key = '$senderDeviceId:$offerId';
    final offer = _outboundDragOffers[key];
    if (offer == null || fileIndex >= offer.paths.length) {
      throw const LanHttpException(
        HttpStatus.notFound,
        'Drag promise expired or not found.',
      );
    }
    final file = File(offer.paths[fileIndex]);
    if (!await file.exists()) {
      throw const LanHttpException(
        HttpStatus.notFound,
        'Promised file is no longer available.',
      );
    }
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file ||
        stat.size <= 0 ||
        stat.size > LanTransferCollaborationMedia.maxCollaborationFileBytes) {
      throw const LanHttpException(
        HttpStatus.badRequest,
        'Promised file is not transferable.',
      );
    }
    final fileName =
        LanTransferCollaborationMedia._sanitizeCollaborationFileName(
          LanTransferCollaborationMedia._basename(file.path),
        );
    final meta = _CollaborationMeta(
      ids: (transferId: '${offerId}_$fileIndex', batchId: offerId),
      file: (
        kind: LanCollaborationMediaKind.dragFile,
        name: fileName,
        totalBytes: stat.size,
      ),
      batch: (index: fileIndex, count: offer.paths.length),
    );
    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType.binary;
    request.response.headers.contentLength = stat.size;
    var sent = 0;
    var lastReported = 0;
    _emitDragProgress(senderDeviceId, meta, 0, (
      isOutgoing: true,
      completed: false,
      savedDir: null,
      error: null,
    ));
    await for (final chunk in file.openRead()) {
      request.response.add(chunk);
      sent += chunk.length;
      if (sent - lastReported >=
              LanTransferCollaborationMedia._progressStrideBytes ||
          sent == stat.size) {
        lastReported = sent;
        _emitDragProgress(senderDeviceId, meta, sent, (
          isOutgoing: true,
          completed: false,
          savedDir: null,
          error: null,
        ));
      }
    }
    await request.response.close();
    _emitDragProgress(senderDeviceId, meta, stat.size, (
      isOutgoing: true,
      completed: true,
      savedDir: null,
      error: null,
    ));
  }

  /// Sends a lightweight E2E drag offer to [device] and remembers local paths
  /// until the peer drops and fetches them (or the offer expires).
  Future<NetworkResult<void>> sendDragOffer(
    LanDiscoveredPeer device,
    List<String> filePaths, {
    required Uint8List recipientPubKeyBytes,
  }) async {
    final validPaths = <String>[];
    final descriptors = <Map<String, Object>>[];
    for (final rawPath in filePaths) {
      if (validPaths.length >=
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
      validPaths.add(rawPath);
      descriptors.add({'name': name, 'size': stat.size});
    }
    if (validPaths.isEmpty) {
      return NetworkFailure(
        NetworkError(
          code: NetworkErrorCode.invalidArgument,
          message: 'No transferable files for drag offer.',
          operation: NetworkOperation.sendMeta,
          peerId: device.deviceId,
        ),
      );
    }
    final offerId = LanTransferCollaborationMedia._newCollaborationId();
    _storeOutboundDragOffer(device.deviceId, offerId, validPaths);
    try {
      final url = _lanEndpoint(device, '/api/lan/collaboration_drag_offer');
      final client = await _createHttpClient(peerDeviceId: device.deviceId);
      try {
        final request = await client
            .postUrl(url)
            .timeout(const Duration(seconds: 4));
        request.followRedirects = false;
        final authorization = await addPairingAuthorization(
          request.headers,
          device.deviceId,
        );
        if (authorization is NetworkFailure<void>) return authorization;
        final payload = utf8.encode(
          jsonEncode({'offerId': offerId, 'files': descriptors}),
        );
        final encrypted = await securityService.encryptE2EFor(
          Uint8List.fromList(payload),
          recipientPubKeyBytes,
        );
        request.headers.set('x-e2e-pubkey', '1');
        request.headers.contentType = ContentType.binary;
        request.headers.contentLength = encrypted.length;
        request.add(encrypted);
        final response = await request.close().timeout(
          const Duration(seconds: 4),
        );
        final json = await readBoundedJsonResponse(
          response,
          timeout: const Duration(seconds: 4),
        );
        if (response.statusCode != HttpStatus.ok || json['ok'] != true) {
          throw lanHttpException(
            response: LanHttpErrorResponse(
              statusCode: response.statusCode,
              body: json,
              peerId: device.deviceId,
              fallbackMessage: 'Drag offer was rejected.',
            ),
            operation: NetworkOperation.sendMeta,
          );
        }
        return const NetworkSuccess<void>(null);
      } finally {
        client.close();
      }
    } catch (error) {
      return NetworkFailure(
        lanNetworkError(
          error,
          operation: NetworkOperation.sendMeta,
          peerId: device.deviceId,
        ),
      );
    }
  }

  /// Fetches one promised file on demand and streams it directly to
  /// [targetPath] while emitting real-time progress snapshots.
  Future<NetworkResult<void>> fetchDragOfferFile({
    required LanDiscoveredPeer device,
    required LanDragFetchRequest request,
    required String targetPath,
    required Uint8List recipientPubKeyBytes,
  }) async {
    final meta = _CollaborationMeta(
      ids: (
        transferId: '${request.offerId}_${request.fileIndex}',
        batchId: request.offerId,
      ),
      file: (
        kind: LanCollaborationMediaKind.dragFile,
        name: request.fileName,
        totalBytes: request.totalBytes,
      ),
      batch: (index: request.fileIndex, count: request.fileCount),
    );
    final targetDir = File(targetPath).parent.path;
    _emitDragProgress(device.deviceId, meta, 0, (
      isOutgoing: false,
      completed: false,
      savedDir: targetDir,
      error: null,
    ));
    try {
      final url = _lanEndpoint(device, '/api/lan/collaboration_drag_fetch');
      final client = await _createHttpClient(peerDeviceId: device.deviceId);
      try {
        final httpReq = await client
            .postUrl(url)
            .timeout(const Duration(seconds: 6));
        httpReq.followRedirects = false;
        final authorization = await addPairingAuthorization(
          httpReq.headers,
          device.deviceId,
        );
        if (authorization is NetworkFailure<void>) return authorization;
        final body = utf8.encode(
          jsonEncode({
            'offerId': request.offerId,
            'fileIndex': request.fileIndex,
          }),
        );
        final encrypted = await securityService.encryptE2EFor(
          Uint8List.fromList(body),
          recipientPubKeyBytes,
        );
        httpReq.headers.set('x-e2e-pubkey', '1');
        httpReq.headers.contentType = ContentType.binary;
        httpReq.headers.contentLength = encrypted.length;
        httpReq.add(encrypted);

        final response = await httpReq.close().timeout(
          const Duration(seconds: 30),
        );
        if (response.statusCode != HttpStatus.ok) {
          throw lanHttpException(
            response: LanHttpErrorResponse(
              statusCode: response.statusCode,
              body: const {},
              peerId: device.deviceId,
              fallbackMessage: 'Promised file fetch failed.',
            ),
            operation: NetworkOperation.sendMeta,
          );
        }
        final received = await _writeDragFetchResponse(
          response: response,
          targetPath: targetPath,
          peerId: device.deviceId,
          meta: meta,
        );
        _emitDragProgress(device.deviceId, meta, received, (
          isOutgoing: false,
          completed: true,
          savedDir: targetDir,
          error: null,
        ));
        return const NetworkSuccess<void>(null);
      } finally {
        client.close();
      }
    } catch (error) {
      _emitDragProgress(device.deviceId, meta, 0, (
        isOutgoing: false,
        completed: false,
        savedDir: targetDir,
        error: 'transfer_failed',
      ));
      return NetworkFailure(
        lanNetworkError(
          error,
          operation: NetworkOperation.sendMeta,
          peerId: device.deviceId,
        ),
      );
    }
  }

  /// Streams [response] bytes into [targetPath], cleaning up partial files on
  /// failure and emitting periodic progress snapshots.
  Future<int> _writeDragFetchResponse({
    required HttpClientResponse response,
    required String targetPath,
    required String peerId,
    required _CollaborationMeta meta,
  }) async {
    final outFile = File(targetPath);
    final targetDir = outFile.parent.path;
    await outFile.parent.create(recursive: true);
    final sink = outFile.openWrite();
    var received = 0;
    var lastReported = 0;
    try {
      await for (final chunk in response) {
        received += chunk.length;
        if (received >
            LanTransferCollaborationMedia.maxCollaborationFileBytes) {
          throw const LanHttpException(
            HttpStatus.requestEntityTooLarge,
            'Promised file exceeded maximum size.',
          );
        }
        sink.add(chunk);
        if (received - lastReported >=
                LanTransferCollaborationMedia._progressStrideBytes ||
            received >= meta.totalBytes) {
          lastReported = received;
          _emitDragProgress(peerId, meta, received, (
            isOutgoing: false,
            completed: false,
            savedDir: targetDir,
            error: null,
          ));
        }
      }
      await sink.flush();
      await sink.close();
      return received;
    } catch (_) {
      await sink.close();
      if (await outFile.exists()) {
        try {
          await outFile.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Stores an outbound drag offer and bounds total remembered offers.
  void _storeOutboundDragOffer(
    String peerId,
    String offerId,
    List<String> paths,
  ) {
    _pruneExpiredDragOffers();
    while (_outboundDragOffers.length >= _maxStoredOffers) {
      _outboundDragOffers.remove(_outboundDragOffers.keys.first);
    }
    _outboundDragOffers['$peerId:$offerId'] = _OutboundDragOffer(
      paths: List<String>.unmodifiable(paths),
      expiresAt: DateTime.now().add(_offerTtl),
    );
  }

  /// Emits one drag-promise progress snapshot.
  void _emitDragProgress(
    String peerId,
    _CollaborationMeta meta,
    int bytesTransferred,
    ({bool isOutgoing, bool completed, String? savedDir, String? error}) status,
  ) {
    _emitCollaborationProgress(
      LanTransferCollaborationMedia._progressSnapshot(
        peerId: peerId,
        meta: meta,
        bytesTransferred: bytesTransferred,
        status: status,
      ),
    );
  }

  /// Removes expired outbound drag offers.
  void _pruneExpiredDragOffers() {
    final now = DateTime.now();
    _outboundDragOffers.removeWhere(
      (_, entry) => entry.expiresAt.isBefore(now),
    );
  }
}
