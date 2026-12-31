// Unit tests for [MethodChannelMacosRealtimeMediaPlatform] channel contract.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realtime_media/realtime_media.dart';
import 'package:realtime_media_macos/realtime_media_macos.dart';

/// Runs method-channel decoding, queue-bound, and error-mapping tests.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('ssh_mobile/realtime_media/macos');
  const platform = MethodChannelMacosRealtimeMediaPlatform();
  final endpointId = RealtimeMediaEndpointId('9');
  final ownerToken = RealtimeMediaNativeOwnerToken('202');
  final identity = RealtimeMediaEndpointIdentity(
    realtimeId: 'rt-mac-ch',
    peerId: 'peer-win',
    generation: 4,
    direction: RealtimeMediaDirection.send,
  );

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'listCaptureSources keeps only window entries and discards displays',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            expect(call.method, 'listSources');
            return <Object?>[
              <String, Object?>{
                'id': 'win:1:100',
                'kind': 'window',
                'label': 'Terminal - zsh',
                'width': 1440,
                'height': 900,
              },
              <String, Object?>{
                'id': 'display:1',
                'kind': 'display',
                'label': 'Built-in Retina Display',
                'width': 2560,
                'height': 1600,
              },
              <String, Object?>{'id': '', 'kind': 'window'},
            ];
          });

      final sources = await platform.listCaptureSources();
      expect(sources, hasLength(1));
      expect(sources.single.id.value, 'win:1:100');
      expect(sources.single.kind, ScreenCaptureSourceKind.window);
      expect(sources.single.label, 'Terminal - zsh');
      expect(sources.single.width, 1440);
      expect(sources.single.height, 900);
    },
  );

  test('readStats enforces fixed 3-frame queue ABI', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'readStats');
          return <String, Object?>{
            'width': 2560,
            'height': 1440,
            'frames_captured': 120,
            'frames_sent': 119,
            'frames_dropped': 1,
            'queue_depth': 4,
            'queue_capacity': 3,
          };
        });

    await expectLater(
      () => platform.readStats(
        endpointId: endpointId,
        identity: identity,
        ownerToken: ownerToken,
      ),
      throwsA(
        isA<RealtimeMediaException>().having(
          (e) => e.code,
          'code',
          RealtimeMediaErrorCode.backendFailure,
        ),
      ),
    );
  });

  test(
    'maps permission_denied and capture_source_ended platform errors',
    () async {
      for (final entry in <String, RealtimeMediaErrorCode>{
        'permission_denied': RealtimeMediaErrorCode.permissionDenied,
        'capture_source_ended': RealtimeMediaErrorCode.captureSourceEnded,
        'recreate_required': RealtimeMediaErrorCode.recreateRequired,
        'decoder_unavailable': RealtimeMediaErrorCode.decoderUnavailable,
      }.entries) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (_) async {
              throw PlatformException(code: entry.key, message: 'synthetic');
            });
        await expectLater(
          () => platform.listCaptureSources(),
          throwsA(
            isA<RealtimeMediaException>().having(
              (e) => e.code,
              'code',
              entry.value,
            ),
          ),
        );
      }
    },
  );

  test(
    'rejects missing or invalid ownerToken and non-window/non-send before channel call',
    () async {
      var channelCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
            channelCalls += 1;
            return null;
          });

      final windowSource = ScreenCaptureSource(
        id: ScreenCaptureSourceId('win:1:100'),
        kind: ScreenCaptureSourceKind.window,
        label: 'Window',
        width: 1280,
        height: 720,
      );
      final displaySource = ScreenCaptureSource(
        id: ScreenCaptureSourceId('display:1'),
        kind: ScreenCaptureSourceKind.display,
        label: 'Display',
        width: 2560,
        height: 1600,
      );

      await expectLater(
        () => platform.startCapture(
          endpointId: endpointId,
          identity: identity,
          source: windowSource,
          ownerToken: null,
        ),
        throwsA(
          isA<RealtimeMediaException>().having(
            (e) => e.code,
            'code',
            RealtimeMediaErrorCode.invalidArgument,
          ),
        ),
      );
      await expectLater(
        () => platform.startCapture(
          endpointId: endpointId,
          identity: identity,
          source: displaySource,
          ownerToken: ownerToken,
        ),
        throwsA(
          isA<RealtimeMediaException>().having(
            (e) => e.code,
            'code',
            RealtimeMediaErrorCode.invalidArgument,
          ),
        ),
      );
      await expectLater(
        () => platform.readStats(
          endpointId: endpointId,
          identity: identity,
          ownerToken: RealtimeMediaNativeOwnerToken('0'),
        ),
        throwsA(
          isA<RealtimeMediaException>().having(
            (e) => e.code,
            'code',
            RealtimeMediaErrorCode.invalidArgument,
          ),
        ),
      );
      expect(channelCalls, 0);

      // release remains idempotent even without an owner token.
      await platform.release(
        endpointId: endpointId,
        identity: identity,
        ownerToken: null,
      );
      expect(channelCalls, 1);
    },
  );

  test('sanitizes multiline and oversized native error messages', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async {
          throw PlatformException(
            code: 'backend_failure',
            message: 'line1\nline2\t${'x' * 220}',
          );
        });

    await expectLater(
      () => platform.listCaptureSources(),
      throwsA(
        isA<RealtimeMediaException>()
            .having((e) => e.message.contains('\n'), 'no newline', isFalse)
            .having((e) => e.message.length <= 160, 'bounded length', isTrue),
      ),
    );
  });
}
