// Standalone native Win32 display window contract for Windows receive sessions.
import 'package:realtime_media/realtime_media.dart';

/// Event emitted when the user closes the native Windows standalone display
/// window (`WM_CLOSE`).
final class WindowsStandaloneWindowClosedEvent {
  /// Creates a deduplicated close event bound to one active receive session.
  const WindowsStandaloneWindowClosedEvent({
    required this.ownerToken,
    required this.operationId,
    required this.realtimeId,
    required this.generation,
  });

  final String ownerToken;
  final String operationId;
  final String realtimeId;
  final int generation;
}

/// Bounded descriptor for attaching a native standalone display window to an
/// already-attached receive media endpoint.
final class WindowsStandaloneWindowRequest {
  /// Creates a standalone window open request for an active receive endpoint.
  const WindowsStandaloneWindowRequest({
    required this.endpointId,
    required this.identity,
    required this.operationId,
    this.title = 'SSH Mobile - Shared Window',
  });

  final RealtimeMediaEndpointId endpointId;
  final RealtimeMediaEndpointIdentity identity;
  final String operationId;
  final String title;
}

/// Optional platform capability for opening/closing a native Windows display
/// window backed by the single existing receive decoder.
abstract interface class WindowsStandaloneWindowPlatform {
  /// Stream of deduplicated user-initiated `WM_CLOSE` events from native HWNDs.
  Stream<WindowsStandaloneWindowClosedEvent> get standaloneWindowClosed;

  /// Opens or focuses the standalone display window for an active receive owner.
  Future<void> openStandaloneWindow(
    WindowsStandaloneWindowRequest request, {
    RealtimeMediaNativeOwnerToken? ownerToken,
  });

  /// Programmatically closes the standalone display window without firing
  /// [standaloneWindowClosed].
  Future<void> closeStandaloneWindow({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  });
}

/// Optional backend capability exposed by [WindowsRealtimeMediaBackend] to the
/// App Shell for standalone receive-window presentation.
abstract interface class WindowsStandaloneWindowBackend {
  /// Stream of deduplicated user-initiated `WM_CLOSE` events from native HWNDs.
  Stream<WindowsStandaloneWindowClosedEvent> get standaloneWindowClosed;

  /// Opens or focuses the standalone display window for an active receive
  /// endpoint without creating a second endpoint, decoder, or runtime.
  Future<void> openStandaloneWindow(WindowsStandaloneWindowRequest request);

  /// Programmatically closes the standalone display window if open.
  Future<void> closeStandaloneWindow({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  });

  /// Verifies that [ownerToken] matches the currently active native owner for
  /// `[endpointId]` and `[identity]`, rejecting stale HWND close events.
  bool isCurrentOwnerToken({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required String ownerToken,
  });
}
