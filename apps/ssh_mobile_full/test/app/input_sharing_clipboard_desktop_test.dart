// Tests the runner codec and the offline LAN boundary for clipboard and drag.
import 'dart:async';

import 'package:desktop_input_sharing/desktop_input_sharing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/app/input_sharing_desktop_adapter.dart';

import 'support/app_runtime_test_support.dart';

const _channel = DesktopInputSharingChannel.channel;
const _offer = (
  peerId: 'peer',
  offerId: 'offer',
  files: [(name: 'a.png', index: 0, size: 42)],
);

/// Sends a real encoded platform callback through Flutter's test messenger.
Future<Object?> _callback(String method, [Object? arguments]) async {
  final reply = Completer<Object?>();
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        _channel.name,
        _channel.codec.encodeMethodCall(MethodCall(method, arguments)),
        (data) => reply.complete(
          data == null ? null : _channel.codec.decodeEnvelope(data),
        ),
      );
  return reply.future;
}

/// Checks platform parsing, transport refusal and callback ownership.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late DesktopInputSharingClipboard bridge;
  late RuntimeHarness harness;
  final png = Uint8List.fromList([1, 2, 3]);

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    harness = await newRuntimeHarness(
      networkRuntime: FakeNetworkRuntime(),
      disposeLogger: false,
      startPendingInitialization: false,
    );
    addTearDown(harness.close);
    final runtime = await harness.createFuture;
    addTearDown(runtime.dispose);
    bridge = DesktopInputSharingClipboard(
      transport: AppInputSharingClipboardLanAdapter(runtime),
    );
    addTearDown(bridge.close);
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  });

  test(
    'snapshot filters malformed payloads and preserves sequence numbers',
    () async {
      Object? response;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls.add(call);
        return response;
      });
      expect(await bridge.readSnapshot(), isNull);
      response = {'seq': 'invalid'};
      expect(await bridge.readSnapshot(), isNull);
      response = {'seq': 3, 'unchanged': true};
      expect((await bridge.readSnapshot(lastSeq: 3))!.unchanged, isTrue);
      expect(calls.last.arguments, {'lastSeq': 3});
      response = {'seq': 4, 'kind': 'text', 'text': 'example'};
      expect((await bridge.readSnapshot())!.text, 'example');
      response = {'seq': 5, 'kind': 'image', 'bytes': png};
      expect((await bridge.readSnapshot())!.imageBytes, png);
      response = {
        'seq': 6,
        'kind': 'files',
        'paths': ['', 42, 'a.png'],
      };
      final snapshot = (await bridge.readSnapshot())!;
      expect(snapshot.kind, ClipboardContentKind.files);
      expect(snapshot.filePaths, ['a.png']);
      response = 7;
      expect(await bridge.readSequence(), 7);
      expect(calls.last.method, 'clipboardSequence');
      expect(await bridge.writeText('hi'), 7);
      expect(calls.last.arguments, {'text': 'hi'});
      expect(await bridge.writeImage(png), 7);
      expect(calls.last.arguments, {'bytes': png});
      expect(await bridge.writeFiles(['a.png']), 7);
      expect(calls.last.arguments, {
        'paths': ['a.png'],
      });
      response = null;
      await bridge.presentDragOffer(_offer);
      expect(calls.last.arguments, {
        'offerId': 'offer',
        'files': [
          {'index': 0, 'size': 42, 'name': 'a.png'},
        ],
      });
      await bridge.dismissDragOffer();
      expect(calls.last.method, 'dismissDragOffer');
    },
  );

  test(
    'missing or unavailable native clipboard does not manufacture data',
    () async {
      for (final missing in [false, true]) {
        messenger.setMockMethodCallHandler(
          _channel,
          missing
              ? null
              : (_) async => throw PlatformException(code: 'offline'),
        );
        expect(await bridge.readSnapshot(), isNull);
        expect(await bridge.writeText('a'), isNull);
        expect(await bridge.writeImage(png), isNull);
        expect(await bridge.writeFiles(['a']), isNull);
        await bridge.presentDragOffer(_offer);
        await bridge.dismissDragOffer();
      }
    },
  );

  test(
    'filters edge drag events and refuses missing peers and offers',
    () async {
      final files = bridge.draggedFiles.first;
      await _callback('dragFilesCrossed', false);
      await _callback('dragFilesCrossed', ['', 1, 'a.png']);
      expect(await files, ['a.png']);
      expect(await _callback('unknown'), isNull);
      expect(await _callback('trayToggleSharing'), isFalse);
      expect(await _callback('fulfillDragPromise'), isFalse);
      expect(await _callback('fulfillDragPromise', {'offerId': ''}), isFalse);
      expect(
        await _callback('fulfillDragPromise', {
          'offerId': 'unavailable',
          'fileIndex': 0,
          'targetPath': 'a.png',
        }),
        isFalse,
      );
      expect(bridge.incomingText.isBroadcast, isTrue);
      expect(bridge.incomingMedia.isBroadcast, isTrue);
      expect(bridge.incomingDragOffers.isBroadcast, isTrue);
      expect(await bridge.sendText('unknown', 'hi'), isFalse);
      expect(await bridge.sendImage('unknown', png), isFalse);
      expect(await bridge.sendFiles('unknown', ['a.png']), isFalse);
      expect(await bridge.sendDragOffer('unknown', ['a.png']), isFalse);
      final next = DesktopInputSharingClipboard(
        transport: AppInputSharingClipboardLanAdapter(
          await harness.createFuture,
        ),
      );
      addTearDown(next.close);
      final selections = <bool>[];
      next.onTrayToggleSharing = (choose) async {
        selections.add(choose);
        return true;
      };
      await bridge.close();
      expect(await _callback('trayToggleSharing'), isTrue);
      expect(await _callback('trayToggleSharing', true), isTrue);
      expect(selections, [false, true]);
    },
  );
}
