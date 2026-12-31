// Regression tests for normal vs standalone watch mode and stale owner token
// rejection on Windows standalone window close events.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:network_sdk/network_sdk.dart';
import 'package:realtime_media/realtime_media.dart';
import 'package:realtime_media_windows/realtime_media_windows.dart';
import 'package:ssh_mobile/app/realtime_media_feature_adapters.dart';
import 'package:ssh_mobile/app/screen_share_media_coordinator.dart';

/// Verifies normal-watch default, explicit standalone opt-in + failure
/// fallback, and owner-token validation against stale HWND close events.
void main() {
  test(
    'normal receive keeps standalone window closed by default, supports explicit opt-in, and rejects stale ownerToken',
    () async {
      final platform = _FakeStandalonePlatform();
      final endpointBackend = _FakeOwnerEndpointBackend();
      final backend = WindowsRealtimeMediaBackend(
        endpointBackend: endpointBackend,
        platform: platform,
      );
      final session = _FakeRealtimeSession(
        token: const RealtimeSessionToken(
          realtimeId: 'rt-win-1',
          peerId: 'peer-mac',
          generation: 5,
        ),
      );
      final coordinator = AppScreenShareMediaCoordinator(
        session: session,
        resources: AppRealtimeMediaResources(
          backend: backend,
          sessionFactory: AppRealtimeMediaSessionFactory(backend: backend),
        ),
        capabilities: appScreenSharePlatformCapabilitiesFor(backend),
      );
      addTearDown(coordinator.dispose);

      await coordinator.prepare(capture: false);
      await coordinator.port.startViewer(
        operationId: 'op-1',
        realtimeId: 'rt-win-1',
        generation: 5,
      );

      // Default is Normal Watch: standalone HWND is NOT auto-opened.
      expect(coordinator.standaloneWindowOpen.value, isFalse);
      expect(platform.openCalls, 0);

      // If standalone open fails, safely fall back to normal in-page playback.
      platform.failNextOpen = true;
      final failedOpen = await coordinator.openStandaloneWindow();
      expect(failedOpen, isFalse);
      expect(coordinator.standaloneWindowOpen.value, isFalse);

      // Explicit opt-in succeeds and binds to the active owner token ('701').
      final opened = await coordinator.openStandaloneWindow();
      expect(opened, isTrue);
      expect(coordinator.standaloneWindowOpen.value, isTrue);
      expect(platform.openCalls, 2);

      // Stale ownerToken with identical (operationId, realtimeId, generation)
      // MUST be rejected so an old HWND cannot stop a restarted endpoint.
      expect(
        coordinator.matchesActiveStandaloneWindow(
          const WindowsStandaloneWindowClosedEvent(
            ownerToken: '699',
            operationId: 'op-1',
            realtimeId: 'rt-win-1',
            generation: 5,
          ),
        ),
        isFalse,
      );

      // Current active ownerToken matches.
      expect(
        coordinator.matchesActiveStandaloneWindow(
          const WindowsStandaloneWindowClosedEvent(
            ownerToken: '701',
            operationId: 'op-1',
            realtimeId: 'rt-win-1',
            generation: 5,
          ),
        ),
        isTrue,
      );
    },
  );
}

final class _FakeOwnerEndpointBackend
    implements RealtimeMediaBackend, RealtimeMediaNativeOwnerBackend {
  /// Returns a synthetic endpoint ID.
  @override
  Future<RealtimeMediaEndpointId> start(
    RealtimeMediaEndpointIdentity identity,
  ) async => RealtimeMediaEndpointId('21');

  /// Returns owner token '701'.
  @override
  Future<RealtimeMediaNativeOwnerToken> openNativeOwner({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) async => RealtimeMediaNativeOwnerToken('701');

  /// No-op close owner.
  @override
  Future<void> closeNativeOwner({
    required RealtimeMediaNativeOwnerToken token,
    required RealtimeMediaEndpointIdentity identity,
  }) async {}

  /// No-op capture attach.
  @override
  Future<void> attachCaptureSource({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required ScreenCaptureSource source,
  }) async {}

  /// Unused remote surface attach.
  @override
  Future<RemoteVideoSurface> attachRemoteVideoSurface({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) => throw UnimplementedError();

  /// No-op detach.
  @override
  Future<void> detach({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) async {}

  /// No-op release.
  @override
  Future<void> release({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) async {}

  /// Returns default stats.
  @override
  Future<RealtimeMediaStats> readStats({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) async => RealtimeMediaStats();
}

final class _FakeStandalonePlatform
    implements WindowsRealtimeMediaPlatform, WindowsStandaloneWindowPlatform {
  final StreamController<WindowsStandaloneWindowClosedEvent> _closed =
      StreamController<WindowsStandaloneWindowClosedEvent>.broadcast();
  int openCalls = 0;
  bool failNextOpen = false;

  /// Exposes fake close events stream.
  @override
  Stream<WindowsStandaloneWindowClosedEvent> get standaloneWindowClosed =>
      _closed.stream;

  /// Records standalone window open or simulates failure.
  @override
  Future<void> openStandaloneWindow(
    WindowsStandaloneWindowRequest request, {
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {
    openCalls += 1;
    if (failNextOpen) {
      failNextOpen = false;
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.backendFailure,
        'simulated HWND failure',
      );
    }
  }

  /// No-op standalone close.
  @override
  Future<void> closeStandaloneWindow({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {}

  /// Returns empty source list.
  @override
  Future<List<ScreenCaptureSource>> listCaptureSources() async =>
      const <ScreenCaptureSource>[];

  /// No-op start capture.
  @override
  Future<void> startCapture({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required ScreenCaptureSource source,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {}

  /// Returns a synthetic remote video surface.
  @override
  Future<RemoteVideoSurface> attachRemoteVideoSurface({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async => RemoteVideoSurface(
    id: RemoteVideoSurfaceId('1'),
    endpointId: endpointId,
    identity: identity,
  );

  /// No-op detach.
  @override
  Future<void> detach({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {}

  /// No-op release.
  @override
  Future<void> release({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {}

  /// Returns default stats.
  @override
  Future<RealtimeMediaStats> readStats({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async => RealtimeMediaStats();

  /// No-op keyframe request.
  @override
  Future<void> requestKeyframe({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {}

  /// No-op decoder reset.
  @override
  Future<void> resetDecoder({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {}

  /// No-op adaptation.
  @override
  Future<void> applyAdaptation({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required RealtimeMediaAdaptationDecision decision,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {}
}

final class _FakeRealtimeSession implements RealtimeSession {
  _FakeRealtimeSession({required this.token});

  final RealtimeSessionToken token;

  /// Returns peer ID.
  @override
  String get peerId => token.peerId;

  /// Returns realtime ID.
  @override
  String get realtimeId => token.realtimeId;

  /// Returns generation.
  @override
  int? get generation => token.generation;

  /// Returns media token.
  @override
  RealtimeSessionToken? get mediaToken => token;

  /// Returns shared session instance ID.
  @override
  String? get sharedSessionInstanceId => 'inst-1';

  /// Returns connected state.
  @override
  RealtimeSessionState get state => RealtimeSessionState.connected;

  /// Fails fast on any unexpected member in this focused coordinator test.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
