// Unit tests for DesktopInputSharingChannel, DesktopInputSharingClipboard,
// and DesktopInputSharingSlot using mocked platform channels and leases.

import 'dart:async';

import 'package:desktop_input_sharing/desktop_input_sharing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_transport/network_transport.dart';

const _channel = DesktopInputSharingChannel.channel;
const _layout = InputSharingLayout(
  displayId: 'main',
  edge: InputSharingEdge.left,
  span: (low: 12, high: 60000),
);
const _offer = (
  peerId: 'peer',
  offerId: 'offer',
  files: [(name: 'a.png', index: 0, size: 42)],
);

final class _FakeClipboardTransport implements InputSharingClipboardTransport {
  final textCtrl = StreamController<ClipboardSyncEvent>.broadcast();
  final mediaCtrl = StreamController<CollaborationMediaPayload>.broadcast();
  final dragCtrl = StreamController<DragOfferEvent>.broadcast();
  int sendTextCalls = 0;
  int sendImageCalls = 0;
  int sendFilesCalls = 0;
  int sendDragCalls = 0;
  int fetchCalls = 0;

  /// Broadcast stream of simulated incoming clipboard text events.
  @override
  Stream<ClipboardSyncEvent> get incomingText => textCtrl.stream;

  /// Broadcast stream of simulated incoming clipboard media payloads.
  @override
  Stream<CollaborationMediaPayload> get incomingMedia => mediaCtrl.stream;

  /// Broadcast stream of simulated incoming drag-promise offers.
  @override
  Stream<DragOfferEvent> get incomingDragOffers => dragCtrl.stream;

  /// Records a text send invocation and reports success.
  @override
  Future<bool> sendText(String peerId, String text) async {
    sendTextCalls++;
    return true;
  }

  /// Records an image send invocation and reports success.
  @override
  Future<bool> sendImage(String peerId, Uint8List pngBytes) async {
    sendImageCalls++;
    return true;
  }

  /// Records a file send invocation and reports success.
  @override
  Future<bool> sendFiles(
    String peerId,
    List<String> paths, {
    bool isDrag = false,
  }) async {
    sendFilesCalls++;
    return true;
  }

  /// Records a drag-offer send invocation and reports success.
  @override
  Future<bool> sendDragOffer(String peerId, List<String> paths) async {
    sendDragCalls++;
    return true;
  }

  /// Counts the fetch request and succeeds only for the `'ok-offer'` fixture ID.
  @override
  Future<bool> fetchDragOfferFile({
    required String offerId,
    required int fileIndex,
    required String targetPath,
  }) async {
    fetchCalls++;
    return offerId == 'ok-offer';
  }

  /// Closes all broadcast stream controllers owned by this test double.
  Future<void> dispose() async {
    await textCtrl.close();
    await mediaCtrl.close();
    await dragCtrl.close();
  }
}

final class _FakeLease implements NetworkInputLease {
  int releases = 0;
  int offeredPort = 0;
  int verified = 0;

  /// Returns a fixed lease token for slot attach tests.
  @override
  int get token => 42;

  /// Records [port] and returns a packed candidate ticket for non-zero ports.
  @override
  int lanCandidate(int port) {
    offeredPort = port;
    return port == 0 ? 0 : (7 << 48) | (0x0a010203 << 16) | 8080;
  }

  /// Records the last verified preflight [ticket] and reports acceptance.
  @override
  bool lanVerified(int ticket) {
    verified = ticket;
    return true;
  }

  /// Increments the release counter instead of freeing native resources.
  @override
  void close() => releases++;
}

/// Dispatches a mock native-to-Dart method call over the desktop channel codec.
Future<Object?> _invokeNativeCallback(String method, [Object? args]) async {
  final reply = Completer<Object?>();
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        _channel.name,
        _channel.codec.encodeMethodCall(MethodCall(method, args)),
        (data) => reply.complete(
          data == null ? null : _channel.codec.decodeEnvelope(data),
        ),
      );
  return reply.future;
}

/// Registers unit tests for channel wrappers, slots, and clipboard callbacks.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(_channel, null);
  });

  test('channel exposes identity, permissions, displays, and stats', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'permitted' => true,
        'missingPermissions' => ['listen'],
        'requestPermission' => true,
        'displays' => [
          {
            'id': 'd1',
            'label': 'Main',
            'x': 0,
            'y': 0,
            'width': 1920,
            'height': 1080,
          },
          {
            'id': 'd2',
            'label': 'Side',
            'x': 1920,
            'y': 0,
            'width': 1440,
            'height': 900,
          },
          'ignored',
        ],
        'motionStats' => [12, 34],
        _ => null,
      };
    });

    await DesktopInputSharingChannel.configureIdentity(
      const InputSharingAppIdentity(
        names: (en: 'Flow Link', zh: 'Flow Link'),
        grantKeys: (storageKey: 'k', presencePrefKey: 'p'),
        journalSubdirectory: 'j',
      ),
    );
    await DesktopInputSharingChannel.setKeepAliveState(
      active: true,
      reconnecting: false,
    );
    expect(await DesktopInputSharingChannel.permitted(), isTrue);
    expect(await DesktopInputSharingChannel.missingPermissions(), ['listen']);
    expect(
      await DesktopInputSharingChannel.requestPermission('listen'),
      isTrue,
    );
    final displays = await DesktopInputSharingChannel.displays(preferred: 'd1');
    expect(displays.map((d) => d.id), ['d1', 'd2']);
    expect(await DesktopInputSharingChannel.readMotionStats(), [12, 34]);
    expect(DesktopInputSharingChannel.physicalKeyMap(), isNotEmpty);

    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(DesktopInputSharingChannel.physicalKeyMap(), isNotEmpty);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(_channel, null);
    expect(DesktopInputSharingChannel.supported, isFalse);
    expect(await DesktopInputSharingChannel.permitted(), isFalse);
    expect(await DesktopInputSharingChannel.missingPermissions(), isEmpty);
    expect(await DesktopInputSharingChannel.displays(), isEmpty);
    expect(await DesktopInputSharingChannel.readMotionStats(), isNull);
  });

  test(
    'slot attach, status, candidate negotiation, and close release lease',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'attach' => true,
          'status' => 5,
          'motionStats' => {'latencyUs': 500},
          'start' => true,
          'updateLayout' => true,
          'probePeer' => true,
          'lanCandidate' => {'ip': '10.1.2.3', 'port': 8080, 'ticket': 7},
          _ => null,
        };
      });

      final lease = _FakeLease();
      final slot = await DesktopInputSharingSlot.attach(
        lease,
        _layout,
        allowedNetworks: const ['10.0.0.0/8'],
        controlPort: 53317,
      );
      expect(slot, isNotNull);
      expect(await slot!.phase(), InputSharingPhase.controlling);
      expect(slot.displayChanged, isFalse);
      expect(await slot.start(), isTrue);
      final candidate = slot.nextCandidate();
      expect(candidate, (
        ticket: (7 << 48) | (0x0a010203 << 16) | 8080,
        ip: '10.1.2.3',
        port: 8080,
      ));
      slot.verified(7);
      expect(lease.verified, 7);
      expect(lease.offeredPort, 53317);
      await slot.enableBluetooth(true);
      expect(
        await slot.prepareBluetooth(choose: false),
        BluetoothPreparation.failed,
      );
      expect(await slot.startBluetooth(selected: true), isFalse);
      await slot.end();
      await slot.close();
      expect(lease.releases, 1);

      // Failed attach releases the lease immediately.
      final failLease = _FakeLease();
      messenger.setMockMethodCallHandler(_channel, (call) async => false);
      final rejected = await DesktopInputSharingSlot.attach(
        failLease,
        _layout,
        allowedNetworks: const [],
      );
      expect(rejected, isNull);
      expect(failLease.releases, 1);

      // Throwing attach also releases the lease.
      final errorLease = _FakeLease();
      messenger.setMockMethodCallHandler(
        _channel,
        (call) async => throw PlatformException(code: 'boom'),
      );
      final failed = await DesktopInputSharingSlot.attach(
        errorLease,
        _layout,
        allowedNetworks: const [],
      );
      expect(failed, isNull);
      expect(errorLease.releases, 1);
    },
  );

  test(
    'clipboard bridge parses snapshots, handles errors, and routes callbacks',
    () async {
      final transport = _FakeClipboardTransport();
      final bridge = DesktopInputSharingClipboard(transport: transport);
      addTearDown(() async {
        await bridge.close();
        await transport.dispose();
      });

      final png = Uint8List.fromList([1, 2, 3]);
      Object? response;
      messenger.setMockMethodCallHandler(_channel, (call) async => response);

      expect(await bridge.readSnapshot(), isNull);
      response = {'seq': 'bad'};
      expect(await bridge.readSnapshot(), isNull);
      response = {'seq': 3, 'unchanged': true};
      expect((await bridge.readSnapshot(lastSeq: 3))!.unchanged, isTrue);
      response = {'seq': 4, 'kind': 'text', 'text': 'hello'};
      expect((await bridge.readSnapshot())!.text, 'hello');
      response = {'seq': 5, 'kind': 'image', 'bytes': png};
      expect((await bridge.readSnapshot())!.imageBytes, png);
      response = {
        'seq': 6,
        'kind': 'files',
        'paths': ['', 42, 'a.png'],
      };
      expect((await bridge.readSnapshot())!.filePaths, ['a.png']);
      response = 7;
      expect(await bridge.readSequence(), 7);
      expect(await bridge.writeText('hi'), 7);
      expect(await bridge.writeImage(png), 7);
      expect(await bridge.writeFiles(['a.png']), 7);
      await bridge.presentDragOffer(_offer);
      await bridge.dismissDragOffer();

      expect(await bridge.sendText('p', 'hi'), isTrue);
      expect(await bridge.sendImage('p', png), isTrue);
      expect(await bridge.sendFiles('p', ['a.png'], isDrag: true), isTrue);
      expect(await bridge.sendDragOffer('p', ['a.png']), isTrue);
      expect(transport.sendTextCalls, 1);
      expect(transport.sendImageCalls, 1);
      expect(transport.sendFilesCalls, 1);
      expect(transport.sendDragCalls, 1);

      final dragged = bridge.draggedFiles.first;
      await _invokeNativeCallback('dragFilesCrossed', false);
      await _invokeNativeCallback('dragFilesCrossed', ['', 1, 'a.png']);
      expect(await dragged, ['a.png']);
      expect(await _invokeNativeCallback('unknown'), isNull);
      expect(await _invokeNativeCallback('trayToggleSharing'), isFalse);
      expect(await _invokeNativeCallback('trayStopSharing'), isNull);
      expect(await _invokeNativeCallback('trayRetrySharing'), isFalse);
      expect(
        await _invokeNativeCallback('fulfillDragPromise', {
          'offerId': 'ok-offer',
          'fileIndex': 0,
          'targetPath': '/tmp/a.png',
        }),
        isTrue,
      );
      expect(
        await _invokeNativeCallback('fulfillDragPromise', {'offerId': ''}),
        isFalse,
      );

      final toggles = <bool>[];
      var stops = 0;
      var retries = 0;
      bridge.onTrayToggleSharing = (choose) async {
        toggles.add(choose);
        return true;
      };
      bridge.onTrayStopSharing = () async => stops++;
      bridge.onTrayRetrySharing = () async {
        retries++;
        return true;
      };
      expect(await _invokeNativeCallback('trayToggleSharing', true), isTrue);
      expect(await _invokeNativeCallback('trayStopSharing'), isNull);
      expect(await _invokeNativeCallback('trayRetrySharing'), isTrue);
      expect(toggles, [true]);
      expect(stops, 1);
      expect(retries, 1);

      messenger.setMockMethodCallHandler(
        _channel,
        (_) async => throw PlatformException(code: 'offline'),
      );
      expect(await bridge.readSnapshot(), isNull);
      expect(await bridge.readSequence(), isNull);
      expect(await bridge.writeText('x'), isNull);
      expect(await bridge.writeImage(png), isNull);
      expect(await bridge.writeFiles(['x']), isNull);
      await bridge.presentDragOffer(_offer);
      await bridge.dismissDragOffer();
    },
  );
}
