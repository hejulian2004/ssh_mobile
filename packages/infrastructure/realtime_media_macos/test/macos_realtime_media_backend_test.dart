// Unit tests for [MacosRealtimeMediaBackend] owner lifecycle and fail-closed checks.
import 'package:flutter_test/flutter_test.dart';
import 'package:realtime_media/realtime_media.dart';
import 'package:realtime_media_macos/realtime_media_macos.dart';

/// Runs lifecycle, stale-generation, rollback, and retry tests for macOS media.
void main() {
  final sendIdentity = RealtimeMediaEndpointIdentity(
    realtimeId: 'rt-mac-1',
    peerId: 'peer-win-1',
    generation: 3,
    direction: RealtimeMediaDirection.send,
  );
  final staleIdentity = RealtimeMediaEndpointIdentity(
    realtimeId: 'rt-mac-1',
    peerId: 'peer-win-1',
    generation: 2,
    direction: RealtimeMediaDirection.send,
  );
  final source = ScreenCaptureSource(
    id: ScreenCaptureSourceId('win:1:42'),
    kind: ScreenCaptureSourceKind.window,
    label: 'Synthetic Window',
    width: 1920,
    height: 1080,
  );

  test(
    'start opens native owner, attaches capture, and releases in order',
    () async {
      final log = <String>[];
      final endpoint = _FakeEndpointBackend(log: log);
      final platform = _FakeMacosPlatform(log: log);
      final backend = MacosRealtimeMediaBackend(
        endpointBackend: endpoint,
        platform: platform,
      );

      final sources = await backend.listCaptureSources();
      expect(sources, hasLength(1));

      final endpointId = await backend.start(sendIdentity);
      await backend.attachCaptureSource(
        endpointId: endpointId,
        identity: sendIdentity,
        source: source,
      );
      await backend.requestKeyframe(
        endpointId: endpointId,
        identity: sendIdentity,
      );
      await backend.applyAdaptation(
        endpointId: endpointId,
        identity: sendIdentity,
        decision: const RealtimeMediaAdaptationDecision(
          bitrateKbps: 4000,
          framerate: 30,
          width: 1920,
          height: 1080,
          reason: RealtimeMediaAdaptationReason.congestion,
        ),
      );
      final stats = await backend.readStats(
        endpointId: endpointId,
        identity: sendIdentity,
      );
      expect(stats.queueCapacity, 3);

      await backend.detach(endpointId: endpointId, identity: sendIdentity);
      await backend.release(endpointId: endpointId, identity: sendIdentity);

      expect(log, <String>[
        'platform.listCaptureSources',
        'endpoint.start',
        'owner.open',
        'platform.startCapture:101',
        'platform.requestKeyframe:101',
        'platform.applyAdaptation:101',
        'platform.readStats:101',
        'platform.detach:101',
        'endpoint.detach',
        'platform.release:101',
        'owner.close:101',
        'endpoint.release',
      ]);
    },
  );

  test(
    'rejects stale generation identity on attach, stats, and release',
    () async {
      final log = <String>[];
      final backend = MacosRealtimeMediaBackend(
        endpointBackend: _FakeEndpointBackend(log: log),
        platform: _FakeMacosPlatform(log: log),
      );
      final endpointId = await backend.start(sendIdentity);

      await expectLater(
        () => backend.attachCaptureSource(
          endpointId: endpointId,
          identity: staleIdentity,
          source: source,
        ),
        throwsA(
          isA<RealtimeMediaException>().having(
            (e) => e.code,
            'code',
            RealtimeMediaErrorCode.staleEndpoint,
          ),
        ),
      );
      await expectLater(
        () =>
            backend.readStats(endpointId: endpointId, identity: staleIdentity),
        throwsA(
          isA<RealtimeMediaException>().having(
            (e) => e.code,
            'code',
            RealtimeMediaErrorCode.staleEndpoint,
          ),
        ),
      );
      await expectLater(
        () => backend.release(endpointId: endpointId, identity: staleIdentity),
        throwsA(
          isA<RealtimeMediaException>().having(
            (e) => e.code,
            'code',
            RealtimeMediaErrorCode.staleEndpoint,
          ),
        ),
      );
    },
  );

  test('rolls back endpoint lease when openNativeOwner fails', () async {
    final log = <String>[];
    final backend = MacosRealtimeMediaBackend(
      endpointBackend: _FakeEndpointBackend(log: log, failOpenOwner: true),
      platform: _FakeMacosPlatform(log: log),
    );

    await expectLater(
      () => backend.start(sendIdentity),
      throwsA(
        isA<RealtimeMediaException>().having(
          (e) => e.code,
          'code',
          RealtimeMediaErrorCode.staleGeneration,
        ),
      ),
    );
    expect(log, <String>['endpoint.start', 'owner.open', 'endpoint.release']);
  });

  test(
    'fails closed when endpointBackend lacks native owner capability',
    () async {
      final log = <String>[];
      final backend = MacosRealtimeMediaBackend(
        endpointBackend: _NonOwnerEndpointBackend(log: log),
        platform: _FakeMacosPlatform(log: log),
      );

      await expectLater(
        () => backend.start(sendIdentity),
        throwsA(
          isA<RealtimeMediaException>().having(
            (e) => e.code,
            'code',
            RealtimeMediaErrorCode.backendFailure,
          ),
        ),
      );
      expect(log, <String>['endpoint.start', 'endpoint.release']);
    },
  );

  test(
    'retains owner token if platform.release fails so retry succeeds',
    () async {
      final log = <String>[];
      final platform = _FakeMacosPlatform(log: log, failFirstRelease: true);
      final backend = MacosRealtimeMediaBackend(
        endpointBackend: _FakeEndpointBackend(log: log),
        platform: platform,
      );
      final endpointId = await backend.start(sendIdentity);

      await expectLater(
        () => backend.release(endpointId: endpointId, identity: sendIdentity),
        throwsA(
          isA<RealtimeMediaException>().having(
            (e) => e.code,
            'code',
            RealtimeMediaErrorCode.cleanupDeferred,
          ),
        ),
      );
      await backend.release(endpointId: endpointId, identity: sendIdentity);

      expect(
        log.where((entry) => entry == 'platform.release:101'),
        hasLength(2),
      );
      expect(log.last, 'endpoint.release');
    },
  );

  test(
    'start rejects receive direction and attach rejects non-send or display sources',
    () async {
      final log = <String>[];
      final backend = MacosRealtimeMediaBackend(
        endpointBackend: _FakeEndpointBackend(log: log),
        platform: _FakeMacosPlatform(log: log),
      );
      final receiveIdentity = RealtimeMediaEndpointIdentity(
        realtimeId: 'rt-mac-rx',
        peerId: 'peer-win-1',
        generation: 3,
        direction: RealtimeMediaDirection.receive,
      );
      final displaySource = ScreenCaptureSource(
        id: ScreenCaptureSourceId('display:1'),
        kind: ScreenCaptureSourceKind.display,
        label: 'Built-in Display',
        width: 2560,
        height: 1600,
      );

      await expectLater(
        () => backend.start(receiveIdentity),
        throwsA(
          isA<RealtimeMediaException>().having(
            (e) => e.code,
            'code',
            RealtimeMediaErrorCode.directionMismatch,
          ),
        ),
      );
      expect(log, isEmpty);

      final endpointId = await backend.start(sendIdentity);
      await expectLater(
        () => backend.attachCaptureSource(
          endpointId: endpointId,
          identity: receiveIdentity,
          source: source,
        ),
        throwsA(
          isA<RealtimeMediaException>().having(
            (e) => e.code,
            'code',
            RealtimeMediaErrorCode.directionMismatch,
          ),
        ),
      );
      await expectLater(
        () => backend.attachCaptureSource(
          endpointId: endpointId,
          identity: sendIdentity,
          source: displaySource,
        ),
        throwsA(
          isA<RealtimeMediaException>().having(
            (e) => e.code,
            'code',
            RealtimeMediaErrorCode.invalidArgument,
          ),
        ),
      );
      expect(
        log.where((entry) => entry.startsWith('platform.startCapture')),
        isEmpty,
      );
    },
  );
}

final class _FakeEndpointBackend
    implements RealtimeMediaBackend, RealtimeMediaNativeOwnerBackend {
  _FakeEndpointBackend({required this.log, this.failOpenOwner = false});

  final List<String> log;
  final bool failOpenOwner;

  /// Records endpoint start and returns a synthetic endpoint ID.
  @override
  Future<RealtimeMediaEndpointId> start(
    RealtimeMediaEndpointIdentity identity,
  ) async {
    log.add('endpoint.start');
    return RealtimeMediaEndpointId('7');
  }

  /// Records native owner open or simulates a stale-generation failure.
  @override
  Future<RealtimeMediaNativeOwnerToken> openNativeOwner({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) async {
    log.add('owner.open');
    if (failOpenOwner) {
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.staleGeneration,
        'stale',
      );
    }
    return RealtimeMediaNativeOwnerToken('101');
  }

  /// Records native owner close.
  @override
  Future<void> closeNativeOwner({
    required RealtimeMediaNativeOwnerToken token,
    required RealtimeMediaEndpointIdentity identity,
  }) async {
    log.add('owner.close:${token.value}');
  }

  /// No-op capture attach for endpoint backend fake.
  @override
  Future<void> attachCaptureSource({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required ScreenCaptureSource source,
  }) async {}

  /// Unused remote video surface attach in send-only tests.
  @override
  Future<RemoteVideoSurface> attachRemoteVideoSurface({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) => throw UnimplementedError();

  /// Records endpoint detach.
  @override
  Future<void> detach({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) async {
    log.add('endpoint.detach');
  }

  /// Records endpoint release.
  @override
  Future<void> release({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) async {
    log.add('endpoint.release');
  }

  /// Returns empty default stats.
  @override
  Future<RealtimeMediaStats> readStats({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) async => RealtimeMediaStats();
}

final class _NonOwnerEndpointBackend implements RealtimeMediaBackend {
  _NonOwnerEndpointBackend({required this.log});

  final List<String> log;

  /// Records endpoint start.
  @override
  Future<RealtimeMediaEndpointId> start(
    RealtimeMediaEndpointIdentity identity,
  ) async {
    log.add('endpoint.start');
    return RealtimeMediaEndpointId('7');
  }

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

  /// Records endpoint release.
  @override
  Future<void> release({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) async {
    log.add('endpoint.release');
  }

  /// Returns empty default stats.
  @override
  Future<RealtimeMediaStats> readStats({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
  }) async => RealtimeMediaStats();
}

final class _FakeMacosPlatform implements MacosRealtimeMediaPlatform {
  _FakeMacosPlatform({required this.log, this.failFirstRelease = false});

  final List<String> log;
  bool failFirstRelease;

  /// Returns one synthetic window capture source.
  @override
  Future<List<ScreenCaptureSource>> listCaptureSources() async {
    log.add('platform.listCaptureSources');
    return <ScreenCaptureSource>[
      ScreenCaptureSource(
        id: ScreenCaptureSourceId('win:1:42'),
        kind: ScreenCaptureSourceKind.window,
        label: 'Synthetic Window',
        width: 1920,
        height: 1080,
      ),
    ];
  }

  /// Records opening macOS Screen Recording privacy settings.
  @override
  Future<void> openScreenRecordingSettings() async {
    log.add('platform.openScreenRecordingSettings');
  }

  /// Records native capture start.
  @override
  Future<void> startCapture({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required ScreenCaptureSource source,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {
    log.add('platform.startCapture:${ownerToken?.value}');
  }

  /// Fails closed for v1 send-only mode.
  @override
  Future<RemoteVideoSurface> attachRemoteVideoSurface({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) => throw const RealtimeMediaException(
    RealtimeMediaErrorCode.decoderUnavailable,
    'v1 send-only',
  );

  /// Records platform detach.
  @override
  Future<void> detach({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {
    log.add('platform.detach:${ownerToken?.value}');
  }

  /// Records platform release and optionally fails on the first attempt.
  @override
  Future<void> release({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {
    log.add('platform.release:${ownerToken?.value}');
    if (failFirstRelease) {
      failFirstRelease = false;
      throw const RealtimeMediaException(
        RealtimeMediaErrorCode.cleanupDeferred,
        'retry',
      );
    }
  }

  /// Returns bounded synthetic stats.
  @override
  Future<RealtimeMediaStats> readStats({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {
    log.add('platform.readStats:${ownerToken?.value}');
    return RealtimeMediaStats(width: 1920, height: 1080, queueCapacity: 3);
  }

  /// Records keyframe request.
  @override
  Future<void> requestKeyframe({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {
    log.add('platform.requestKeyframe:${ownerToken?.value}');
  }

  /// Fails closed for v1 send-only mode.
  @override
  Future<void> resetDecoder({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) => throw const RealtimeMediaException(
    RealtimeMediaErrorCode.decoderUnavailable,
    'v1 send-only',
  );

  /// Records adaptation call.
  @override
  Future<void> applyAdaptation({
    required RealtimeMediaEndpointId endpointId,
    required RealtimeMediaEndpointIdentity identity,
    required RealtimeMediaAdaptationDecision decision,
    RealtimeMediaNativeOwnerToken? ownerToken,
  }) async {
    log.add('platform.applyAdaptation:${ownerToken?.value}');
  }
}
