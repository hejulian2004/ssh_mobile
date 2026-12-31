// Unit tests for macOS v1 unidirectional screen-share App Shell adapters.
import 'package:app_core/app_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_sdk/network_sdk.dart';
import 'package:realtime_media/realtime_media.dart';
import 'package:realtime_media_macos/realtime_media_macos.dart';
import 'package:ssh_mobile/app/realtime_media_feature_adapters.dart';
import 'package:ssh_mobile/app/screen_share_outgoing_adapter.dart';

/// Verifies macOS v1 send-only gating and capability wiring in App Shell.
void main() {
  test(
    'macOS v1 allows outgoing share to trusted online peer but blocks incoming receive',
    () {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final backend = MacosRealtimeMediaBackend(
        endpointBackend: _StubEndpointBackend(),
        platform: _StubMacosPlatform(),
      );
      final coordinator = ScreenShareEntryCoordinator.withDependencies(
        navigatorKey: GlobalKey<NavigatorState>(),
        dependencies: (
          localPeerId: () => 'peer-mac',
          peerState: (peerId) => switch (peerId) {
            'peer-win-online' => (trusted: true, online: true),
            'peer-win-offline' => (trusted: true, online: false),
            _ => (trusted: false, online: true),
          },
          preparePeer: (_) => null,
          client: _NoopRealtimeClient(),
          resources: AppRealtimeMediaResources(
            backend: backend,
            sessionFactory: AppRealtimeMediaSessionFactory(backend: backend),
          ),
          logger: _NoopLogger(),
        ),
      );
      addTearDown(coordinator.close);

      expect(coordinator.canShareWith('peer-win-online'), isTrue);
      expect(coordinator.canShareWith('peer-win-offline'), isFalse);
      expect(coordinator.canShareWith('peer-untrusted'), isFalse);
      expect(coordinator.canShareWith('peer-mac'), isFalse);

      // v1 is unidirectional Mac -> Windows watch-only: macOS never receives.
      expect(coordinator.canReceiveScreenShareFrom('peer-win-online'), isFalse);
      expect(
        coordinator.canReceiveScreenShareFrom('peer-win-offline'),
        isFalse,
      );
    },
  );

  test(
    'appScreenSharePlatformCapabilitiesFor wires MacosRealtimeMediaBackend',
    () async {
      final platform = _StubMacosPlatform();
      final backend = MacosRealtimeMediaBackend(
        endpointBackend: _StubEndpointBackend(),
        platform: platform,
      );

      final capabilities = appScreenSharePlatformCapabilitiesFor(backend);
      final prep = await capabilities.prepareCapture(() => true);
      expect(prep, AppScreenSharePreparationResult.acquired);

      final sources = await capabilities.listCaptureSources();
      expect(sources, hasLength(1));
      expect(sources.single.kind, ScreenCaptureSourceKind.window);
      expect(sources.single.id.value, 'win:1:77');
    },
  );
}

final class _StubEndpointBackend
    implements RealtimeMediaBackend, RealtimeMediaNativeOwnerBackend {
  /// Returns a synthetic endpoint ID.
  @override
  Future<RealtimeMediaEndpointId> start(
    RealtimeMediaEndpointIdentity identity,
  ) async => RealtimeMediaEndpointId('1');

  /// Returns a synthetic native owner token.
  @override
  Future<RealtimeMediaNativeOwnerToken> openNativeOwner({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) async => RealtimeMediaNativeOwnerToken('1');

  /// No-op native owner close.
  @override
  Future<void> closeNativeOwner({
    required RealtimeMediaNativeOwnerToken token,
    required RealtimeMediaEndpointIdentity identity,
  }) async {}

  /// No-op capture source attach.
  @override
  Future<void> attachCaptureSource({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required ScreenCaptureSource source,
  }) async {}

  /// Unused remote video surface attach.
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

  /// Returns empty default stats.
  @override
  Future<RealtimeMediaStats> readStats({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) async => RealtimeMediaStats();
}

final class _StubMacosPlatform implements MacosRealtimeMediaPlatform {
  /// Returns one synthetic macOS window capture source.
  @override
  Future<List<ScreenCaptureSource>> listCaptureSources() async =>
      <ScreenCaptureSource>[
        ScreenCaptureSource(
          id: ScreenCaptureSourceId('win:1:77'),
          kind: ScreenCaptureSourceKind.window,
          label: 'Code - main.dart',
          width: 1920,
          height: 1080,
        ),
      ];

  /// No-op Screen Recording settings launcher.
  @override
  Future<void> openScreenRecordingSettings() async {}

  /// No-op capture start.
  @override
  Future<void> startCapture({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required ScreenCaptureSource source,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {}

  /// Unused remote video surface attach.
  @override
  Future<RemoteVideoSurface> attachRemoteVideoSurface({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) => throw UnimplementedError();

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

  /// Returns empty default stats.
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

final class _NoopRealtimeClient implements RealtimeClient {
  /// Exposes an empty incoming offers stream.
  @override
  Stream<RealtimeIncomingSessionOffer> get incomingOffers =>
      const Stream<RealtimeIncomingSessionOffer>.empty();

  /// Unused session creation.
  @override
  RealtimeSession createSession({
    required String realtimeId,
    required String peerId,
  }) => throw UnimplementedError();

  /// Unused incoming offer claim.
  @override
  Future<SdkResult<RealtimeSession>> claimIncomingSession(
    RealtimeIncomingSessionOffer offer,
  ) => throw UnimplementedError();

  /// No-op incoming offer discard.
  @override
  Future<void> discardIncomingOffer(RealtimeIncomingSessionOffer offer) async {}

  /// No-op incoming offer reject.
  @override
  Future<SdkResult<void>> rejectIncomingOffer(
    RealtimeIncomingSessionOffer offer,
  ) async => const SdkSuccess<void>(null);

  /// No-op session release.
  @override
  Future<void> releaseSession(RealtimeSession session) async {}

  /// No-op dispose.
  @override
  Future<void> dispose() async {}
}

final class _NoopLogger implements AppLogger {
  /// Drops log records in unit tests.
  @override
  void log(LogRecord record) {}

  /// Returns this no-op logger for any child scope.
  @override
  AppLogger scope(String name) => this;
}
