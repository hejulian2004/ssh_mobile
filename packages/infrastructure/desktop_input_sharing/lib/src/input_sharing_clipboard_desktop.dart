// Shared MethodChannel clipboard, edge drag-promise, and tray callback bridge
// parameterized by an App-injected InputSharingClipboardTransport.

import 'dart:async';

import 'package:flutter/services.dart';

import 'input_sharing_channel.dart';
import 'input_sharing_clipboard_sync.dart';

/// Bridges desktop MethodChannel clipboard/drag/tray callbacks to [transport].
final class DesktopInputSharingClipboard implements InputSharingClipboardPort {
  /// Creates a bridge owning the incoming callback handler on the shared
  /// input-sharing MethodChannel.
  DesktopInputSharingClipboard({required this._transport}) {
    DesktopInputSharingChannel.channel.setMethodCallHandler(
      _handleNativeCallback,
    );
    _active = this;
  }

  static DesktopInputSharingClipboard? _active;
  final InputSharingClipboardTransport _transport;
  final _dragFilesController = StreamController<List<String>>.broadcast();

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
      DesktopInputSharingChannel.channel.setMethodCallHandler(null);
    }
    onTrayToggleSharing = null;
    onTrayStopSharing = null;
    onTrayRetrySharing = null;
    await _dragFilesController.close();
  }

  /// Dispatches native callbacks pushed from the macOS, Windows, or Linux plugin.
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

  /// Validates drag promise arguments before invoking [InputSharingClipboardTransport.fetchDragOfferFile].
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
    return _transport.fetchDragOfferFile(
      offerId: offerId,
      fileIndex: fileIndex,
      targetPath: targetPath,
    );
  }

  /// Forwards incoming clipboard text updates from the injected transport.
  @override
  Stream<ClipboardSyncEvent> get incomingText => _transport.incomingText;

  /// Forwards incoming clipboard image and file payloads from the transport.
  @override
  Stream<CollaborationMediaPayload> get incomingMedia =>
      _transport.incomingMedia;

  /// Forwards incoming drag-promise offers received from paired peers.
  @override
  Stream<DragOfferEvent> get incomingDragOffers =>
      _transport.incomingDragOffers;

  /// Emits non-empty local file paths dragged onto the shared screen edge.
  @override
  Stream<List<String>> get draggedFiles => _dragFilesController.stream;

  /// Reads the OS clipboard change counter, or `null` if unavailable or failed.
  @override
  Future<int?> readSequence() async {
    try {
      return await DesktopInputSharingChannel.channel.invokeMethod<int>(
        'clipboardSequence',
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Reads the current clipboard snapshot, passing [lastSeq] to elide unchanged payloads.
  ///
  /// Returns `null` when the plugin is missing, fails, or omits a valid integer sequence.
  @override
  Future<ClipboardSnapshot?> readSnapshot({int? lastSeq}) async {
    try {
      final raw = await DesktopInputSharingChannel.channel
          .invokeMapMethod<String, Object?>('clipboardSnapshot', {
            'lastSeq': ?lastSeq,
          });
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

  /// Sends clipboard [text] to [peerId] through the injected transport.
  @override
  Future<bool> sendText(String peerId, String text) =>
      _transport.sendText(peerId, text);

  /// Sends PNG image bytes to [peerId] through the injected transport.
  @override
  Future<bool> sendImage(String peerId, Uint8List pngBytes) =>
      _transport.sendImage(peerId, pngBytes);

  /// Sends local file [paths] to [peerId], marking drag-initiated transfers with [isDrag].
  @override
  Future<bool> sendFiles(
    String peerId,
    List<String> paths, {
    bool isDrag = false,
  }) => _transport.sendFiles(peerId, paths, isDrag: isDrag);

  /// Sends a lazy drag-promise offer for local [paths] to [peerId].
  @override
  Future<bool> sendDragOffer(String peerId, List<String> paths) =>
      _transport.sendDragOffer(peerId, paths);

  /// Presents [offer] to the native runner as a draggable promise, ignoring unsupported or transient failures.
  @override
  Future<void> presentDragOffer(DragOfferEvent offer) async {
    if (!DesktopInputSharingChannel.supported) return;
    try {
      await DesktopInputSharingChannel.channel.invokeMethod<void>(
        'presentDragOffer',
        {
          'offerId': offer.offerId,
          'files': [
            for (final file in offer.files)
              {'index': file.index, 'name': file.name, 'size': file.size},
          ],
        },
      );
    } on MissingPluginException {
      // Unsupported targets ignore drag promise presentation.
    } on PlatformException {
      // Ignore transient native presentation errors.
    }
  }

  /// Dismisses any active native drag-promise offer, ignoring unsupported or transient failures.
  @override
  Future<void> dismissDragOffer() async {
    if (!DesktopInputSharingChannel.supported) return;
    try {
      await DesktopInputSharingChannel.channel.invokeMethod<void>(
        'dismissDragOffer',
      );
    } on MissingPluginException {
      // Unsupported targets ignore drag promise dismissal.
    } on PlatformException {
      // Ignore transient native dismissal errors.
    }
  }

  /// Writes [text] to the OS clipboard and returns its new sequence, or `null` on failure.
  @override
  Future<int?> writeText(String text) async {
    try {
      return await DesktopInputSharingChannel.channel.invokeMethod<int>(
        'writeClipboardText',
        {'text': text},
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Writes PNG image bytes to the OS clipboard and returns its new sequence, or `null` on failure.
  @override
  Future<int?> writeImage(Uint8List pngBytes) async {
    try {
      return await DesktopInputSharingChannel.channel.invokeMethod<int>(
        'writeClipboardImage',
        {'bytes': pngBytes},
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Writes local file [paths] to the OS clipboard and returns its new sequence, or `null` on failure.
  @override
  Future<int?> writeFiles(List<String> paths) async {
    try {
      return await DesktopInputSharingChannel.channel.invokeMethod<int>(
        'writeClipboardFiles',
        {'paths': paths},
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
