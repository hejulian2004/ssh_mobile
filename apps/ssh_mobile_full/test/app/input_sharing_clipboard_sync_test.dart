// Unit tests for ephemeral desktop collaboration text, image, file clipboard
// synchronization, edge drag-and-drop, and transfer progress tracking.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/app/input_sharing_clipboard_sync.dart';

/// Runs unit tests for [InputSharingClipboardSync].
void main() {
  test('avoids decoding images on attach and repeat crossings', () async {
    final port = _FakeClipboardPort()..setImage(Uint8List(64));
    final sync = InputSharingClipboardSync(port: port);
    addTearDown(() async {
      await sync.close();
      await port.close();
    });

    /// Settle one simulated focus change without waiting for the poll timer.
    Future<void> move(CollaborationPhase phase) async {
      sync.updateSession(peerId: 'peer', enabled: true, phase: phase);
      await Future<void>.delayed(Duration.zero);
    }

    await move(CollaborationPhase.local);
    expect(port.payloadReads, 0);
    await move(CollaborationPhase.controlling);
    expect(port.sentImages, hasLength(1));
    await move(CollaborationPhase.standby);
    await move(CollaborationPhase.controlling);
    expect(port.payloadReads, 1);
    port.setText('new');
    await move(CollaborationPhase.local);
    await move(CollaborationPhase.controlling);
    expect(port.sentTexts.single.text, 'new');
  });

  test('syncs local text, image, and file clipboard changes', () async {
    final port = _FakeClipboardPort();
    final sync = InputSharingClipboardSync(
      port: port,
      pollInterval: const Duration(milliseconds: 20),
    );
    addTearDown(() async {
      await sync.close();
      await port.close();
    });

    port.setText('before-session');
    sync.updateSession(
      peerId: 'peer-a',
      enabled: true,
      phase: CollaborationPhase.local,
    );
    await Future<void>.delayed(const Duration(milliseconds: 35));
    expect(port.sentTexts, isEmpty);

    port.setText('copied-on-mac');
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect(port.sentTexts, [(peerId: 'peer-a', text: 'copied-on-mac')]);

    final png = Uint8List.fromList([137, 80, 78, 71]);
    port.setImage(png);
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect(port.sentImages, hasLength(1));
    expect(port.sentImages.single, png);

    port.setFiles(['/tmp/a.txt', '/tmp/b.pdf']);
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect(port.sentFiles, hasLength(1));
    expect(port.sentFiles.single.peerId, 'peer-a');
    expect(port.sentFiles.single.paths, ['/tmp/a.txt', '/tmp/b.pdf']);
    expect(port.sentFiles.single.isDrag, isFalse);
  });

  test('pushes pre-copied baseline when control crosses onto remote', () async {
    final port = _FakeClipboardPort()..setText('pre-copied');
    final sync = InputSharingClipboardSync(
      port: port,
      pollInterval: const Duration(milliseconds: 20),
    );
    addTearDown(() async {
      await sync.close();
      await port.close();
    });

    sync.updateSession(
      peerId: 'peer-a',
      enabled: true,
      phase: CollaborationPhase.local,
    );
    await Future<void>.delayed(const Duration(milliseconds: 35));
    expect(port.sentTexts, isEmpty);

    sync.updateSession(
      peerId: 'peer-a',
      enabled: true,
      phase: CollaborationPhase.controlling,
    );
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect(port.sentTexts, [(peerId: 'peer-a', text: 'pre-copied')]);
  });

  test(
    'standby crossing pushes baseline exactly once even during polling',
    () async {
      final port = _FakeClipboardPort()..setText('before');
      final sync = InputSharingClipboardSync(
        port: port,
        pollInterval: const Duration(milliseconds: 10),
      );
      addTearDown(() async {
        await sync.close();
        await port.close();
      });
      sync.updateSession(
        peerId: 'peer',
        enabled: true,
        phase: CollaborationPhase.standby,
      );
      await Future<void>.delayed(Duration.zero);
      final pending = Completer<void>();
      port.pendingRead = pending;
      await port.readStarted.future.timeout(const Duration(seconds: 2));
      sync.updateSession(
        peerId: 'peer',
        enabled: true,
        phase: CollaborationPhase.crossing,
      );
      sync.updateSession(
        peerId: 'peer',
        enabled: true,
        phase: CollaborationPhase.controlling,
      );
      pending.complete();
      await Future<void>.delayed(Duration.zero);
      expect(port.sentTexts, [(peerId: 'peer', text: 'before')]);
    },
  );

  test(
    'direct standby to controlling pushes previously copied content',
    () async {
      final port = _FakeClipboardPort()..setText('before');
      final sync = InputSharingClipboardSync(port: port);
      addTearDown(() async {
        await sync.close();
        await port.close();
      });
      sync.updateSession(
        peerId: 'peer',
        enabled: true,
        phase: CollaborationPhase.standby,
      );
      await Future<void>.delayed(Duration.zero);
      sync.updateSession(
        peerId: 'peer',
        enabled: true,
        phase: CollaborationPhase.controlling,
      );
      await Future<void>.delayed(Duration.zero);
      expect(port.sentTexts, [(peerId: 'peer', text: 'before')]);
    },
  );

  test(
    'stopping invalidates image reads even if the same peer reconnects',
    () async {
      for (final reconnect in [true, false]) {
        final file = _PendingImage();
        await IOOverrides.runZoned(() async {
          final port = _FakeClipboardPort();
          final sync = InputSharingClipboardSync(port: port);
          addTearDown(() async {
            await sync.close();
            await port.close();
          });
          sync.updateSession(
            peerId: 'peer',
            enabled: true,
            phase: CollaborationPhase.receiving,
          );
          port.emitIncomingMedia('peer', ClipboardContentKind.image, [
            'sample.png',
          ]);
          await file.started.future.timeout(const Duration(seconds: 2));
          sync.updateSession(
            peerId: null,
            enabled: false,
            phase: CollaborationPhase.off,
          );
          if (reconnect) {
            sync.updateSession(
              peerId: 'peer',
              enabled: true,
              phase: CollaborationPhase.receiving,
            );
          }
          file.bytes.complete(Uint8List.fromList([137, 80, 78, 71]));
          await Future<void>.delayed(Duration.zero);
          expect(port.writtenImages, isEmpty);
        }, createFile: (_) => file);
      }
    },
  );

  test('applies incoming text, image, and files without echo loops', () async {
    final tempDir = await Directory.systemTemp.createTemp('collab-sync-test-');
    addTearDown(() => tempDir.delete(recursive: true));
    final imgFile = File('${tempDir.path}/clip.png')
      ..writeAsBytesSync([137, 80, 78, 71, 9]);
    final docFile = File('${tempDir.path}/doc.txt')..writeAsStringSync('hello');

    final port = _FakeClipboardPort();
    final sync = InputSharingClipboardSync(
      port: port,
      pollInterval: const Duration(milliseconds: 20),
    );
    addTearDown(() async {
      await sync.close();
      await port.close();
    });

    sync.updateSession(
      peerId: 'peer-a',
      enabled: true,
      phase: CollaborationPhase.receiving,
    );

    port.emitIncomingText('peer-a', 'from-windows');
    port.emitIncomingMedia('peer-a', ClipboardContentKind.image, [
      imgFile.path,
    ]);
    port.emitIncomingMedia('peer-a', ClipboardContentKind.files, [
      docFile.path,
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(port.writtenTexts, ['from-windows']);
    expect(port.writtenImages, hasLength(1));
    expect(port.writtenFiles, [
      [docFile.path],
    ]);
    expect(port.sentTexts, isEmpty);
    expect(port.sentImages, isEmpty);
    expect(port.sentFiles, isEmpty);
  });

  test('offers edge-dragged files lazily and presents peer offers', () async {
    final port = _FakeClipboardPort();
    final sync = InputSharingClipboardSync(
      port: port,
      pollInterval: const Duration(milliseconds: 20),
    );
    addTearDown(() async {
      await sync.close();
      await port.close();
    });

    sync.updateSession(
      peerId: 'peer-a',
      enabled: true,
      phase: CollaborationPhase.local,
    );
    port.emitDraggedFiles(['/tmp/dragged.zip']);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(port.sentDragOffers, hasLength(1));
    expect(port.sentDragOffers.single.peerId, 'peer-a');
    expect(port.sentDragOffers.single.paths, ['/tmp/dragged.zip']);

    const offer = (
      peerId: 'peer-a',
      offerId: 'offer-1',
      files: [(index: 0, name: 'photo.png', size: 2048)],
    );
    port.emitIncomingDragOffer(offer);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(port.presentedOffers, [offer]);
  });

  test('fails closed when inactive, disabled, or from wrong peer', () async {
    final port = _FakeClipboardPort();
    final sync = InputSharingClipboardSync(
      port: port,
      pollInterval: const Duration(milliseconds: 20),
    );
    addTearDown(() async {
      await sync.close();
      await port.close();
    });

    sync.updateSession(
      peerId: 'peer-a',
      enabled: true,
      phase: CollaborationPhase.ready,
    );
    port.emitIncomingText('peer-a', 'ignored-while-ready');
    port.emitDraggedFiles(['/tmp/ignored.txt']);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(port.writtenTexts, isEmpty);
    expect(port.sentFiles, isEmpty);

    sync.updateSession(
      peerId: 'peer-a',
      enabled: true,
      phase: CollaborationPhase.local,
    );
    port.emitIncomingText('peer-b', 'wrong-peer');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(port.writtenTexts, isEmpty);
  });
}

/// In-memory fake for [AppInputSharingClipboardPort].
final class _FakeClipboardPort implements AppInputSharingClipboardPort {
  final _incomingText = StreamController<ClipboardSyncEvent>.broadcast();
  final _incomingMedia =
      StreamController<CollaborationMediaPayload>.broadcast();
  final _incomingDragOffers = StreamController<DragOfferEvent>.broadcast();
  final _draggedFiles = StreamController<List<String>>.broadcast();

  final readStarted = Completer<void>();
  Completer<void>? pendingRead;
  int _seq = 1;
  int payloadReads = 0;
  ClipboardContentKind _kind = ClipboardContentKind.none;
  String? _text;
  Uint8List? _image;
  List<String>? _files;

  /// Recorded outbound plain-text clipboard sync calls.
  final List<ClipboardSyncEvent> sentTexts = [];

  /// Recorded outbound PNG image clipboard sync calls.
  final List<Uint8List> sentImages = [];

  /// Recorded outbound file batch sync calls.
  final List<({String peerId, List<String> paths, bool isDrag})> sentFiles = [];

  /// Recorded outbound lazy drag file offers.
  final List<({String peerId, List<String> paths})> sentDragOffers = [];

  /// Recorded incoming drag offers presented to the native floating host.
  final List<DragOfferEvent> presentedOffers = [];

  /// Recorded local text writes.
  final List<String> writtenTexts = [];

  /// Recorded local PNG image writes.
  final List<Uint8List> writtenImages = [];

  /// Recorded local file-list writes.
  final List<List<String>> writtenFiles = [];

  /// Simulates copying plain text on the local desktop.
  void setText(String text) {
    _seq++;
    _kind = ClipboardContentKind.text;
    _text = text;
    _image = null;
    _files = null;
  }

  /// Simulates copying a PNG image on the local desktop.
  void setImage(Uint8List bytes) {
    _seq++;
    _kind = ClipboardContentKind.image;
    _text = null;
    _image = bytes;
    _files = null;
  }

  /// Simulates copying file paths on the local desktop.
  void setFiles(List<String> paths) {
    _seq++;
    _kind = ClipboardContentKind.files;
    _text = null;
    _image = null;
    _files = paths;
  }

  /// Emits a simulated remote plain-text update.
  void emitIncomingText(String peerId, String text) {
    _incomingText.add((peerId: peerId, text: text));
  }

  /// Emits a simulated remote completed image/file batch.
  void emitIncomingMedia(
    String peerId,
    ClipboardContentKind kind,
    List<String> paths,
  ) {
    _incomingMedia.add((peerId: peerId, kind: kind, paths: paths));
  }

  /// Emits a simulated remote drag file promise offer.
  void emitIncomingDragOffer(DragOfferEvent offer) {
    _incomingDragOffers.add(offer);
  }

  /// Emits a simulated native edge drag-and-drop file list.
  void emitDraggedFiles(List<String> paths) {
    _draggedFiles.add(paths);
  }

  /// Stream of simulated remote plain-text clipboard events.
  @override
  Stream<ClipboardSyncEvent> get incomingText => _incomingText.stream;

  /// Stream of simulated remote image/file media events.
  @override
  Stream<CollaborationMediaPayload> get incomingMedia => _incomingMedia.stream;

  /// Stream of simulated remote drag file promise offers.
  @override
  Stream<DragOfferEvent> get incomingDragOffers => _incomingDragOffers.stream;

  /// Stream of simulated edge-dragged local file lists.
  @override
  Stream<List<String>> get draggedFiles => _draggedFiles.stream;

  /// Read metadata without materializing a payload.
  @override
  Future<int?> readSequence() async => _seq;

  /// Returns the current simulated clipboard snapshot.
  @override
  Future<ClipboardSnapshot?> readSnapshot({int? lastSeq}) async {
    if (pendingRead case final pending?) {
      pendingRead = null;
      readStarted.complete();
      await pending.future;
    }
    if (lastSeq != null && lastSeq == _seq) {
      return (
        unchanged: true,
        seq: _seq,
        kind: ClipboardContentKind.none,
        text: null,
        imageBytes: null,
        filePaths: null,
      );
    }
    payloadReads++;
    return (
      unchanged: false,
      seq: _seq,
      kind: _kind,
      text: _text,
      imageBytes: _image,
      filePaths: _files,
    );
  }

  /// Records an outbound plain-text clipboard sync call.
  @override
  Future<bool> sendText(String peerId, String text) async {
    sentTexts.add((peerId: peerId, text: text));
    return true;
  }

  /// Records an outbound image sync call.
  @override
  Future<bool> sendImage(String peerId, Uint8List pngBytes) async {
    sentImages.add(pngBytes);
    return true;
  }

  /// Records an outbound file sync call.
  @override
  Future<bool> sendFiles(
    String peerId,
    List<String> paths, {
    bool isDrag = false,
  }) async {
    sentFiles.add((peerId: peerId, paths: paths, isDrag: isDrag));
    return true;
  }

  /// Records an outbound lazy drag file offer.
  @override
  Future<bool> sendDragOffer(String peerId, List<String> paths) async {
    sentDragOffers.add((peerId: peerId, paths: paths));
    return true;
  }

  /// Records a presented incoming drag offer.
  @override
  Future<void> presentDragOffer(DragOfferEvent offer) async {
    presentedOffers.add(offer);
  }

  /// Dismisses any presented drag offer (no-op in fake).
  @override
  Future<void> dismissDragOffer() async {}

  /// Simulates writing plain text to the local clipboard.
  @override
  Future<int?> writeText(String text) async {
    setText(text);
    writtenTexts.add(text);
    return _seq;
  }

  /// Simulates writing PNG bytes to the local clipboard.
  @override
  Future<int?> writeImage(Uint8List pngBytes) async {
    setImage(pngBytes);
    writtenImages.add(pngBytes);
    return _seq;
  }

  /// Simulates writing file paths to the local clipboard.
  @override
  Future<int?> writeFiles(List<String> paths) async {
    setFiles(paths);
    writtenFiles.add(paths);
    return _seq;
  }

  /// Closes all fake event streams.
  Future<void> close() => Future.wait([
    _incomingText.close(),
    _incomingMedia.close(),
    _incomingDragOffers.close(),
    _draggedFiles.close(),
  ]);
}

/// Holds an image read open until the session has been replaced or stopped.
final class _PendingImage extends Fake implements File {
  final started = Completer<void>();
  final bytes = Completer<Uint8List>();

  /// Report a short, valid payload size.
  @override
  Future<int> length() async => 4;

  /// Signal the precise point at which a disconnect interrupts the read.
  @override
  Future<Uint8List> readAsBytes() {
    started.complete();
    return bytes.future;
  }
}
