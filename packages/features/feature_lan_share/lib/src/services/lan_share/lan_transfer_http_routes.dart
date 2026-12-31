part of 'lan_transfer_service.dart';

extension LanTransferHttpRoutes on LanTransferService {
  /// Records the transient remote IPv4 of an already-authenticated inbound
  /// paired peer request in memory so cross-subnet reverse requests (such as
  /// clipboard sync and drag promises) work even when mDNS cannot see the peer.
  void _recordAuthenticatedPeerIp(String peerId, HttpRequest request) {
    final String raw;
    try {
      raw = request.connectionInfo?.remoteAddress.address.trim() ?? '';
    } catch (_) {
      return;
    }
    final normalized = raw.startsWith('::ffff:') ? raw.substring(7) : raw;
    final parsed = InternetAddress.tryParse(normalized);
    if (parsed == null ||
        parsed.type != InternetAddressType.IPv4 ||
        parsed.isLoopback) {
      return;
    }
    _recentAuthenticatedPeerIps[peerId] = normalized;
  }

  /// 在 [startListening] 完成生命周期校验后绑定 HTTPS 监听器。
  Future<int> _bindListeningServer({required int port}) async {
    final securityContext = await securityService.getOrCreateSecurityContext(
      currentDeviceId,
    );
    if (_closing || _closed) {
      throw StateError('LAN transfer service is closed.');
    }
    final candidates = [
      port,
      ...LanTransferService.httpPortCandidates.where((p) => p != port),
    ];

    for (final candidate in candidates) {
      try {
        final server = await HttpServer.bindSecure(
          InternetAddress.anyIPv4,
          candidate,
          securityContext,
          requestClientCertificate: false,
        );
        if (_closing || _closed) {
          await server.close(force: true);
          throw StateError('LAN transfer service is closed.');
        }
        _server = server;
        _isListening = true;
        _server!.listen(handleHttpRequest);
        debugPrint(
          '[LanTransferService] HTTPS server listening on port ${_server!.port}',
        );
        return _server!.port;
      } catch (error) {
        if (_closing || _closed) rethrow;
        debugPrint(
          '[LanTransferService] HTTPS port $candidate unavailable: $error',
        );
      }
    }

    final server = await HttpServer.bindSecure(
      InternetAddress.anyIPv4,
      0,
      securityContext,
      requestClientCertificate: false,
    );
    if (_closing || _closed) {
      await server.close(force: true);
      throw StateError('LAN transfer service is closed.');
    }
    _server = server;
    _isListening = true;
    _server!.listen(handleHttpRequest);
    debugPrint(
      '[LanTransferService] HTTPS server listening on ephemeral port ${_server!.port}',
    );
    return _server!.port;
  }

  /// 处理一个 LAN HTTP 请求并写入规范化安全响应。
  Future<void> _handleHttpRequest(HttpRequest request) async {
    final path = request.uri.path;
    try {
      if (_closing || _closed) {
        throw const LanHttpException(
          HttpStatus.serviceUnavailable,
          'LAN transfer service is shutting down.',
        );
      }
      await _dispatchLanHttp(request, path);
    } on LanHttpException catch (error) {
      try {
        request.response.statusCode = error.statusCode;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'code': _httpErrorCode(error.statusCode).wireValue,
            'message': error.message,
            'operation': _operationForPath(path).wireName,
            if (error.discardPairingProofs) 'discardPairingProofs': true,
            if (request.headers.value('x-device-id') case final peerId?
                when peerId.isNotEmpty)
              'peer_id': peerId,
          }),
        );
        await request.response.close();
      } catch (_) {}
    } catch (error) {
      debugPrint(
        '[LanTransferService] Error handling request $path: '
        'errorType=${error.runtimeType}',
      );
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'code': NetworkErrorCode.ioError.wireValue,
            'message': 'LAN request failed.',
            'operation': _operationForPath(path).wireName,
            if (request.headers.value('x-device-id') case final peerId?
                when peerId.isNotEmpty)
              'peer_id': peerId,
          }),
        );
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _dispatchLanHttp(HttpRequest request, String path) async {
    final routes = <(String, String), Future<void> Function(HttpRequest)>{
      ('GET', '/api/lan/nearby'): _handleNearby,
      ('POST', '/api/lan/handshake'): _handleSecureHandshakeRequest,
      ('GET', '/api/lan/ws'): _handleWebSocketUpgrade,
      ('GET', '/api/lan/check_pair'): _handleCheckPairRequest,
      ('POST', '/api/lan/announce'): _handleAnnounceRequest,
      ('POST', '/api/lan/pairing_invite'): _handlePairingInviteRequest,
      ('GET', '/api/lan/capabilities'): _handleCapabilitiesRequest,
      ('POST', '/api/lan/meta'): _handleMetaRequest,
      ('POST', '/api/lan/recall'): _handleRecallRequest,
      ('POST', '/api/lan/input_layout'): _handleInputLayout,
      ('POST', '/api/lan/input_wallpaper'): _handleInputWallpaper,
      ('POST', '/api/lan/input_edge_preview'): _handleInputEdgePreview,
      ('POST', '/api/lan/clipboard_sync'): _handleClipboardSyncRequest,
      ('POST', '/api/lan/collaboration_transfer'):
          _handleCollaborationTransferRequest,
      ('POST', '/api/lan/collaboration_drag_offer'): _handleDragOfferRequest,
      ('POST', '/api/lan/collaboration_drag_fetch'): _handleDragFetchRequest,
    };
    final handler = routes[(request.method, path)];
    if (handler == null) {
      throw const LanHttpException(
        HttpStatus.notFound,
        'LAN endpoint not found.',
      );
    }
    await handler(request);
  }

  /// 将 HTTP 状态映射为稳定的 LAN 错误码。
  NetworkErrorCode _httpErrorCode(int statusCode) {
    if (statusCode == HttpStatus.badRequest ||
        statusCode == HttpStatus.requestEntityTooLarge) {
      return NetworkErrorCode.invalidArgument;
    }
    if (statusCode == HttpStatus.unauthorized ||
        statusCode == HttpStatus.forbidden ||
        statusCode == HttpStatus.upgradeRequired) {
      return NetworkErrorCode.authenticationFailed;
    }
    if (statusCode == HttpStatus.requestTimeout ||
        statusCode == HttpStatus.gatewayTimeout) {
      return NetworkErrorCode.timeout;
    }
    if (statusCode == HttpStatus.notFound) {
      return NetworkErrorCode.noRoute;
    }
    return NetworkErrorCode.ioError;
  }

  /// 返回 HTTP 端点路径对应的稳定操作名称。
  NetworkOperation _operationForPath(String path) {
    return switch (path) {
      '/api/lan/handshake' => NetworkOperation.sendHandshake,
      '/api/lan/ws' => NetworkOperation.connectWebSocket,
      '/api/lan/check_pair' => NetworkOperation.checkPair,
      '/api/lan/announce' => NetworkOperation.sendAnnouncement,
      '/api/lan/pairing_invite' => NetworkOperation.sendPairingInvite,
      '/api/lan/capabilities' => NetworkOperation.readCapabilities,
      '/api/lan/meta' => NetworkOperation.sendMeta,
      '/api/lan/input_layout' => NetworkOperation.sendMeta,
      '/api/lan/input_wallpaper' => NetworkOperation.sendMeta,
      '/api/lan/input_edge_preview' => NetworkOperation.sendMeta,
      '/api/lan/clipboard_sync' => NetworkOperation.sendMeta,
      '/api/lan/collaboration_transfer' => NetworkOperation.sendMeta,
      '/api/lan/collaboration_drag_offer' => NetworkOperation.sendMeta,
      '/api/lan/collaboration_drag_fetch' => NetworkOperation.sendMeta,
      '/api/lan/recall' => NetworkOperation.sendRecall,
      _ => NetworkOperation.lanRequest,
    };
  }

  /// 提供端点专属的原生能力数据。
  Future<void> _handleCapabilitiesRequest(HttpRequest request) async {
    final senderDeviceId = await _protocolGuard.authorize(request);
    _recordAuthenticatedPeerIp(senderDeviceId, request);
    final pubKeyBytes = await securityService.getStaticX25519PublicKeyBytes();
    final networkIdentityKey = await networkIdentityPublicKeyProvider?.call();
    final nativeTransferPort = nativeTransferPortProvider?.call();
    final nativeTransferReady =
        networkIdentityKey != null &&
        nativeTransferPort != null &&
        nativeTransferPort >= 1 &&
        nativeTransferPort <= 65535;
    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType.json;
    request.response.write(
      jsonEncode({
        'protocolVersion': LanControlProtocol.version,
        'e2eEncryption': LanSecurityService.supportsE2EEncryption,
        'x25519PubKey': base64.encode(pubKeyBytes),
        if (networkIdentityKey != null)
          'networkIdentityPubKey': base64.encode(networkIdentityKey),
        'quicFileTransfer': nativeTransferReady,
        if (nativeTransferReady) 'quicPort': nativeTransferPort,
        if (nativeTransferReady && (Platform.isMacOS || Platform.isWindows))
          'desktopInputVersion': LanControlProtocol.desktopInputVersion,
      }),
    );
    await request.response.close();
  }
}
