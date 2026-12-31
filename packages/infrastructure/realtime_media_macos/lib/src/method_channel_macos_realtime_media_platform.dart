// MethodChannel implementation of [MacosRealtimeMediaPlatform].
import 'package:flutter/services.dart';
import 'package:realtime_media/realtime_media.dart';

import 'macos_realtime_media_platform.dart';

/// macOS method-channel adapter for the native ScreenCaptureKit/VideoToolbox
/// platform owner.
///
/// The method channel carries only bounded identifiers, lifecycle state, and
/// payload-free statistics. Raw or encoded frames never cross Dart.
final class MethodChannelMacosRealtimeMediaPlatform
    implements MacosRealtimeMediaPlatform {
  /// Creates a method-channel adapter bound to [_channel].
  const MethodChannelMacosRealtimeMediaPlatform({
    this._channel = const MethodChannel(_channelName),
  });

  static const _channelName = 'ssh_mobile/realtime_media/macos';

  final MethodChannel _channel;

  /// Enumerates shareable macOS application windows via `listSources`.
  @override
  Future<List<ScreenCaptureSource>> listCaptureSources() async {
    final result = await _invoke<List<Object?>>('listSources');
    return result
        .map(_decodeSource)
        .whereType<ScreenCaptureSource>()
        .toList(growable: false);
  }

  /// Opens macOS System Settings to the Screen Recording privacy pane.
  @override
  Future<void> openScreenRecordingSettings() =>
      _invoke<void>('openScreenRecordingSettings');

  /// Starts native single-window capture for [source] bound to [ownerToken].
  @override
  Future<void> startCapture({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required ScreenCaptureSource source,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {
    if (identity.direction != RealtimeMediaDirection.send) {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.directionMismatch,
        'macOS capture requires a send media endpoint.',
      );
    }
    if (source.kind != ScreenCaptureSourceKind.window) {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.invalidArgument,
        'macOS v1 supports single-window capture sources only.',
      );
    }
    final validToken = _requireOwnerToken(ownerToken);
    await _invoke<void>('startCapture', <String, Object?>{
      'endpoint_id': endpointId.value,
      'realtime_id': identity.realtimeId,
      'peer_id': identity.peerId,
      'generation': identity.generation,
      'direction': identity.direction.name,
      'codec_mode': identity.codecMode.name,
      'source_id': source.id.value,
      'source_kind': source.kind.name,
      'owner_token': validToken,
    });
  }

  /// Invokes `attachRemoteVideoSurface` (fails closed in v1 send-only mode).
  @override
  Future<RemoteVideoSurface> attachRemoteVideoSurface({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {
    final result = await _invoke<Map<Object?, Object?>>(
      'attachRemoteVideoSurface',
      _identityArguments(endpointId, identity, ownerToken),
    );
    final surfaceId = result['surface_id'];
    if (surfaceId is! String || surfaceId.trim().isEmpty) {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.backendFailure,
        'macOS renderer returned no opaque surface ID.',
      );
    }
    try {
      return RemoteVideoSurface(
        id: RemoteVideoSurfaceId(surfaceId),
        endpointId: endpointId,
        identity: identity,
      );
    } on ArgumentError {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.backendFailure,
        'macOS renderer returned an invalid opaque surface ID.',
      );
    }
  }

  /// Stops capture and native owner production via `detach`.
  @override
  Future<void> detach({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) => _invoke<void>(
    'detach',
    _identityArguments(endpointId, identity, ownerToken),
  );

  /// Stops capture and closes native owner state via `release`.
  @override
  Future<void> release({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) => _invoke<void>(
    'release',
    _identityArguments(
      endpointId,
      identity,
      ownerToken,
      requireOwnerToken: false,
    ),
  );

  /// Reads bounded payload-free statistics via `readStats`.
  @override
  Future<RealtimeMediaStats> readStats({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {
    final result = await _invoke<Map<Object?, Object?>>(
      'readStats',
      _identityArguments(endpointId, identity, ownerToken),
    );
    try {
      return RealtimeMediaStats(
        width: _nonNegativeInt(result['width']),
        height: _nonNegativeInt(result['height']),
        framesCaptured: _nonNegativeInt(result['frames_captured']),
        framesSent: _nonNegativeInt(result['frames_sent']),
        framesDropped: _nonNegativeInt(result['frames_dropped']),
        framesDecoded: _nonNegativeInt(result['frames_decoded']),
        framesRendered: _nonNegativeInt(result['frames_rendered']),
        packetsSent: _nonNegativeInt(result['packets_sent']),
        packetsReceived: _nonNegativeInt(result['packets_received']),
        packetsLost: _nonNegativeInt(result['packets_lost']),
        framesRecovered: _nonNegativeInt(result['frames_recovered']),
        keyframeRequests: _nonNegativeInt(result['keyframe_requests']),
        jitterMs: _nonNegativeInt(result['jitter_ms']),
        rttMs: _nonNegativeInt(result['rtt_ms']),
        queueDepth: _boundedQueueDepth(result['queue_depth']),
        queueCapacity: _queueCapacity(result['queue_capacity']),
      );
    } on RealtimeMediaException {
      rethrow;
    } on Object {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.backendFailure,
        'macOS media statistics violated the fixed ABI contract.',
      );
    }
  }

  /// Requests an immediate IDR keyframe via `requestKeyframe`.
  @override
  Future<void> requestKeyframe({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) => _invoke<void>(
    'requestKeyframe',
    _identityArguments(endpointId, identity, ownerToken),
  );

  /// Invokes `resetDecoder` (fails closed in v1 send-only mode).
  @override
  Future<void> resetDecoder({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) => _invoke<void>(
    'resetDecoder',
    _identityArguments(endpointId, identity, ownerToken),
  );

  /// Applies a bounded adaptation decision via `applyAdaptation`.
  @override
  Future<void> applyAdaptation({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required RealtimeMediaAdaptationDecision decision,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) => _invoke<void>(
    'applyAdaptation',
    _identityArguments(endpointId, identity, ownerToken)
      ..addAll(<String, Object?>{
        'bitrate_kbps': decision.bitrateKbps,
        'framerate': decision.framerate,
        'width': decision.width,
        'height': decision.height,
        'reason': decision.reason.name,
      }),
  );

  /// Serializes endpoint identity and native owner token into channel args.
  Map<String, Object?> _identityArguments(
    RealtimeMediaEndpointId endpointId,
    RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken, {
    bool requireOwnerToken = true,
  }) => <String, Object?>{
    'endpoint_id': endpointId.value,
    'realtime_id': identity.realtimeId,
    'peer_id': identity.peerId,
    'generation': identity.generation,
    'direction': identity.direction.name,
    'codec_mode': identity.codecMode.name,
    'owner_token': requireOwnerToken
        ? _requireOwnerToken(ownerToken)
        : _optionalOwnerToken(ownerToken),
  };

  /// Validates that a required native owner token is a positive decimal ID.
  static String _requireOwnerToken(RealtimeMediaNativeOwnerToken? token) {
    final parsed = _optionalOwnerToken(token);
    if (parsed == null) {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.invalidArgument,
        'A valid native owner token is required.',
      );
    }
    return parsed;
  }

  /// Validates an optional native owner token, returning null if absent.
  static String? _optionalOwnerToken(RealtimeMediaNativeOwnerToken? token) {
    if (token == null) return null;
    final trimmed = token.value.trim();
    final numeric = int.tryParse(trimmed);
    if (numeric == null || numeric <= 0) return null;
    return trimmed;
  }

  /// Invokes a platform channel method and translates failures into typed codes.
  Future<T> _invoke<T>(String method, [Object? arguments]) async {
    try {
      final value = await _channel.invokeMethod<T>(method, arguments);
      return value as T;
    } on PlatformException catch (error) {
      throw RealtimeMediaException(
        _mapPlatformError(error.code),
        _sanitizeErrorMessage(error.message),
      );
    } on MissingPluginException {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.backendFailure,
        'macOS realtime media plugin is unavailable.',
      );
    } on TypeError {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.backendFailure,
        'macOS realtime media plugin returned an invalid response.',
      );
    }
  }

  /// Sanitizes native error text into a bounded single-line diagnostic string.
  static String _sanitizeErrorMessage(String? raw) {
    if (raw == null) return 'macOS realtime media operation failed.';
    final compact = raw.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
    if (compact.isEmpty) return 'macOS realtime media operation failed.';
    return compact.length <= 160 ? compact : '${compact.substring(0, 157)}...';
  }

  /// Decodes one bounded capture source map returned by `listSources`.
  ///
  /// v1 accepts only `window` sources; unknown kinds or malformed entries are
  /// discarded defensively.
  static ScreenCaptureSource? _decodeSource(Object? value) {
    if (value is! Map<Object?, Object?>) return null;
    final id = value['id'];
    final kind = value['kind'];
    if (id is! String || kind is! String) return null;
    if (kind != 'window') return null;
    try {
      return ScreenCaptureSource(
        id: ScreenCaptureSourceId(id),
        kind: ScreenCaptureSourceKind.window,
        label: _boundedLabel(value['label']),
        width: _positiveInt(value['width']),
        height: _positiveInt(value['height']),
      );
    } on ArgumentError {
      return null;
    }
  }

  /// Extracts a non-negative finite integer or defaults to 0.
  static int _nonNegativeInt(Object? value) {
    if (value is! num || !value.isFinite || value < 0) return 0;
    return value.toInt();
  }

  /// Validates that native queue depth stays within the fixed 3-frame bound.
  static int _boundedQueueDepth(Object? value) {
    if (value == null) return 0;
    final depth = _nonNegativeInt(value);
    if (depth > 3) {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.backendFailure,
        'macOS media queue exceeded the fixed three-frame bound.',
      );
    }
    return depth;
  }

  /// Validates that native queue capacity matches the fixed 3-frame ABI.
  static int _queueCapacity(Object? value) {
    if (value == null) return 3;
    if (_nonNegativeInt(value) != 3) {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.backendFailure,
        'macOS media queue capacity violated the fixed three-frame bound.',
      );
    }
    return 3;
  }

  /// Extracts a bounded positive dimension in `(0, 16384]`.
  static int? _positiveInt(Object? value) {
    final result = _nonNegativeInt(value);
    return result > 0 && result <= 16_384 ? result : null;
  }

  /// Extracts a trimmed, length-bounded display label.
  static String? _boundedLabel(Object? value) {
    if (value is! String) return null;
    final label = value.trim();
    return label.isEmpty || label.length > 128 ? null : label;
  }

  /// Maps platform channel error codes to [RealtimeMediaErrorCode].
  static RealtimeMediaErrorCode _mapPlatformError(String code) =>
      switch (code) {
        'permission_denied' => RealtimeMediaErrorCode.permissionDenied,
        'capture_source_ended' => RealtimeMediaErrorCode.captureSourceEnded,
        'encoder_unavailable' => RealtimeMediaErrorCode.encoderUnavailable,
        'encoder_failed' => RealtimeMediaErrorCode.encoderFailed,
        'recreate_required' => RealtimeMediaErrorCode.recreateRequired,
        'cleanup_deferred' => RealtimeMediaErrorCode.cleanupDeferred,
        'decoder_unavailable' => RealtimeMediaErrorCode.decoderUnavailable,
        'decoder_failed' => RealtimeMediaErrorCode.decoderFailed,
        'unsupported_codec' => RealtimeMediaErrorCode.unsupportedCodec,
        'stale_generation' => RealtimeMediaErrorCode.staleGeneration,
        'stale_endpoint' => RealtimeMediaErrorCode.staleEndpoint,
        'direction_mismatch' => RealtimeMediaErrorCode.directionMismatch,
        'duplicate_endpoint' => RealtimeMediaErrorCode.duplicateEndpoint,
        'driver_unavailable' => RealtimeMediaErrorCode.driverUnavailable,
        'peer_mismatch' => RealtimeMediaErrorCode.peerMismatch,
        'frame_rejected' => RealtimeMediaErrorCode.frameRejected,
        'invalid_argument' => RealtimeMediaErrorCode.invalidArgument,
        'session_released' => RealtimeMediaErrorCode.sessionReleased,
        _ => RealtimeMediaErrorCode.backendFailure,
      };
}
