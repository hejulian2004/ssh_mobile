// Desktop MethodChannel and LAN E2E adapter for collaboration clipboard sync
// and lazy drag-and-drop file promises.

import 'dart:async';

import 'package:feature_lan_share/feature_lan_share.dart' as lan;
import 'package:flutter/services.dart';

import 'app_runtime.dart';
import 'input_sharing_clipboard_sync.dart';
import 'input_sharing_desktop.dart';

/// Bridges desktop system clipboard I/O, edge drag-and-drop file promises, and
/// the authenticated E2E LAN clipboard/media sync channels.
final class AppInputSharingClipboardDesktop
    implements AppInputSharingClipboardPort {
  /// Creates a desktop clipboard bridge backed by [runtime]'s LAN coordinator.
  AppInputSharingClipboardDesktop(AppRuntime runtime)
    : _lan = runtime.lanShareModule.coordinator {
    _channel.setMethodCallHandler(_handleNativeCallback);
    _active = this;
  }

  static AppInputSharingClipboardDesktop? _active;
  final lan.LanReceiverCoordinator _lan;
  final _dragFilesController = StreamController<List<String>>.broadcast();
  static const _channel = AppInputSharingDesktop.channel;

  /// Optional callback invoked when the desktop tray toggles input sharing.
  /// Returns `false` when no saved peer is available so the runner opens UI.
  Future<bool> Function(bool chooseBluetooth)? onTrayToggleSharing;

  /// Optional callback invoked when the tray stops sharing or auto-reconnect.
  Future<void> Function()? onTrayStopSharing;

  /// Optional callback invoked when the tray requests an immediate retry.
  Future<bool> Function()? onTrayRetrySharing;

  /// Unregisters callbacks only if this bridge still owns the desktop channel.
  Future<void> close() async {
    if (identical(_active, this)) {
      _active = null;
      _channel.setMethodCallHandler(null);
    }
    onTrayToggleSharing = null;
    onTrayStopSharing = null;
    onTrayRetrySharing = null;
    await _dragFilesController.close();
  }

  /// Handles native callbacks pushed from the macOS/Windows runner.
  Future<Object?> _handleNativeCallback(MethodCall call) async {
    switch (call.method) {
      case 'trayToggleSharing':
        return await onTrayToggleSharing?.call(call.arguments == true) ?? false;
      case 'trayStopSharing':
        await onTrayStopSharing?.call();
        return null;
      case 'trayRetrySharing':
        return await onTrayRetrySharing?.call() ?? false;
      case 'dragFilesCrossed':
        _handleDragFilesCrossed(call.arguments);
        return null;
      case 'fulfillDragPromise':
        return _handleFulfillDragPromise(call.arguments);
      default:
        return null;
    }
  }

  /// Forwards non-empty local file paths dragged onto the shared edge.
  void _handleDragFilesCrossed(Object? raw) {
    if (raw is! List) return;
    final paths = [
      for (final item in raw)
        if (item is String && item.isNotEmpty) item,
    ];
    if (paths.isNotEmpty && !_dragFilesController.isClosed) {
      _dragFilesController.add(paths);
    }
  }

  /// Validates native drag promise arguments before fetching the file body.
  Future<bool> _handleFulfillDragPromise(Object? raw) async {
    if (raw is! Map) return false;
    final offerId = raw['offerId'];
    final fileIndex = raw['fileIndex'];
    final targetPath = raw['targetPath'];
    if (offerId is! String ||
        offerId.isEmpty ||
        fileIndex is! int ||
        targetPath is! String ||
        targetPath.isEmpty) {
      return false;
    }
    return _lan.fetchDragOfferFile(
      offerId: offerId,
      fileIndex: fileIndex,
      targetPath: targetPath,
    );
  }

  /// Stream of ephemeral E2E plain-text clipboard sync events from peers.
  @override
  Stream<ClipboardSyncEvent> get incomingText =>
      _lan.incomingClipboardSyncStream;

  /// Stream of completed E2E image/file batches received from paired peers.
  @override
  Stream<CollaborationMediaPayload> get incomingMedia =>
      _lan.incomingCollaborationMediaStream.map(
        (event) => (
          peerId: event.peerId,
          kind: event.kind == lan.LanCollaborationMediaKind.image
              ? ClipboardContentKind.image
              : ClipboardContentKind.files,
          paths: event.paths,
        ),
      );

  /// Stream of lightweight drag file promises received from paired peers.
  @override
  Stream<DragOfferEvent> get incomingDragOffers => _lan.incomingDragOfferStream;

  /// Stream of local file paths captured when dragging onto the shared edge.
  @override
  Stream<List<String>> get draggedFiles => _dragFilesController.stream;

  /// Establish the baseline without decoding a potentially large image.
  @override
  Future<int?> readSequence() =>
      _channel.invokeMethod<int>('clipboardSequence');

  /// Reads the native OS clipboard snapshot keyed by sequence number.
  @override
  Future<ClipboardSnapshot?> readSnapshot({int? lastSeq}) async {
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'clipboardSnapshot',
        {'lastSeq': ?lastSeq},
      );
      if (raw == null) return null;
      final seq = raw['seq'];
      if (seq is! int) return null;
      final unchanged = raw['unchanged'] == true;
      final kind = switch (raw['kind']) {
        'text' => ClipboardContentKind.text,
        'image' => ClipboardContentKind.image,
        'files' => ClipboardContentKind.files,
        _ => ClipboardContentKind.none,
      };
      final rawPaths = raw['paths'];
      final paths = rawPaths is List
          ? [
              for (final item in rawPaths)
                if (item is String && item.isNotEmpty) item,
            ]
          : null;
      return (
        unchanged: unchanged,
        seq: seq,
        kind: kind,
        text: raw['text'] is String ? raw['text']! as String : null,
        imageBytes: raw['bytes'] is Uint8List
            ? raw['bytes']! as Uint8List
            : null,
        filePaths: paths,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Sends plain [text] to [peerId] via the authenticated E2E LAN channel.
  @override
  Future<bool> sendText(String peerId, String text) =>
      _lan.sendClipboardSync(peerId, text);

  /// Sends PNG [pngBytes] to [peerId] via the authenticated streaming channel.
  @override
  Future<bool> sendImage(String peerId, Uint8List pngBytes) =>
      _lan.sendCollaborationImage(peerId, pngBytes);

  /// Sends local file [paths] to [peerId] via the authenticated streaming
  /// channel.
  @override
  Future<bool> sendFiles(
    String peerId,
    List<String> paths, {
    bool isDrag = false,
  }) => _lan.sendCollaborationFiles(peerId, paths, isDrag: isDrag);

  /// Sends a lightweight drag file promise to [peerId] without transferring
  /// file bodies until the peer drops the icon.
  @override
  Future<bool> sendDragOffer(String peerId, List<String> paths) =>
      _lan.sendDragOffer(peerId, paths);

  /// Starts a native drag at the current pointer without fetching file bodies.
  /// Silently ignores the offer if the user already released the button.
  @override
  Future<void> presentDragOffer(DragOfferEvent offer) async {
    if (!AppInputSharingDesktop.supported) return;
    try {
      await _channel.invokeMethod<void>('presentDragOffer', {
        'offerId': offer.offerId,
        'files': [
          for (final file in offer.files)
            {'index': file.index, 'name': file.name, 'size': file.size},
        ],
      });
    } on MissingPluginException {
      // Non-desktop targets do not implement presentDragOffer.
    } on PlatformException {
      // Ignore transient native presentation errors.
    }
  }

  /// Dismisses a pending handoff and releases its transient native window.
  @override
  Future<void> dismissDragOffer() async {
    if (!AppInputSharingDesktop.supported) return;
    try {
      await _channel.invokeMethod<void>('dismissDragOffer');
    } on MissingPluginException {
      // Non-desktop targets do not implement dismissDragOffer.
    } on PlatformException {
      // Ignore transient native dismissal errors.
    }
  }

  /// Writes plain [text] to the native clipboard and returns the new sequence.
  @override
  Future<int?> writeText(String text) async {
    try {
      return await _channel.invokeMethod<int>('writeClipboardText', {
        'text': text,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Writes PNG [pngBytes] to the native clipboard and returns the new
  /// sequence.
  @override
  Future<int?> writeImage(Uint8List pngBytes) async {
    try {
      return await _channel.invokeMethod<int>('writeClipboardImage', {
        'bytes': pngBytes,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Writes local file [paths] to the native clipboard and returns the new
  /// sequence.
  @override
  Future<int?> writeFiles(List<String> paths) async {
    try {
      return await _channel.invokeMethod<int>('writeClipboardFiles', {
        'paths': paths,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
