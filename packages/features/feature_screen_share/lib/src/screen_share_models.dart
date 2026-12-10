import 'package:network_sdk/network_sdk.dart';

/// Business lifecycle for one consent operation.
enum ScreenShareOperationState {
  idle,
  outgoingPending,
  incomingPending,
  accepted,
  active,
  rejected,
  cancelled,
  expired,
  failed,
}

/// Whether this device requested the share or receives it.
enum ScreenShareRole { sender, receiver }

/// Pure source metadata exposed to Feature UI.
///
/// The id is an App-issued, route-scoped selection token. It is deliberately
/// not a native window handle or a platform source id.
enum ScreenShareSourceKind { display, window }

final class ScreenShareSourceOption {
  const ScreenShareSourceOption({
    required this.opaqueId,
    required this.kind,
    required this.label,
    required this.width,
    required this.height,
  });

  final String opaqueId;
  final ScreenShareSourceKind kind;
  final String label;
  final int width;
  final int height;
}

/// Platform/media failures observed by the Feature without exposing native
/// error implementation details.
enum ScreenShareMediaEventKind {
  sourceEnded,
  encoderFailed,
  decoderFailed,
  surfaceReleased,
  transportLost,
  stopped,
}

/// Low-frequency opaque media lifecycle event.
final class ScreenShareMediaEvent {
  const ScreenShareMediaEvent({
    required this.operationId,
    required this.realtimeId,
    required this.generation,
    required this.kind,
    this.message,
  });

  final String operationId;
  final String realtimeId;
  final int generation;
  final ScreenShareMediaEventKind kind;
  final String? message;
}

/// Immutable state projection suitable for UI and route diagnostics.
final class ScreenShareOperationSnapshot {
  const ScreenShareOperationSnapshot({
    required this.state,
    required this.role,
    required this.realtimeId,
    required this.generation,
    required this.operationId,
    required this.mediaReady,
    this.expiresAt,
    this.failure,
  });

  const ScreenShareOperationSnapshot.idle({
    required String realtimeId,
    required int generation,
  }) : this(
         state: ScreenShareOperationState.idle,
         role: null,
         realtimeId: realtimeId,
         generation: generation,
         operationId: null,
         mediaReady: false,
       );

  final ScreenShareOperationState state;
  final ScreenShareRole? role;
  final String realtimeId;
  final int generation;
  final String? operationId;
  final bool mediaReady;
  final DateTime? expiresAt;
  final String? failure;

  bool get isTerminal => switch (state) {
    ScreenShareOperationState.rejected ||
    ScreenShareOperationState.cancelled ||
    ScreenShareOperationState.expired ||
    ScreenShareOperationState.failed => true,
    _ => false,
  };
}

/// Operation and peer identity carried by one consent message.
final class ScreenShareConsentIdentity {
  const ScreenShareConsentIdentity({
    required this.operationId,
    required this.realtimeId,
    required this.sharedSessionInstanceId,
    required this.senderPeerId,
  });

  final String operationId;
  final String realtimeId;
  final String sharedSessionInstanceId;
  final String senderPeerId;
}

/// Deadline and decision carried by one consent message.
final class ScreenShareConsentWindow {
  const ScreenShareConsentWindow({
    required this.issuedAt,
    required this.expiresAt,
    required this.decision,
    required this.actionRevision,
  });

  final DateTime issuedAt;
  final DateTime expiresAt;
  final RealtimeConsentDecision decision;
  final int actionRevision;
}

/// Nested consent inputs. Identity and the decision window stay separate.
final class ScreenShareConsentRequest {
  const ScreenShareConsentRequest({
    required this.identity,
    required this.window,
  });

  final ScreenShareConsentIdentity identity;
  final ScreenShareConsentWindow window;
}

/// Creates a wire value with the common screen-share defaults.
RealtimeConsent buildScreenShareConsent(ScreenShareConsentRequest request) {
  final identity = request.identity;
  final window = request.window;
  final limit = window.issuedAt.add(RealtimeConsent.maxLifetime);
  return RealtimeConsent(
    operationId: identity.operationId,
    realtimeId: identity.realtimeId,
    sharedSessionInstanceId: identity.sharedSessionInstanceId,
    issuedAt: window.issuedAt,
    // Replies cannot extend the request deadline or exceed the local wire limit
    // when the requester clock is slightly ahead of the responding device.
    expiresAt:
        window.decision != RealtimeConsentDecision.request &&
            window.expiresAt.isAfter(limit)
        ? limit
        : window.expiresAt,
    decision: window.decision,
    senderPeerId: identity.senderPeerId,
    actionRevision: window.actionRevision,
  );
}

/// A view-space point and the view size it was measured in.
final class AnnotationViewMapping {
  const AnnotationViewMapping({
    required this.dx,
    required this.dy,
    required this.viewWidth,
    required this.viewHeight,
  });

  final double dx;
  final double dy;
  final double viewWidth;
  final double viewHeight;
}
