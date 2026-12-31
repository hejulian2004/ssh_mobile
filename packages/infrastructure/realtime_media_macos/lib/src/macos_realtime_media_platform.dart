// Defines the macOS platform channel boundary for realtime screen media.
import 'package:realtime_media/realtime_media.dart';

/// macOS owner for single-window ScreenCaptureKit capture and VideoToolbox
/// H.264 encoding.
///
/// Only bounded lifecycle metadata crosses this boundary. Encoded/decoded
/// media, native pointers, and pixel buffers are deliberately absent from every
/// method signature.
abstract interface class MacosRealtimeMediaPlatform {
  /// Lists currently shareable macOS application windows as opaque tokens.
  ///
  /// Fails closed with [RealtimeMediaErrorCode.permissionDenied] if screen
  /// recording access is not granted.
  Future<List<ScreenCaptureSource>> listCaptureSources();

  /// Opens macOS System Settings to the Screen Recording privacy pane.
  Future<void> openScreenRecordingSettings();

  /// Starts native single-window capture and H.264 ingress for [ownerToken].
  ///
  /// Rejects non-window sources or stale catalog tokens without defaulting to
  /// another window.
  Future<void> startCapture({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required ScreenCaptureSource source,
    RealtimeMediaNativeOwnerToken? ownerToken,
  });

  /// Attaches a remote video surface for receive endpoints.
  ///
  /// In v1 (unidirectional Mac -> Windows watch-only), macOS receive fails
  /// closed with [RealtimeMediaErrorCode.decoderUnavailable].
  Future<RemoteVideoSurface> attachRemoteVideoSurface({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  });

  /// Stops active platform capture and native owner production for [ownerToken].
  Future<void> detach({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  });

  /// Stops platform capture and closes the native owner for [ownerToken].
  Future<void> release({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  });

  /// Reads one low-frequency, payload-free statistics snapshot for [ownerToken].
  Future<RealtimeMediaStats> readStats({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  });

  /// Requests an immediate IDR keyframe through the generation-bound owner.
  Future<void> requestKeyframe({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  });

  /// Resets the native decoder for receive endpoints.
  ///
  /// In v1 send-only mode, fails closed with
  /// [RealtimeMediaErrorCode.directionMismatch] or
  /// [RealtimeMediaErrorCode.decoderUnavailable].
  Future<void> resetDecoder({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  });

  /// Applies one bounded sender bitrate/framerate target to the native owner.
  ///
  /// Resolution changes are rejected with
  /// [RealtimeMediaErrorCode.recreateRequired].
  Future<void> applyAdaptation({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required RealtimeMediaAdaptationDecision decision,
    RealtimeMediaNativeOwnerToken? ownerToken,
  });
}
