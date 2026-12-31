part of 'lan_transfer_service.dart';

extension LanTransferContentRoutes on LanTransferService {
  /// 校验并接收文本/剪贴板元数据。
  ///
  /// Binary metadata is intentionally rejected. Files are transferred through
  /// Network V2 and never through this HTTPS control plane.
  Future<void> _handleMetaRequest(HttpRequest request) async {
    final senderDeviceId = await _protocolGuard.authorize(request);
    final e2ePubKeyHeader = request.headers.value('x-e2e-pubkey');
    final isEncrypted = e2ePubKeyHeader == '1';
    if (!isEncrypted) {
      throw const LanHttpException(
        HttpStatus.upgradeRequired,
        'LAN metadata requires application E2E encryption.',
      );
    }
    final json = await _readEncryptedMetadata(request);

    final payloadName = json['payloadType'];
    final validPayload =
        payloadName == LanPayloadType.text.name ||
        payloadName == LanPayloadType.clipboard.name;
    if (!validPayload) {
      throw const LanHttpException(
        HttpStatus.upgradeRequired,
        'Binary LAN payloads require Network V2 transfer.',
      );
    }

    late final LanMessage decodedMessage;
    try {
      decodedMessage = LanMessage.fromJson({
        ...json,
        'localPath': null,
        'isIncoming': true,
        'isRecalled': false,
      });
    } catch (_) {
      throw const LanHttpException(
        HttpStatus.badRequest,
        'Invalid LAN message metadata.',
      );
    }
    _rejectInvalidLanMetadata(decodedMessage, senderDeviceId);

    final message = LanMessage(
      id: decodedMessage.id,
      senderId: senderDeviceId,
      senderAlias: decodedMessage.senderAlias,
      receiverId: currentDeviceId,
      payloadType: decodedMessage.payloadType,
      textContent: decodedMessage.textContent,
      fileName: null,
      fileSize: 0,
      status: LanTransferStatus.completed,
      bytesTransferred: 0,
      createdAt: DateTime.now(),
      isIncoming: true,
    );

    if (_closing || _closed) {
      throw const LanHttpException(
        HttpStatus.serviceUnavailable,
        'LAN transfer service is shutting down.',
      );
    }

    _emit(_incomingMessageController, message);

    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode({'id': message.id}));
    await request.response.close();
  }

  Future<Map<String, dynamic>> _readEncryptedMetadata(
    HttpRequest request, {
    int limit = LanTransferProtocolGuard.maxMetadataBodyBytes,
  }) async {
    final blob = await _protocolGuard.readBytes(request, maxBytes: limit + 60);
    try {
      final plainBytes = await securityService.decryptE2E(blob);
      if (plainBytes.length > limit) {
        throw const LanHttpException(
          HttpStatus.requestEntityTooLarge,
          'Metadata is too large.',
        );
      }
      final decoded = jsonDecode(utf8.decode(plainBytes));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected a JSON object.');
      }
      return decoded;
    } on LanHttpException {
      rethrow;
    } catch (_) {
      throw const LanHttpException(
        HttpStatus.badRequest,
        'Encrypted metadata is invalid.',
      );
    }
  }

  void _rejectInvalidLanMetadata(LanMessage message, String senderDeviceId) {
    final textLength = message.textContent?.length ?? 0;
    if (message.id.isEmpty ||
        message.id.length > 128 ||
        message.senderId != senderDeviceId ||
        message.receiverId != currentDeviceId ||
        message.senderAlias.isEmpty ||
        message.senderAlias.length > 128 ||
        message.fileSize != 0 ||
        textLength > 512 * 1024) {
      throw const LanHttpException(
        HttpStatus.badRequest,
        'Invalid LAN message metadata.',
      );
    }
  }

  /// 校验并广播已配对对端发来的撤回请求。
  Future<void> _handleRecallRequest(HttpRequest request) async {
    final senderDeviceId = await _protocolGuard.authorize(request);
    final json = await _protocolGuard.readJson(request);
    final messageId = json['messageId'] is String
        ? (json['messageId'] as String).trim()
        : '';
    if (messageId.isEmpty || messageId.length > 128) {
      throw const LanHttpException(
        HttpStatus.badRequest,
        'Invalid recalled message ID.',
      );
    }
    _emit(
      _recalledMessageIdController,
      LanRecallRequest(senderDeviceId: senderDeviceId, messageId: messageId),
    );

    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode({'messageId': messageId}));
    await request.response.close();
  }

  /// Only acknowledge once the authorized desktop has accepted the settings.
  Future<void> _handleInputLayout(HttpRequest request) async {
    final peer = await _protocolGuard.authorize(request);
    if (request.headers.value('x-e2e-pubkey') != '1') {
      throw const LanHttpException(
        HttpStatus.upgradeRequired,
        'Encrypted layout required.',
      );
    }
    final json = await _readEncryptedMetadata(request, limit: 1024);
    final layout = json['layout'];
    if (layout is! Map<String, dynamic> ||
        layout.length != 9 ||
        !layout.values.every((v) => v is int)) {
      throw const LanHttpException(
        HttpStatus.badRequest,
        'Invalid desktop layout.',
      );
    }
    if (_closing ||
        _closed ||
        await onInputLayout?.call(peer, Map<String, int>.from(layout)) !=
            true) {
      throw const LanHttpException(
        HttpStatus.forbidden,
        'Desktop layout not accepted.',
      );
    }
    _recordAuthenticatedPeerIp(peer, request);
    final localDisplay = await onReadLocalInputDisplay?.call(peer);
    request.response.headers.contentType = ContentType.json;
    request.response.write(
      jsonEncode({
        'ok': true,
        if (localDisplay != null) ...{
          'displayWidthMm': localDisplay.widthMm,
          'displayHeightMm': localDisplay.heightMm,
        },
      }),
    );
    await request.response.close();
  }

  /// Maximum decoded wallpaper thumbnail size accepted over LAN (64 KB).
  static const int maxInputWallpaperBytes = 65536;

  /// Receives an E2E-encrypted desktop wallpaper thumbnail from a paired peer.
  Future<void> _handleInputWallpaper(HttpRequest request) async {
    final peer = await _protocolGuard.authorize(request);
    if (request.headers.value('x-e2e-pubkey') != '1') {
      throw const LanHttpException(
        HttpStatus.upgradeRequired,
        'Encrypted wallpaper required.',
      );
    }
    final json = await _readEncryptedMetadata(request, limit: 112 * 1024);
    final raw = json['image'];
    if (raw is! String || raw.isEmpty || raw.length > 96 * 1024) {
      throw const LanHttpException(
        HttpStatus.badRequest,
        'Invalid desktop wallpaper.',
      );
    }
    late final Uint8List bytes;
    try {
      bytes = base64Decode(raw);
    } on FormatException {
      throw const LanHttpException(
        HttpStatus.badRequest,
        'Invalid desktop wallpaper.',
      );
    }
    if (bytes.isEmpty || bytes.length > maxInputWallpaperBytes) {
      throw const LanHttpException(
        HttpStatus.badRequest,
        'Invalid desktop wallpaper.',
      );
    }
    if (_closing ||
        _closed ||
        await onInputWallpaper?.call(peer, bytes) != true) {
      throw const LanHttpException(
        HttpStatus.forbidden,
        'Desktop wallpaper not accepted.',
      );
    }
    _recordAuthenticatedPeerIp(peer, request);
    final localWallpaper = await onReadLocalInputWallpaper?.call(peer);
    request.response.headers.contentType = ContentType.json;
    request.response.write(
      jsonEncode({
        'ok': true,
        if (localWallpaper != null &&
            localWallpaper.isNotEmpty &&
            localWallpaper.length <= 44 * 1024)
          'image': base64Encode(localWallpaper),
      }),
    );
    await request.response.close();
  }

  /// Receives an ephemeral E2E-encrypted edge alignment bar preview from a peer.
  Future<void> _handleInputEdgePreview(HttpRequest request) async {
    final peer = await _protocolGuard.authorize(request);
    if (request.headers.value('x-e2e-pubkey') != '1') {
      throw const LanHttpException(
        HttpStatus.upgradeRequired,
        'Encrypted edge preview required.',
      );
    }
    final json = await _readEncryptedMetadata(request, limit: 512);
    if (_closing ||
        _closed ||
        await onInputEdgePreview?.call(peer, json) != true) {
      throw const LanHttpException(
        HttpStatus.forbidden,
        'Edge preview not accepted.',
      );
    }
    _recordAuthenticatedPeerIp(peer, request);
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode({'ok': true}));
    await request.response.close();
  }

  /// Maximum character length accepted for ephemeral clipboard synchronization.
  static const int maxClipboardSyncChars = 256 * 1024;

  /// 校验并接收已配对对端发来的实时剪贴板同步文本。
  ///
  /// Requires pairing authentication and application E2E encryption. Emits the
  /// text on [LanTransferService.incomingClipboardSyncStream] without writing
  /// to chat history or logging user clipboard content.
  Future<void> _handleClipboardSyncRequest(HttpRequest request) async {
    final senderDeviceId = await _protocolGuard.authorize(request);
    _recordAuthenticatedPeerIp(senderDeviceId, request);
    if (request.headers.value('x-e2e-pubkey') != '1') {
      throw const LanHttpException(
        HttpStatus.upgradeRequired,
        'LAN clipboard sync requires application E2E encryption.',
      );
    }
    final json = await _readEncryptedMetadata(request);
    final text = json['text'];
    if (text is! String ||
        text.isEmpty ||
        text.length > maxClipboardSyncChars) {
      throw const LanHttpException(
        HttpStatus.badRequest,
        'Invalid clipboard sync payload.',
      );
    }
    if (_closing || _closed) {
      throw const LanHttpException(
        HttpStatus.serviceUnavailable,
        'LAN transfer service is shutting down.',
      );
    }
    _emit(_incomingClipboardSyncController, (
      peerId: senderDeviceId,
      text: text,
    ));
    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode({'ok': true}));
    await request.response.close();
  }
}
