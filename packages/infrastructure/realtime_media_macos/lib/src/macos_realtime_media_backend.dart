// Composes the App Shell's native endpoint backend with the macOS media owner.
import 'package:realtime_media/realtime_media.dart';

import 'macos_realtime_media_platform.dart';

/// Composes the NetworkRuntime endpoint lease with the macOS media owner.
///
/// Endpoint creation/release remains delegated to [endpointBackend]. macOS owns
/// only ScreenCaptureKit capture and VideoToolbox H.264 send ingress; therefore
/// release first tears down the platform resource, then closes the native owner
/// token, and finally releases the endpoint lease.
final class MacosRealtimeMediaBackend
    implements
        RealtimeMediaBackend,
        RealtimeMediaKeyframeBackend,
        RealtimeMediaAdaptationBackend {
  /// Creates a macOS media backend wrapping [endpointBackend] and [platform].
  MacosRealtimeMediaBackend({
    required this.endpointBackend,
    required this.platform,
  });

  final RealtimeMediaBackend endpointBackend;
  final MacosRealtimeMediaPlatform platform;
  final Map<RealtimeMediaEndpointId, RealtimeMediaNativeOwnerToken> _owners =
      <RealtimeMediaEndpointId, RealtimeMediaNativeOwnerToken>{};
  final Map<RealtimeMediaEndpointId, RealtimeMediaEndpointIdentity>
  _ownerIdentities = <RealtimeMediaEndpointId, RealtimeMediaEndpointIdentity>{};

  /// Lists shareable macOS application windows from the native platform owner.
  Future<List<ScreenCaptureSource>> listCaptureSources() =>
      platform.listCaptureSources();

  /// Opens macOS System Settings to the Screen Recording privacy pane.
  Future<void> openScreenRecordingSettings() =>
      platform.openScreenRecordingSettings();

  /// Starts an endpoint lease and opens its generation-bound native owner token.
  ///
  /// v1 is unidirectional Mac -> Windows send-only, so receive identities are
  /// rejected fail-closed before touching [endpointBackend]. Reclaims the
  /// endpoint lease immediately if native owner registration fails.
  @override
  Future<RealtimeMediaEndpointId> start(
    RealtimeMediaEndpointIdentity identity,
  ) async {
    if (identity.direction != RealtimeMediaDirection.send) {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.directionMismatch,
        'macOS v1 supports send-only window sharing.',
      );
    }
    final endpointId = await endpointBackend.start(identity);
    final ownerBackend = endpointBackend is RealtimeMediaNativeOwnerBackend
        ? endpointBackend as RealtimeMediaNativeOwnerBackend
        : null;
    if (ownerBackend == null) {
      try {
        await endpointBackend.release(
          endpointId: endpointId,
          identity: identity,
        );
      } catch (_) {
        // The missing native-owner capability error is the primary result.
      }
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.backendFailure,
        'macOS media requires the native owner capability.',
      );
    }
    try {
      final token = await ownerBackend.openNativeOwner(
        endpointId: endpointId,
        identity: identity,
      );
      if (_owners.containsKey(endpointId)) {
        await ownerBackend.closeNativeOwner(token: token, identity: identity);
        throw const RealtimeMediaException(
          RealtimeMediaErrorCode.duplicateEndpoint,
          'macOS media already owns this endpoint ID.',
        );
      }
      _owners[endpointId] = token;
      _ownerIdentities[endpointId] = identity;
      return endpointId;
    } catch (_) {
      await endpointBackend.release(endpointId: endpointId, identity: identity);
      rethrow;
    }
  }

  /// Starts single-window capture on macOS for an active send endpoint.
  @override
  Future<void> attachCaptureSource({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required ScreenCaptureSource source,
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
    await platform.startCapture(
      endpointId: endpointId,
      identity: identity,
      source: source,
      ownerToken: _ownerFor(endpointId, identity),
    );
  }

  /// Delegates remote video surface attach to [platform] (fails closed in v1).
  @override
  Future<RemoteVideoSurface> attachRemoteVideoSurface({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) => platform.attachRemoteVideoSurface(
    endpointId: endpointId,
    identity: identity,
    ownerToken: _ownerFor(endpointId, identity),
  );

  /// Detaches platform capture before detaching the underlying endpoint lease.
  @override
  Future<void> detach({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) async {
    final token = _ownerFor(endpointId, identity);
    await platform.detach(
      endpointId: endpointId,
      identity: identity,
      ownerToken: token,
    );
    await endpointBackend.detach(endpointId: endpointId, identity: identity);
  }

  /// Releases platform capture, closes the native owner, and releases the lease.
  ///
  /// Retains the owner mapping until endpoint cleanup succeeds so retries pass
  /// the same generation-bound token.
  @override
  Future<void> release({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) async {
    final token = _owners[endpointId];
    if (token == null) {
      await endpointBackend.release(endpointId: endpointId, identity: identity);
      return;
    }
    final ownerIdentity = _ownerIdentities[endpointId];
    if (ownerIdentity == null || !ownerIdentity.matches(identity)) {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.staleEndpoint,
        'The macOS media endpoint belongs to another generation.',
      );
    }
    await platform.release(
      endpointId: endpointId,
      identity: identity,
      ownerToken: token,
    );
    final ownerBackend = endpointBackend is RealtimeMediaNativeOwnerBackend
        ? endpointBackend as RealtimeMediaNativeOwnerBackend
        : null;
    if (ownerBackend != null) {
      await ownerBackend.closeNativeOwner(token: token, identity: identity);
    }
    await endpointBackend.release(endpointId: endpointId, identity: identity);
    _owners.remove(endpointId);
    _ownerIdentities.remove(endpointId);
  }

  /// Reads bounded payload-free statistics for an active endpoint.
  @override
  Future<RealtimeMediaStats> readStats({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) => platform.readStats(
    endpointId: endpointId,
    identity: identity,
    ownerToken: _ownerFor(endpointId, identity),
  );

  /// Requests an IDR keyframe for an active send endpoint.
  @override
  Future<void> requestKeyframe({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) => platform.requestKeyframe(
    endpointId: endpointId,
    identity: identity,
    ownerToken: _ownerFor(endpointId, identity),
  );

  /// Delegates decoder reset to [platform] (fails closed in v1 send-only mode).
  @override
  Future<void> resetDecoder({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) => platform.resetDecoder(
    endpointId: endpointId,
    identity: identity,
    ownerToken: _ownerFor(endpointId, identity),
  );

  /// Applies a bounded bitrate/framerate adaptation target for a send endpoint.
  @override
  Future<void> applyAdaptation({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required RealtimeMediaAdaptationDecision decision,
  }) => platform.applyAdaptation(
    endpointId: endpointId,
    identity: identity,
    decision: decision,
    ownerToken: _ownerFor(endpointId, identity),
  );

  /// Resolves and validates the active native owner token for [endpointId].
  RealtimeMediaNativeOwnerToken _ownerFor(
    RealtimeMediaEndpointId endpointId,
    RealtimeMediaEndpointIdentity identity,
  ) {
    final token = _owners[endpointId];
    final ownerIdentity = _ownerIdentities[endpointId];
    if (token == null || ownerIdentity == null) {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.staleEndpoint,
        'The macOS media endpoint has no active native owner.',
      );
    }
    if (!ownerIdentity.matches(identity)) {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.staleEndpoint,
        'The macOS media endpoint belongs to another generation.',
      );
    }
    return token;
  }
}
