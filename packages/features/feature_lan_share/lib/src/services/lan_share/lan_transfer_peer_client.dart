part of 'lan_transfer_service.dart';

class _PairingTransport {
  final cancellation = Completer<void>();

  /// Closing a client may leave a TLS handshake pending until its timeout.
  bool get cancelled => cancellation.isCompleted;

  /// Stop waiting immediately and consume any late transport error.
  Future<T> waitFor<T>(Future<T> operation) => Future.any<T>([
    operation,
    cancellation.future.then<T>((_) {
      // The pairing owner translates cancellation to a typed network failure.
      throw const SocketException('Pairing invitation cancelled');
    }),
  ]);
  HttpClient? client;

  /// Only stop the transport belonging to this pending pairing operation.
  void cancel() {
    if (cancelled) return;
    cancellation.complete();
    client?.close(force: true);
  }
}

final class _PairingInviteAttempt extends _PairingTransport {
  final done = Completer<void>();
}

extension LanTransferPeerClient on LanTransferService {
  /// Stops only the pending invitation request, never trust or shared runtime.
  void cancelPairingInvite(String peerId) {
    _pairingInviteAttempts[peerId]?.cancel();
  }

  /// 广播本机存在，并返回对端端点。
  Future<NetworkResult<LanPairingEndpoint>> sendAnnouncement(
    LanDiscoveredPeer targetDevice,
    String localAlias,
  ) async {
    return _executeWithRetry(
      () async {
        final url = _lanEndpoint(targetDevice, '/api/lan/announce');
        final client = await _createHttpClient(
          peerDeviceId: targetDevice.deviceId,
        );

        try {
          final request = await client
              .postUrl(url)
              .timeout(const Duration(seconds: 4));
          request.followRedirects = false;
          request.headers.contentType = ContentType.json;
          request.write(
            jsonEncode({
              'id': currentDeviceId,
              'alias': localAlias,
              'os': Platform.operatingSystem,
              'port': activePort,
            }),
          );

          final response = await request.close().timeout(
            const Duration(seconds: 4),
          );
          final json = await readBoundedJsonResponse(response);
          if (response.statusCode != HttpStatus.ok) {
            throw lanHttpException(
              response: LanHttpErrorResponse(
                statusCode: response.statusCode,
                body: json,
                peerId: targetDevice.deviceId,
                fallbackMessage: 'LAN announcement was rejected.',
              ),
              operation: NetworkOperation.sendAnnouncement,
            );
          }
          final remoteDeviceId = json['deviceId'];
          final remotePort = json['port'];
          if (remoteDeviceId is! String ||
              remoteDeviceId.isEmpty ||
              remotePort is! num ||
              remotePort < 1 ||
              remotePort > 65535) {
            throw LanNetworkException(
              'LAN announcement response is invalid.',
              code: NetworkErrorCode.invalidArgument,
              operation: NetworkOperation.sendAnnouncement,
              peerId: targetDevice.deviceId,
              statusCode: response.statusCode,
            );
          }
          return NetworkSuccess(
            LanPairingEndpoint(
              remoteDeviceId: remoteDeviceId,
              remotePort: resolvePeer(targetDevice).controlPort,
            ),
          );
        } finally {
          client.close();
        }
      },
      peerId: targetDevice.deviceId,
      operation: NetworkOperation.sendAnnouncement,
    );
  }

  /// 邀请对端打开配对页面。PIN 握手仍是独立步骤，只有它可以建立信任。
  Future<NetworkResult<LanPairingEndpoint>> sendPairingInvite(
    LanDiscoveredPeer targetDevice,
    String localAlias, {
    required String sessionId,
    required DateTime expiresAt,
  }) async {
    if (_closing || _closed) {
      return _pairingInviteFailure(targetDevice, NetworkErrorCode.cancelled);
    }
    if (_pairingInviteAttempts.containsKey(targetDevice.deviceId)) {
      return _pairingInviteFailure(targetDevice, NetworkErrorCode.invalidState);
    }
    final attempt = _PairingInviteAttempt();
    _pairingInviteAttempts[targetDevice.deviceId] = attempt;
    try {
      final pin = _nearbyPins[targetDevice];
      final url = _lanEndpoint(targetDevice, '/api/lan/pairing_invite');
      final client = await _createHttpClient(
        expectedFingerprint: pin,
        peerDeviceId: targetDevice.deviceId,
        allowUntrusted: true,
      );
      attempt.client = client;
      if (_pairingInviteInactive(attempt)) {
        return _pairingInviteFailure(targetDevice, NetworkErrorCode.cancelled);
      }
      final validForMs = expiresAt
          .difference(DateTime.now())
          .inMilliseconds
          .clamp(1, const Duration(minutes: 2).inMilliseconds);
      final request = await attempt.waitFor(
        client.postUrl(url).timeout(const Duration(seconds: 4)),
      );
      if (_pairingInviteInactive(attempt)) {
        request.abort();
        return _pairingInviteFailure(targetDevice, NetworkErrorCode.cancelled);
      }
      request.followRedirects = false;
      request.headers.contentType = ContentType.json;
      request.write(
        jsonEncode({
          'deviceId': currentDeviceId,
          'alias': localAlias,
          'os': Platform.operatingSystem,
          'port': activePort,
          'sessionId': sessionId,
          'validForMs': validForMs,
        }),
      );
      final response = await attempt.waitFor(
        request.close().timeout(const Duration(seconds: 4)),
      );
      final json = await attempt.waitFor(readBoundedJsonResponse(response));
      if (_pairingInviteInactive(attempt)) {
        return _pairingInviteFailure(targetDevice, NetworkErrorCode.cancelled);
      }
      if (response.statusCode != HttpStatus.ok) {
        throw lanHttpException(
          response: LanHttpErrorResponse(
            statusCode: response.statusCode,
            body: json,
            peerId: targetDevice.deviceId,
            fallbackMessage: 'LAN pairing invitation was rejected.',
          ),
          operation: NetworkOperation.sendPairingInvite,
        );
      }
      final remoteDeviceId = _requirePairingEndpointDeviceId(json);
      if (pin != null && remoteDeviceId != targetDevice.deviceId) {
        return _pairingInviteFailure(
          targetDevice,
          NetworkErrorCode.authenticationFailed,
        );
      }
      return NetworkSuccess(
        LanPairingEndpoint(
          remoteDeviceId: remoteDeviceId,
          remotePort: resolvePeer(targetDevice).controlPort,
        ),
      );
    } catch (e) {
      if (_pairingInviteInactive(attempt)) {
        return _pairingInviteFailure(targetDevice, NetworkErrorCode.cancelled);
      }
      return NetworkFailure(
        lanNetworkError(
          e,
          operation: NetworkOperation.sendPairingInvite,
          peerId: targetDevice.deviceId,
        ),
      );
    } finally {
      attempt.client?.close(force: true);
      if (identical(_pairingInviteAttempts[targetDevice.deviceId], attempt)) {
        _pairingInviteAttempts.remove(targetDevice.deviceId);
      }
      attempt.done.complete();
    }
  }

  NetworkFailure<LanPairingEndpoint> _pairingInviteFailure(
    LanDiscoveredPeer targetDevice,
    NetworkErrorCode code,
  ) => NetworkFailure(
    NetworkError(
      code: code,
      message: code == NetworkErrorCode.cancelled
          ? 'LAN pairing invitation cancelled.'
          : 'A pairing invitation is already connecting.',
      operation: NetworkOperation.sendPairingInvite,
      peerId: targetDevice.deviceId,
    ),
  );

  bool _pairingInviteInactive(_PairingInviteAttempt attempt) =>
      attempt.cancelled || _closing || _closed;

  String _requirePairingEndpointDeviceId(Map<String, dynamic> json) {
    final remoteDeviceId = json['deviceId'];
    final remotePort = json['port'];
    if (remoteDeviceId is! String ||
        remoteDeviceId.isEmpty ||
        remotePort is! num ||
        remotePort < 1 ||
        remotePort > 65535) {
      throw const FormatException('Invalid LAN pairing endpoint response.');
    }
    return remoteDeviceId;
  }
}
