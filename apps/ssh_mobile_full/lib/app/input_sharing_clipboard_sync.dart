// Ephemeral clipboard (text, image, file) and edge drag-and-drop
// synchronization for active desktop collaboration sessions.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:feature_device_collaboration/feature_device_collaboration.dart';

/// Ephemeral plain-text clipboard event received from a paired peer.
typedef ClipboardSyncEvent = ({String peerId, String text});

/// Kind of payload held on the local or remote desktop clipboard.
enum ClipboardContentKind { none, text, image, files }

/// Lightweight native clipboard snapshot keyed by the OS change sequence.
typedef ClipboardSnapshot = ({
  bool unchanged,
  int seq,
  ClipboardContentKind kind,
  String? text,
  Uint8List? imageBytes,
  List<String>? filePaths,
});

/// Completed batch of received collaboration images or files on disk.
typedef CollaborationMediaPayload = ({
  String peerId,
  ClipboardContentKind kind,
  List<String> paths,
});

/// Metadata for one file offered in a cross-screen drag promise.
typedef DragOfferFileInfo = ({int index, String name, int size});

/// Lightweight drag promise received from a paired peer before drop.
typedef DragOfferEvent = ({
  String peerId,
  String offerId,
  List<DragOfferFileInfo> files,
});

/// Platform and transport boundary for desktop collaboration clipboard and
/// edge drag-and-drop synchronization.
abstract interface class AppInputSharingClipboardPort {
  /// Stream of E2E plain-text clipboard sync events received from paired peers.
  Stream<ClipboardSyncEvent> get incomingText;

  /// Stream of completed E2E image/file batches received from paired peers.
  Stream<CollaborationMediaPayload> get incomingMedia;

  /// Stream of lightweight drag file promises received from paired peers.
  Stream<DragOfferEvent> get incomingDragOffers;

  /// Stream of local regular file paths dragged onto the configured edge.
  Stream<List<String>> get draggedFiles;

  /// Reads the OS change counter without requesting clipboard content.
  Future<int?> readSequence();

  /// Reads the local desktop clipboard snapshot, skipping payload extraction
  /// when [lastSeq] matches the current OS clipboard sequence number.
  Future<ClipboardSnapshot?> readSnapshot({int? lastSeq});

  /// Sends plain [text] to [peerId] over the authenticated E2E LAN channel.
  Future<bool> sendText(String peerId, String text);

  /// Sends PNG [pngBytes] to [peerId] over the authenticated streaming channel.
  Future<bool> sendImage(String peerId, Uint8List pngBytes);

  /// Sends local file [paths] to [peerId] over the authenticated streaming
  /// channel.
  Future<bool> sendFiles(
    String peerId,
    List<String> paths, {
    bool isDrag = false,
  });

  /// Sends a lightweight drag offer to [peerId] without transferring file data.
  Future<bool> sendDragOffer(String peerId, List<String> paths);

  /// Starts a native drag at the current pointer without fetching file bodies.
  /// Silently ignores the offer if the user already released the button.
  Future<void> presentDragOffer(DragOfferEvent offer);

  /// Dismisses a pending handoff and releases its transient native window.
  Future<void> dismissDragOffer();

  /// Writes plain [text] to the local clipboard and returns the new sequence.
  Future<int?> writeText(String text);

  /// Writes PNG [pngBytes] to the local clipboard and returns the new sequence.
  Future<int?> writeImage(Uint8List pngBytes);

  /// Writes local file [paths] to the local clipboard and returns the new
  /// sequence.
  Future<int?> writeFiles(List<String> paths);
}

/// Coordinates bidirectional text, image, file clipboard sync and edge
/// drag-and-drop transfers while a desktop collaboration session is active.
///
/// Never logs user clipboard contents and clears in-memory state when the
/// session stops or clipboard sync is disabled.
final class InputSharingClipboardSync {
  /// Creates a clipboard and drag-file synchronizer bound to [port].
  InputSharingClipboardSync({
    required AppInputSharingClipboardPort port,
    this.pollInterval = const Duration(milliseconds: 400),
  }) : _port = port {
    _textSub = port.incomingText.listen(
      // Forward incoming text updates to the fail-closed handler.
      (event) => unawaited(_handleIncomingText(event)),
    );
    _mediaSub = port.incomingMedia.listen(
      // Forward completed image/file batches to the fail-closed handler.
      (event) => unawaited(_handleIncomingMedia(event)),
    );
    _offerSub = port.incomingDragOffers.listen(
      // Present incoming drag promises without transferring file bodies yet.
      (offer) => unawaited(_handleIncomingDragOffer(offer)),
    );
    _dragSub = port.draggedFiles.listen(
      // Forward edge-dragged local files while the session is active.
      (paths) => unawaited(_handleDraggedFiles(paths)),
    );
  }

  /// Maximum character length allowed for plain-text clipboard sync.
  static const int maxTextChars = 256 * 1024;

  /// Maximum byte length allowed for image clipboard sync.
  static const int maxImageBytes = 32 * 1024 * 1024;

  final AppInputSharingClipboardPort _port;

  /// Interval between local clipboard sequence checks while active.
  final Duration pollInterval;

  late final StreamSubscription<ClipboardSyncEvent> _textSub;
  late final StreamSubscription<CollaborationMediaPayload> _mediaSub;
  late final StreamSubscription<DragOfferEvent> _offerSub;
  late final StreamSubscription<List<String>> _dragSub;

  Timer? _pollTimer;
  String? _peerId;
  bool _enabled = false;
  CollaborationPhase _phase = CollaborationPhase.off;
  int? _lastSeq;
  int? _lastSyncedSeq;
  bool _checking = false;
  int _session = 0;
  int _writes = 0;
  bool _pushPending = false;
  bool _closed = false;

  /// Updates the active collaboration peer, opt-in flag, and session phase.
  void updateSession({
    required String? peerId,
    required bool enabled,
    required CollaborationPhase phase,
  }) {
    final active = !_closed && peerId != null && enabled && _isActive(phase);
    if (!active) {
      _stop(phase);
      return;
    }
    final previousPhase = _phase;
    final restarting = _peerId != peerId || !_enabled || _pollTimer == null;
    _peerId = peerId;
    _enabled = true;
    _phase = phase;
    if (restarting) {
      _pollTimer?.cancel();
      _resetClipboardState();
      _pollTimer = Timer.periodic(
        pollInterval,
        // Poll OS clipboard sequence number at a low background cadence.
        (_) => unawaited(_pollLocal(pushIfUnsynced: false)),
      );
      unawaited(_initializeBaseline(_session));
      return;
    }
    if ((previousPhase == CollaborationPhase.local ||
            previousPhase == CollaborationPhase.standby) &&
        (phase == CollaborationPhase.crossing ||
            phase == CollaborationPhase.controlling)) {
      // Push pre-copied clipboard contents when control crosses onto the peer.
      unawaited(_pollLocal(pushIfUnsynced: true));
    }
  }

  /// Stops polling and clears in-memory clipboard tracking state.
  void _stop(CollaborationPhase phase) {
    _pollTimer?.cancel();
    _pollTimer = null;
    _peerId = null;
    _enabled = false;
    _phase = phase;
    _resetClipboardState();
    unawaited(_port.dismissDragOffer());
  }

  /// Invalidate in-flight reads and writes even on reconnect to the same peer.
  void _resetClipboardState() {
    _session++;
    _checking = false;
    _writes = 0;
    _pushPending = false;
    _lastSeq = null;
    _lastSyncedSeq = null;
  }

  /// Captures the local clipboard sequence at session start without overwriting
  /// the remote computer until the user copies again or crosses screens.
  Future<void> _initializeBaseline(int session) async {
    try {
      final sequence = await _port.readSequence();
      if (_session == session) _lastSeq ??= sequence;
    } catch (_) {
      // Clipboard access can transiently fail when locked by another process.
    }
  }

  /// A crossing during a read or platform write needs one fresh snapshot.
  void _drainPendingPush() {
    if (!_pushPending || _checking || _writes != 0) return;
    _pushPending = false;
    unawaited(_pollLocal(pushIfUnsynced: true));
  }

  /// Checks the local clipboard sequence and sends new text, images, or files.
  Future<void> _pollLocal({required bool pushIfUnsynced}) async {
    final peerId = _peerId;
    if (_closed || !_enabled || peerId == null) return;
    if (_checking || _writes != 0) {
      if (pushIfUnsynced) _pushPending = true;
      return;
    }
    final session = _session;
    _checking = true;
    try {
      // A missed baseline must never turn an old clipboard into a new copy.
      if (!pushIfUnsynced && _lastSeq == null) {
        await _initializeBaseline(session);
        return;
      }
      final snap = await _port.readSnapshot(
        lastSeq: pushIfUnsynced ? _lastSyncedSeq : _lastSeq,
      );
      if (_session != session || snap == null) return;
      await _syncPolledSnapshot(peerId, snap, pushIfUnsynced: pushIfUnsynced);
    } catch (_) {
      // Transient clipboard or network failures retry on the next change.
    } finally {
      if (_session == session) {
        _checking = false;
        _drainPendingPush();
      }
    }
  }

  /// Evaluates a freshly read clipboard [snap] and sends it when changed.
  Future<void> _syncPolledSnapshot(
    String peerId,
    ClipboardSnapshot snap, {
    required bool pushIfUnsynced,
  }) async {
    if (snap.unchanged) return;
    final changed = snap.seq != _lastSeq;
    final shouldPush =
        changed || (pushIfUnsynced && snap.seq != _lastSyncedSeq);
    _lastSeq = snap.seq;
    if (!shouldPush || snap.kind == ClipboardContentKind.none) return;
    final session = _session;
    final ok = await _sendSnapshot(peerId, snap);
    if (ok && _session == session && _lastSeq == snap.seq) {
      _lastSyncedSeq = snap.seq;
    }
  }

  /// Dispatches one non-empty clipboard snapshot to the matching sender path.
  Future<bool> _sendSnapshot(String peerId, ClipboardSnapshot snap) async {
    switch (snap.kind) {
      case ClipboardContentKind.text:
        final text = snap.text;
        if (text == null || text.isEmpty || text.length > maxTextChars) {
          return false;
        }
        return _port.sendText(peerId, text);
      case ClipboardContentKind.image:
        final bytes = snap.imageBytes;
        if (bytes == null || bytes.isEmpty || bytes.length > maxImageBytes) {
          return false;
        }
        return _port.sendImage(peerId, bytes);
      case ClipboardContentKind.files:
        final paths = snap.filePaths;
        if (paths == null || paths.isEmpty) return false;
        return _port.sendFiles(peerId, paths, isDrag: false);
      case ClipboardContentKind.none:
        return false;
    }
  }

  /// Offers edge-dragged files lazily so transfer starts only after drop.
  Future<void> _handleDraggedFiles(List<String> paths) async {
    final peerId = _peerId;
    if (_closed || !_enabled || peerId == null || paths.isEmpty) return;
    try {
      await _port.sendDragOffer(peerId, paths);
    } catch (_) {
      // Transient offer failures can be retried by dragging to the edge again.
    }
  }

  /// Presents an incoming drag file promise for the active peer only.
  Future<void> _handleIncomingDragOffer(DragOfferEvent offer) async {
    if (_closed ||
        !_enabled ||
        _peerId != offer.peerId ||
        offer.files.isEmpty) {
      return;
    }
    try {
      await _port.presentDragOffer(offer);
    } catch (_) {
      // Ignore transient native panel errors.
    }
  }

  /// Applies an incoming plain-text clipboard update only for the active peer.
  Future<void> _handleIncomingText(ClipboardSyncEvent event) async {
    if (_closed || !_enabled || _peerId != event.peerId) return;
    final text = event.text;
    if (text.isEmpty || text.length > maxTextChars) return;
    final session = _session;
    _writes++;
    try {
      final newSeq = await _port.writeText(text);
      if (_session == session && newSeq != null) {
        _lastSeq = newSeq;
        _lastSyncedSeq = newSeq;
      }
    } catch (_) {
      // Ignore transient OS clipboard lock failures without crashing.
    } finally {
      if (_session == session) {
        _writes--;
        _drainPendingPush();
      }
    }
  }

  /// Applies a completed incoming image or file batch to the local clipboard.
  Future<void> _handleIncomingMedia(CollaborationMediaPayload event) async {
    if (_closed ||
        !_enabled ||
        _peerId != event.peerId ||
        event.paths.isEmpty) {
      return;
    }
    final session = _session;
    _writes++;
    try {
      int? newSeq;
      if (event.kind == ClipboardContentKind.image) {
        final file = File(event.paths.first);
        final size = await file.length();
        if (_session != session || size <= 0 || size > maxImageBytes) return;
        final bytes = await file.readAsBytes();
        if (_session != session ||
            bytes.isEmpty ||
            bytes.length > maxImageBytes) {
          return;
        }
        newSeq = await _port.writeImage(bytes);
      } else if (event.kind == ClipboardContentKind.files) {
        newSeq = await _port.writeFiles(event.paths);
      }
      if (_session == session && newSeq != null) {
        _lastSeq = newSeq;
        _lastSyncedSeq = newSeq;
      }
    } catch (_) {
      // Ignore transient filesystem or OS clipboard lock failures.
    } finally {
      if (_session == session) {
        _writes--;
        _drainPendingPush();
      }
    }
  }

  /// Returns `true` when [phase] represents an active collaboration session.
  static bool _isActive(CollaborationPhase phase) =>
      phase == CollaborationPhase.local ||
      phase == CollaborationPhase.crossing ||
      phase == CollaborationPhase.controlling ||
      phase == CollaborationPhase.receiving ||
      phase == CollaborationPhase.standby;

  /// Releases timers, subscriptions, and in-memory clipboard references.
  Future<void> close() async {
    _closed = true;
    _stop(CollaborationPhase.off);
    await Future.wait([
      _textSub.cancel(),
      _mediaSub.cancel(),
      _offerSub.cancel(),
      _dragSub.cancel(),
    ]);
  }
}
