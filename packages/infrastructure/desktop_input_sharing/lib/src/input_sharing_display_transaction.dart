// Manages apply/confirm/auto-revert local OS display arrangement transactions
// with session suspend, preview re-attach, reconnect, and post-confirm peer sync.
part of 'input_sharing_coordinator.dart';

/// Confirmation window before an unconfirmed OS display change auto-reverts.
const Duration _displayRevertTimeout = Duration(seconds: 15);

/// Maximum polls while waiting for OS bounds to reflect a display write.
const int _displaySettleAttempts = 15;

/// Delay between OS display settle polls.
const Duration _displaySettleInterval = Duration(milliseconds: 100);

/// Corner margin matching native `Layout::usable()` crossing checks.
const int _usableCornerMarginPx = 10;

/// Internal snapshot of an active, unconfirmed local display transaction.
final class _PendingDisplayTx {
  /// Creates a transaction snapshot captured prior to an OS display write.
  const _PendingDisplayTx({
    required this.peerId,
    required this.expiresAt,
    required this.prior,
    required this.preview,
  });

  final String peerId;
  final DateTime expiresAt;
  final ({
    List<InputDisplayOrigin> origins,
    _Authorization? owner,
    bool slotAttached,
    bool wasActive,
    bool wasKeepAlivePaused,
  })
  prior;
  final ({InputSharingLayout? layout, String? grantPeerId, bool layoutChanged})
  preview;

  /// Public read-only projection exposed to settings routes.
  PendingDisplayArrangement get publicState => (
    peerId: peerId,
    expiresAt: expiresAt,
    layoutChanged: preview.layoutChanged,
    previewLayout: preview.layout,
  );
}

/// Returns `true` when [edge] of `displays[index]` is fully covered by others.
bool _isNativeEdgeBlocked(
  List<InputSharingDisplay> displays,
  int index,
  InputSharingEdge edge,
) {
  final target = displays[index];
  final right = target.x + target.width - 1;
  final bottom = target.y + target.height - 1;
  final vertical =
      edge == InputSharingEdge.left || edge == InputSharingEdge.right;
  final start = (vertical ? target.y : target.x) + _usableCornerMarginPx;
  final end = (vertical ? bottom : right) - _usableCornerMarginPx;
  if (start > end) return true;
  final outside = switch (edge) {
    InputSharingEdge.left => target.x - 1,
    InputSharingEdge.right => right + 1,
    InputSharingEdge.top => target.y - 1,
    InputSharingEdge.bottom => bottom + 1,
  };
  var segments = <({int start, int end})>[(start: start, end: end)];
  for (var i = 0; i < displays.length && segments.isNotEmpty; i++) {
    if (i == index) continue;
    final other = displays[i];
    final otherRight = other.x + other.width - 1;
    final otherBottom = other.y + other.height - 1;
    final hits = vertical
        ? outside >= other.x && outside <= otherRight
        : outside >= other.y && outside <= otherBottom;
    if (!hits) continue;
    final cutStart = vertical ? other.y : other.x;
    final cutEnd = vertical ? otherBottom : otherRight;
    final next = <({int start, int end})>[];
    for (final seg in segments) {
      if (cutEnd < seg.start || cutStart > seg.end) {
        next.add(seg);
      } else {
        if (cutStart > seg.start) {
          next.add((start: seg.start, end: cutStart - 1));
        }
        if (cutEnd < seg.end) {
          next.add((start: cutEnd + 1, end: seg.end));
        }
      }
    }
    segments = next;
  }
  return segments.isEmpty;
}

/// Keeps [current] when still exposed, or selects the nearest usable edge.
InputSharingLayout _resolvePostMoveLayout(
  List<InputSharingDisplay> displays,
  InputSharingLayout current,
) {
  final index = displays.indexWhere((entry) => entry.id == current.displayId);
  if (index >= 0 && !_isNativeEdgeBlocked(displays, index, current.edge)) {
    return current;
  }
  final edgeOrder = [
    current.edge,
    InputSharingEdge.right,
    InputSharingEdge.left,
    InputSharingEdge.top,
    InputSharingEdge.bottom,
  ];
  if (index >= 0) {
    for (final edge in edgeOrder) {
      if (!_isNativeEdgeBlocked(displays, index, edge)) {
        return InputSharingLayout(
          displayId: current.displayId,
          edge: edge,
          options: current.options,
        );
      }
    }
  }
  for (var i = 0; i < displays.length; i++) {
    for (final edge in edgeOrder) {
      if (!_isNativeEdgeBlocked(displays, i, edge)) {
        return InputSharingLayout(
          displayId: displays[i].id,
          edge: edge,
          options: current.options,
        );
      }
    }
  }
  return current;
}

/// Checks whether live OS [displays] match every target origin in [targets].
bool _originsMatch(
  List<InputSharingDisplay> displays,
  List<InputDisplayOrigin> targets,
) {
  if (displays.length != targets.length) return false;
  final byId = {for (final d in displays) d.id: d};
  for (final target in targets) {
    final live = byId[target.id];
    if (live == null || live.x != target.x || live.y != target.y) return false;
  }
  return true;
}

/// Coordinates local OS display arrangement transactions on the serial queue.
extension _DisplayTransactions on InputSharingCoordinator {
  /// Polls `_backend.displays()` briefly until OS bounds reflect [targets].
  Future<List<InputSharingDisplay>> _waitForDisplayOrigins(
    List<InputDisplayOrigin> targets,
  ) async {
    var live = await _backend.displays();
    for (var i = 0; i < _displaySettleAttempts; i++) {
      if (_closed || _originsMatch(live, targets)) return live;
      await Future<void>.delayed(_displaySettleInterval);
      live = await _backend.displays();
    }
    return live;
  }

  /// Cancels any active 15-second auto-revert timer.
  void _cancelDisplayRevertTimer() {
    _displayRevertTimer?.cancel();
    _displayRevertTimer = null;
  }

  /// Re-attaches [grant] silently and resumes the peer session if [wasActive].
  Future<void> _restoreSlotAfterWrite(
    _Authorization? grant,
    bool slotAttached,
    bool wasActive,
    bool wasKeepAlivePaused,
  ) async {
    _keepAlivePaused = wasKeepAlivePaused;
    if (!slotAttached || grant == null || _closed) return;
    if (!await _backend.permitted()) return;
    final attached = await _attach(grant);
    if (!attached || !wasActive || _closed) return;
    await _resumeAfterDisplayChange();
  }

  /// Applies [targets] to the local OS, temporarily suspending any live session
  /// and arming a 15-second auto-revert timer until explicitly confirmed.
  Future<DisplayArrangementOutcome> _applyDisplayArrangement(
    String peerId,
    List<InputDisplayOrigin> targets,
  ) => _serial(() async {
    if (_closed || _pendingDisplay != null) {
      return DisplayArrangementOutcome.failed;
    }
    if (!await _backend.canArrangeDisplays()) {
      return DisplayArrangementOutcome.unsupported;
    }
    final previousDisplays = await _backend.displays();
    final previousOrigins = [
      for (final d in previousDisplays)
        (id: d.id, x: d.x, y: d.y, width: d.width, height: d.height),
    ];
    final previousOwner = _owner;
    final previousSaved = await _saved();
    final slotAttached = _slot != null;
    final wasActive = InputSharingCoordinator._isActivePhase(_phase);
    final wasKeepAlivePaused = _keepAlivePaused;

    _suppressFailure = true;
    try {
      _cancelKeepAlive();
      _cancelRecovery();
      if (slotAttached) await _release();
      final outcome = await _backend.applyDisplayArrangement(targets);
      if (outcome != DisplayArrangementOutcome.ok) {
        await _restoreSlotAfterWrite(
          previousOwner,
          slotAttached,
          wasActive,
          wasKeepAlivePaused,
        );
        return outcome;
      }
      final settled = await _waitForDisplayOrigins(targets);
      final baseGrant = previousOwner ?? previousSaved;
      final baseLayout = baseGrant?.layout;
      final previewLayout = baseLayout == null
          ? null
          : _resolvePostMoveLayout(settled, baseLayout);
      final layoutChanged =
          baseLayout != null &&
          previewLayout != null &&
          previewLayout != baseLayout;
      final previewGrant = baseGrant != null && previewLayout != null
          ? _Authorization(
              baseGrant.peerId,
              baseGrant.pairing,
              previewLayout,
              baseGrant.meta,
            )
          : null;
      // Always arm the 15-second confirm/revert transaction whenever the OS
      // write succeeds—even before any peer grant is saved—so native rollback
      // state never leaks and accidental bad layouts always auto-revert.
      _pendingDisplay = _PendingDisplayTx(
        peerId: peerId,
        expiresAt: DateTime.now().add(_displayRevertTimeout),
        prior: (
          origins: previousOrigins,
          owner: previousOwner,
          slotAttached: slotAttached,
          wasActive: wasActive,
          wasKeepAlivePaused: wasKeepAlivePaused,
        ),
        preview: (
          layout: previewLayout,
          grantPeerId: baseGrant?.peerId,
          layoutChanged: layoutChanged,
        ),
      );
      _cancelDisplayRevertTimer();
      _displayRevertTimer = Timer(_displayRevertTimeout, () {
        if (!_closed && _pendingDisplay != null) {
          unawaited(
            InputSharingCoordinator._ignore(revertDisplayArrangement()),
          );
        }
      });
      await _restoreSlotAfterWrite(
        previewGrant,
        slotAttached,
        wasActive,
        wasKeepAlivePaused,
      );
      _notifyChanged();
      return DisplayArrangementOutcome.ok;
    } finally {
      _suppressFailure = false;
    }
  });

  /// Confirms the pending local OS arrangement, persisting and syncing any
  /// auto-reassigned crossing edge to the peer over the existing E2EE channel.
  Future<bool> _confirmDisplayArrangement(String peerId) async {
    final result = await _serial<({bool confirmed, bool shouldPublish})>(
      () async {
        final pending = _pendingDisplay;
        if (pending == null || pending.peerId != peerId) {
          return (confirmed: false, shouldPublish: false);
        }
        _cancelDisplayRevertTimer();
        final confirmed = await _backend.confirmDisplayArrangement();
        _pendingDisplay = null;
        if (!confirmed) {
          _notifyChanged();
          return (confirmed: false, shouldPublish: false);
        }
        final nextLayout = pending.preview.layout;
        final targetPeerId = pending.preview.grantPeerId;
        if (!pending.preview.layoutChanged ||
            nextLayout == null ||
            targetPeerId == null) {
          _notifyChanged();
          return (confirmed: true, shouldPublish: false);
        }
        final saved = await _saved();
        final active = _owner;
        // Compare against the persisted pre-preview grant owned by targetPeerId
        // so an auto-reassigned edge always bumps revision and publishes cleanly.
        final target = (saved != null && saved.peerId == targetPeerId)
            ? saved
            : (active != null && active.peerId == targetPeerId ? active : null);
        if (target == null) {
          _notifyChanged();
          return (confirmed: true, shouldPublish: false);
        }
        final localSize = await _resolveLocalDisplaySize(nextLayout.displayId);
        final updated = target.edited(nextLayout, localDisplay: localSize);
        await _backend.save(updated.encode());
        if (_owner?.peerId == targetPeerId) _owner = updated;
        _notifyChanged();
        return (confirmed: true, shouldPublish: true);
      },
    );
    if (result.shouldPublish) await _publishSaved(InputSharingResult.ok);
    return result.confirmed;
  }

  /// Reverts the unconfirmed OS display arrangement and restores prior sharing.
  Future<DisplayArrangementOutcome> _revertDisplayArrangement() =>
      _serial(() async {
        _cancelDisplayRevertTimer();
        final pending = _pendingDisplay;
        if (pending == null) return _backend.revertDisplayArrangement();
        _suppressFailure = true;
        try {
          _cancelKeepAlive();
          _cancelRecovery();
          if (_slot != null) await _release();
          final outcome = await _backend.revertDisplayArrangement();
          _pendingDisplay = null;
          if (outcome == DisplayArrangementOutcome.ok) {
            await _waitForDisplayOrigins(pending.prior.origins);
          }
          await _restoreSlotAfterWrite(
            pending.prior.owner,
            pending.prior.slotAttached,
            pending.prior.wasActive,
            pending.prior.wasKeepAlivePaused,
          );
          _notifyChanged();
          return outcome;
        } finally {
          _suppressFailure = false;
        }
      });

  /// Best-effort native rollback executed when shutting down unconfirmed.
  Future<void> _revertPendingOnShutdown() async {
    _cancelDisplayRevertTimer();
    if (_pendingDisplay == null) return;
    _pendingDisplay = null;
    try {
      await _backend.revertDisplayArrangement();
    } catch (_) {
      // Shutdown must continue releasing slots and subscriptions.
    }
  }
}
