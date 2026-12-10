import 'dart:async';
import 'dart:typed_data';

import 'package:app_core/app_core.dart';
import 'package:network_sdk/network_sdk.dart';
import 'package:network_transport/network_transport.dart';
import 'package:ssh_mobile_network_native/ssh_mobile_network_native.dart';

part 'realtime_feature_adapters_events.dart';

const _defaultMaxPendingCommands = 32;
const _defaultCommandResultTimeout = Duration(seconds: 30);

/// App Shell adapter from the Runtime-owned native Realtime gateway to the
/// high-level network_sdk session contract.
///
/// Native owns PeerConnection, SDP, ICE, signaling, sockets, and media
/// resources. This adapter correlates queue tickets with typed command results,
/// maps lifecycle events, and never forwards native signaling to a Feature.
final class AppRealtimeSessionBackend
    implements
        RealtimeSessionBackend,
        RealtimeConsentBackend,
        RealtimeIncomingSessionBackend,
        RealtimeApplicationDataBackend {
  AppRealtimeSessionBackend({
    required this._networkRuntime,
    this.logger,
    this.screenVideo = false,
    this.maxPendingCommands = _defaultMaxPendingCommands,
    this.commandResultTimeout = _defaultCommandResultTimeout,
  }) : assert(maxPendingCommands > 0),
       assert(commandResultTimeout > Duration.zero);

  final NetworkRuntime _networkRuntime;
  final AppLogger? logger;
  final bool screenVideo;
  final int maxPendingCommands;
  final Duration commandResultTimeout;
  final StreamController<RealtimeBackendEvent> _events =
      StreamController<RealtimeBackendEvent>.broadcast();
  final Map<String, _PendingRealtimeCommand> _pendingCommands =
      <String, _PendingRealtimeCommand>{};
  NetworkRealtimeGateway? _gateway;
  Future<NetworkRealtimeGateway>? _gatewayFuture;
  StreamSubscription<NativeNetworkEvent>? _nativeSubscription;
  Future<void>? _disposeFuture;
  bool _disposed = false;

  @override
  Stream<RealtimeBackendEvent> get events => _events.stream;

  /// Borrows the configured App runtime's gateway for passive reception.
  /// App startup stays cold; the composition root calls this on first network
  /// activation, before publishing the configured facade to LAN callers.
  void observeGateway(NetworkRealtimeGateway gateway) {
    _ensureUsable();
    if (identical(_gateway, gateway)) return;
    if (_gateway != null) {
      throw StateError('Realtime already observes another runtime gateway.');
    }
    _gateway = gateway;
    _nativeSubscription = gateway.events.listen(_onNativeEvent);
  }

  @override
  Future<SdkResult<void>> sendConsent({
    required String peerId,
    required RealtimeConsent consent,
  }) async {
    _ensureUsable();
    final gateway = await _ensureGateway();
    if (gateway is! NetworkRealtimeConsentGateway) {
      return _failure(
        _RealtimeFailureRequest(
          code: NetworkErrorCode.invalidArgument,
          message: 'Native gateway does not support screen-share consent.',
          operation: NetworkOperation.send,
          target: _RealtimeFailureTarget(peerId: peerId),
        ),
      );
    }
    final revision = _nextConsentRevision(consent.realtimeId);
    final payload = NativeNetworkProtocol.encodeScreenShareConsent(
      NativeScreenShareConsent(
        schemaVersion: consent.schemaVersion,
        operationId: consent.operationId,
        realtimeId: consent.realtimeId,
        sharedSessionInstanceId: consent.sharedSessionInstanceId,
        issuedAtMs: consent.issuedAtMs,
        expiresAtMs: consent.expiresAtMs,
        decision: NativeScreenShareConsentDecision.values.firstWhere(
          (value) => value.wireValue == consent.decision.wireValue,
        ),
        senderPeerId: consent.senderPeerId,
        purpose: NativeScreenShareConsentPurpose.values.firstWhere(
          (value) => value.wireValue == consent.purpose.wireValue,
        ),
        media: NativeScreenShareMediaKind.values.firstWhere(
          (value) => value.wireValue == consent.media.wireValue,
        ),
        requiresAcceptance: consent.requiresAcceptance,
        actionRevision: consent.actionRevision,
      ),
    );
    return _sendCommand(
      operation: NetworkOperation.send,
      peerId: peerId,
      send: (_) =>
          (gateway as NetworkRealtimeConsentGateway).sendScreenShareConsent(
            realtimeId: consent.realtimeId,
            peerId: peerId,
            revision: revision,
            payload: payload,
          ),
    );
  }

  @override
  Future<SdkResult<void>> claimIncomingOffer({
    required RealtimeIncomingSessionOffer offer,
    required RealtimeSession session,
  }) async {
    _ensureUsable();
    final gateway = await _ensureGateway();
    if (gateway is! NetworkRealtimeIncomingOfferGateway) {
      return _failure(
        _RealtimeFailureRequest(
          code: NetworkErrorCode.invalidArgument,
          message:
              'Native gateway does not support incoming screen-share offers.',
          operation: NetworkOperation.connect,
          target: _RealtimeFailureTarget(peerId: offer.authenticatedPeerId),
        ),
      );
    }
    final incomingGateway = gateway as NetworkRealtimeIncomingOfferGateway;
    return _sendCommand(
      operation: NetworkOperation.connect,
      peerId: offer.authenticatedPeerId,
      send: (_) => incomingGateway.claimIncomingRealtimeOffer(
        realtimeId: offer.realtimeId,
        peerId: session.peerId,
        claimToken: offer.claimToken,
      ),
    );
  }

  @override
  Future<SdkResult<void>> rejectIncomingOffer(
    RealtimeIncomingSessionOffer offer,
  ) async {
    _ensureUsable();
    final gateway = await _ensureGateway();
    if (gateway is! NetworkRealtimeIncomingOfferGateway) {
      return _failure(
        _RealtimeFailureRequest(
          code: NetworkErrorCode.invalidArgument,
          message:
              'Native gateway does not support incoming screen-share offers.',
          operation: NetworkOperation.send,
          target: _RealtimeFailureTarget(peerId: offer.authenticatedPeerId),
        ),
      );
    }
    final incomingGateway = gateway as NetworkRealtimeIncomingOfferGateway;
    return _sendCommand(
      operation: NetworkOperation.send,
      peerId: offer.authenticatedPeerId,
      send: (_) => incomingGateway.rejectIncomingRealtimeOffer(
        realtimeId: offer.realtimeId,
        peerId: offer.authenticatedPeerId,
        claimToken: offer.claimToken,
      ),
    );
  }

  @override
  Future<void> discardIncomingOffer(RealtimeIncomingSessionOffer offer) async {
    _ensureUsable();
    final gateway = await _ensureGateway();
    if (gateway is! NetworkRealtimeIncomingOfferGateway) return;
    final incomingGateway = gateway as NetworkRealtimeIncomingOfferGateway;
    await _sendCommand(
      operation: NetworkOperation.disconnect,
      peerId: offer.authenticatedPeerId,
      send: (_) => incomingGateway.discardIncomingRealtimeOffer(
        realtimeId: offer.realtimeId,
        peerId: offer.authenticatedPeerId,
        claimToken: offer.claimToken,
      ),
    );
  }

  @override
  Future<SdkResult<void>> start({
    required String realtimeId,
    required String peerId,
  }) => _sendCommand(
    operation: NetworkOperation.connect,
    peerId: peerId,
    send: (gateway) => gateway.start(
      realtimeId: realtimeId,
      peerId: peerId,
      screenVideo: screenVideo,
    ),
  );

  @override
  Future<SdkResult<void>> sendApplicationData({
    required String realtimeId,
    required String peerId,
    required int generation,
    required Uint8List payload,
  }) async {
    _ensureUsable();
    final gateway = await _ensureGateway();
    if (gateway is! NetworkRealtimeApplicationGateway) {
      return _failure(
        _RealtimeFailureRequest(
          code: NetworkErrorCode.invalidArgument,
          message: 'Native gateway does not support application data.',
          operation: NetworkOperation.send,
          target: _RealtimeFailureTarget(peerId: peerId),
        ),
      );
    }
    final applicationGateway = gateway as NetworkRealtimeApplicationGateway;
    return _sendCommand(
      operation: NetworkOperation.send,
      peerId: peerId,
      send: (_) => applicationGateway.sendApplicationData(
        realtimeId: realtimeId,
        generation: generation,
        payload: payload,
      ),
    );
  }

  @override
  Future<SdkResult<void>> stop({required String realtimeId}) => _sendCommand(
    operation: NetworkOperation.disconnect,
    send: (gateway) => gateway.stop(realtimeId: realtimeId),
  );

  Future<SdkResult<void>> _sendCommand({
    required NetworkOperation operation,
    required NativeCommandTicket Function(NetworkRealtimeGateway gateway) send,
    String? peerId,
  }) async {
    _ensureUsable();
    if (_pendingCommands.length >= maxPendingCommands) {
      return _realtimePendingCapacityFailure(
        operation: operation,
        peerId: peerId,
      );
    }
    final gateway = await _ensureGateway();
    _ensureUsable();
    if (_pendingCommands.length >= maxPendingCommands) {
      return _realtimePendingCapacityFailure(
        operation: operation,
        peerId: peerId,
      );
    }

    final ticket = send(gateway);
    final queueResult = _mapRealtimeQueueStatus(
      ticket.queueStatus,
      operation: operation,
      peerId: peerId,
    );
    if (queueResult is SdkFailure<void>) return queueResult;

    final pending = _PendingRealtimeCommand(
      operation: operation,
      peerId: peerId,
      completer: Completer<SdkResult<void>>(),
    );
    _pendingCommands[ticket.commandId] = pending;
    pending.timer = Timer(commandResultTimeout, () {
      final current = _pendingCommands.remove(ticket.commandId);
      if (!identical(current, pending) || pending.completer.isCompleted) return;
      pending.completer.complete(
        _failure(
          _RealtimeFailureRequest(
            code: NetworkErrorCode.timeout,
            message: 'Native Realtime command result timed out.',
            operation: operation,
            target: _RealtimeFailureTarget(peerId: peerId),
          ),
        ),
      );
    });
    return pending.completer.future;
  }

  @override
  Future<void> dispose() {
    final existing = _disposeFuture;
    if (existing != null) return existing;
    if (_disposed) return Future<void>.value();
    _disposed = true;
    _cancelPendingCommands();
    final future = _disposeResources();
    _disposeFuture = future;
    return future;
  }

  Future<NetworkRealtimeGateway> _ensureGateway() {
    final current = _gateway;
    if (current != null) return Future<NetworkRealtimeGateway>.value(current);
    final existing = _gatewayFuture;
    if (existing != null) return existing;

    late final Future<NetworkRealtimeGateway> future;
    future = _networkRuntime.openRealtimeGateway().then((gateway) {
      // Configuring the shared runtime may have attached its gateway while
      // this first command awaited readiness. Keep that single subscription.
      if (_disposed) return gateway;
      final current = _gateway;
      if (current != null) return current;
      observeGateway(gateway);
      return gateway;
    });
    _gatewayFuture = future;
    future.then<void>(
      (gateway) {
        if (!identical(_gatewayFuture, future) || _disposed) return;
        _gatewayFuture = null;
      },
      onError: (Object _, StackTrace _) {
        if (identical(_gatewayFuture, future)) _gatewayFuture = null;
      },
    );
    return future;
  }

  Future<void> _disposeResources() async {
    await _nativeSubscription?.cancel();
    _nativeSubscription = null;
    final pendingGateway = _gatewayFuture;
    if (pendingGateway != null) {
      try {
        await pendingGateway;
      } catch (_) {
        // A failed lazy open has no subscription to cancel.
      }
    }
    _gateway = null;
    _gatewayFuture = null;
    await _events.close();
  }

  final Map<String, int> _consentRevisions = <String, int>{};

  int _nextConsentRevision(String realtimeId) {
    final next = (_consentRevisions[realtimeId] ?? 0) + 1;
    _consentRevisions[realtimeId] = next;
    return next;
  }

  void _ensureUsable() {
    if (_disposed) throw const SdkClientDisposedException();
  }

  void _cancelPendingCommands() {
    final pendingCommands = _pendingCommands.values.toList();
    _pendingCommands.clear();
    for (final pending in pendingCommands) {
      pending.timer?.cancel();
      if (!pending.completer.isCompleted) {
        pending.completer.complete(
          _failure(
            _RealtimeFailureRequest(
              code: NetworkErrorCode.cancelled,
              message: 'Realtime backend was disposed.',
              operation: pending.operation,
              target: _RealtimeFailureTarget(peerId: pending.peerId),
            ),
          ),
        );
      }
    }
  }

  static SdkFailure<void> _failure(_RealtimeFailureRequest request) {
    final target = request.target;
    return SdkFailure<void>(
      NetworkError(
        code: request.code,
        message: request.message,
        operation: request.operation,
        peerId: target.peerId,
        retryDisposition: target.retryDisposition,
        retryAfterSeconds: target.retryAfterSeconds,
      ),
    );
  }
}

final class _RealtimeFailureRequest {
  const _RealtimeFailureRequest({
    required this.code,
    required this.message,
    required this.operation,
    this.target = const _RealtimeFailureTarget(),
  });

  final NetworkErrorCode code;
  final String message;
  final NetworkOperation operation;
  final _RealtimeFailureTarget target;
}

final class _RealtimeFailureTarget {
  const _RealtimeFailureTarget({
    this.peerId,
    this.retryDisposition = RetryDisposition.unspecified,
    this.retryAfterSeconds = 0,
  });

  final String? peerId;
  final RetryDisposition retryDisposition;
  final int retryAfterSeconds;
}

final class _PendingRealtimeCommand {
  _PendingRealtimeCommand({
    required this.operation,
    required this.peerId,
    required this.completer,
  });

  final NetworkOperation operation;
  final String? peerId;
  final Completer<SdkResult<void>> completer;
  Timer? timer;
}
