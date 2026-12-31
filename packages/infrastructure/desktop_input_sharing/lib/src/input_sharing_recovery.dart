// Slot status polling, hot-plug recovery, and deferred layout application for
// desktop input sharing.
part of 'input_sharing_coordinator.dart';

/// Maximum consecutive `status` channel timeouts tolerated before tearing
/// down a live slot (covers transient UI-thread modal menus on desktop).
const int _maxStatusTimeouts = 3;

/// Select the actual monitor and recover the authorized slot after desktop changes.
extension _DisplayRecovery on InputSharingCoordinator {
  /// Polls once at a time and recovers a lost or unresponsive native slot.
  void _poll() {
    if (_closed || _polling) return;
    _polling = true;
    // Serialize with user actions so an intentional stop cannot race a poll.
    unawaited(
      InputSharingCoordinator._ignore(
        _serial(_checkSlot).whenComplete(() => _polling = false),
      ),
    );
  }

  /// Distinguishes a dropped connection from loss of the desktop adapter.
  Future<void> _checkSlot() async {
    final slot = _slot;
    if (_closed || slot == null) return;
    var failure = InputSharingFailure.desktop;
    try {
      final phase = await slot.phase().timeout(const Duration(seconds: 2));
      if (_closed) return;
      _statusTimeouts = 0;
      if (phase != InputSharingPhase.off) {
        await _applyLivePhase(slot, phase);
        return;
      }
      _record(InputLogEvent.slotClosed);
    } on TimeoutException {
      if (_closed || slot != _slot) return;
      _statusTimeouts++;
      if (_statusTimeouts < _maxStatusTimeouts) return;
      _statusTimeouts = 0;
      failure = InputSharingFailure.status;
      _record(InputLogEvent.statusFailed);
    } catch (_) {
      _statusTimeouts = 0;
      failure = InputSharingFailure.status;
      _record(InputLogEvent.statusFailed);
    }
    await _handleClosedSlot(slot, failure);
  }

  /// Requires system access and a currently connected target display.
  Future<InputSharingResult> _validateLayout(InputSharingLayout layout) async {
    if (_closed) return InputSharingResult.unavailable;
    if (!await _backend.permitted()) return InputSharingResult.permission;
    final screens = await _backend.displays();
    return screens.any((entry) => entry.id == layout.displayId)
        ? InputSharingResult.ok
        : InputSharingResult.layout;
  }

  /// Only a confirmed display change may resume a previously active session.
  Future<void> _handleClosedSlot(
    InputSharingSlot slot,
    InputSharingFailure failure,
  ) async {
    if (slot != _slot || _closed) return;
    final active = InputSharingCoordinator._isActivePhase(_phase);
    final silentRecovery = _shouldKeepAlive;
    final switching =
        failure == InputSharingFailure.desktop && slot.displayChanged;
    final owner = _owner;
    if (active && switching && owner != null) {
      _resumeDisplay = (
        peerId: owner.peerId,
        pairing: owner.pairing,
        age: Stopwatch()..start(),
      );
    } else {
      _resumeDisplay = null;
    }
    try {
      await _release();
    } catch (_) {
      _record(InputLogEvent.closeFailed);
    }
    if (_closed) return;
    if (active && !switching && !silentRecovery && !_suppressFailure) {
      onFailure?.call(failure);
    }
    // Arm retries before recovery so a transient backend error cannot stop them.
    _scheduleRecovery();
    await _recoverSaved();
    _syncKeepAliveTray();
  }

  /// Apply a layout deferred while the session was mid-handshake or holding
  /// remote input controls.
  void _applyDeferred() {
    if (_closed ||
        !_deferred ||
        InputSharingCoordinator._holdsRemoteControls(_phase) ||
        _pairingIntent != null) {
      return;
    }
    _deferred = false;
    if (InputSharingCoordinator._isConnectedPhase(_phase)) {
      unawaited(
        InputSharingCoordinator._ignore(
          _serial<void>(() async {
            if (_closed ||
                InputSharingCoordinator._holdsRemoteControls(_phase)) {
              _deferred = true;
              return;
            }
            final saved = await _saved();
            if (saved == null || _closed) return;
            await _reloadConnectedSlot(saved);
          }),
        ),
      );
      return;
    }
    unawaited(restore());
  }

  /// Cancels any pending post-layout connection resume timer and flag.
  void _cancelPendingResume() {
    _resumeTimer?.cancel();
    _resumeTimer = null;
    _resumePending = false;
  }

  /// Schedules periodic retries to re-establish a session that was connected
  /// before an incoming layout reload hit a transient route failure.
  void _schedulePendingResume() {
    if (_closed ||
        _keepAlivePaused ||
        !_resumePending ||
        _resumeTimer != null) {
      return;
    }
    _resumeTimer = Timer.periodic(schedule.reattachInterval, (_) {
      if (_closed || _keepAlivePaused || !_resumePending) {
        _cancelPendingResume();
        return;
      }
      unawaited(InputSharingCoordinator._ignore(_attemptPendingResume()));
    });
  }

  /// Attempts to re-establish the connection on the already-applied slot.
  Future<void> _attemptPendingResume() => _serial(() async {
    if (_closed || _keepAlivePaused || !_resumePending) return;
    if (InputSharingCoordinator._isActivePhase(_phase)) {
      _cancelPendingResume();
      return;
    }
    final result = await _resumeAfterDisplayChange();
    if (result == InputSharingResult.ok ||
        result == InputSharingResult.trust ||
        result == InputSharingResult.unavailable) {
      _cancelPendingResume();
    }
  });

  /// Re-attaches [next] onto a live idle session (`local`/`standby`) and
  /// resumes the peer connection without surfacing a transient disconnect error.
  ///
  /// Distinguishes layout application from connection recovery: returns `true`
  /// only when both [next] is attached AND the prior connection resumed.
  Future<bool> _reloadConnectedSlot(_Authorization next) async {
    if (_closed) return false;
    _suppressFailure = true;
    try {
      if (!_isLayoutApplied(next) && !await _attachSaved(next)) {
        _deferred = true;
        _scheduleRecovery();
        return false;
      }
      final resumed = await _resumeAfterDisplayChange();
      if (resumed == InputSharingResult.ok) {
        _cancelPendingResume();
        return true;
      }
      _resumePending = true;
      _schedulePendingResume();
      return false;
    } finally {
      _suppressFailure = false;
    }
  }

  /// Retries the saved grant after display or desktop changes close the slot.
  void _scheduleRecovery() {
    if (_closed || _slot != null || _recoveryTimer != null) return;
    _recoveryTimer = Timer.periodic(schedule.reattachInterval, (_) {
      if (_closed || _recovering || _slot != null) return;
      _recovering = true;
      // Retry only after the previous recovery operation has finished.
      final attempt = _serial(_recoverSaved);
      unawaited(
        InputSharingCoordinator._ignore(
          attempt.whenComplete(() => _recovering = false),
        ),
      );
    });
    _syncKeepAliveTray();
  }

  /// Cancels any pending hot-plug recovery timer.
  void _cancelRecovery() {
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
    _resumeDisplay = null;
  }

  /// Attempts to re-attach the saved authorization when its display is ready.
  Future<void> _recoverSaved() async {
    if (_closed || _slot != null) return _cancelRecovery();
    final saved = await _saved();
    if (saved == null) return _cancelRecovery();
    _savedPeerId = saved.peerId;
    if (await _backend.pairing(saved.peerId, activate: true) != saved.pairing) {
      await _invalidate(saved.peerId);
      return;
    }
    final resume = _resumeDisplay;
    if (!await _attachSaved(saved, autoKick: resume == null)) return;
    if (_closed ||
        resume == null ||
        resume.peerId != saved.peerId ||
        resume.pairing != saved.pairing) {
      return;
    }
    // Reuse the normal two-second reattach cadence, but never redial long after
    // a dock was removed or the desktop became unavailable.
    if (resume.age.elapsed >= const Duration(seconds: 10)) {
      if (!_shouldKeepAlive) onFailure?.call(InputSharingFailure.connection);
      return;
    }
    final result = await _resumeAfterDisplayChange();
    if (_closed || result != InputSharingResult.route) return;
    // A dock's network interface can lag behind the display. Leave an incoming
    // connection alone, otherwise refresh both the adapter and the local routes.
    if (await _slot?.phase() != InputSharingPhase.ready) return;
    await _release();
    _resumeDisplay = resume;
    _scheduleRecovery();
  }

  /// macOS returns the preferred external first, or its remaining laptop panel.
  /// Explicit edits and all other platforms still require the chosen display.
  _Authorization _automaticTarget(
    _Authorization saved,
    List<InputSharingDisplay> displays,
  ) {
    if (defaultTargetPlatform != TargetPlatform.macOS || displays.isEmpty) {
      return saved;
    }
    return saved.onDisplay(
      displays.first.id,
      localDisplay: inputDisplayPhysicalSizeMm(displays.first),
    );
  }

  /// Keep the active target visible even if the user manually chose the built-in panel.
  _Authorization _visibleTarget(
    _Authorization saved,
    List<InputSharingDisplay> displays,
  ) {
    final active = _owner;
    if (active != null &&
        active.peerId == saved.peerId &&
        active.pairing == saved.pairing) {
      for (final screen in displays) {
        if (screen.id == active.layout.displayId) {
          return saved.onDisplay(
            active.layout.displayId,
            localDisplay: inputDisplayPhysicalSizeMm(screen),
          );
        }
      }
    }
    return _automaticTarget(saved, displays);
  }

  /// Resolve the local target anew at startup and after native slot loss.
  Future<bool> _attachSaved(
    _Authorization saved, {
    bool autoKick = false,
  }) async {
    if (_closed || !await _backend.permitted()) {
      _resumeDisplay = null;
      return false;
    }
    final screens = await _backend.displays(preferred: saved.layout.displayId);
    final next = _automaticTarget(saved, screens);
    InputSharingDisplay? matched;
    for (final screen in screens) {
      if (screen.id == next.layout.displayId) {
        matched = screen;
        break;
      }
    }
    if (matched == null) return false;
    final liveSize = inputDisplayPhysicalSizeMm(matched);
    final sizeChanged =
        next.syncedLocalDisplay != null && next.syncedLocalDisplay != liveSize;
    final attached = await _attach(next, autoKick: autoKick);
    if (attached && sizeChanged && sendLayout != null) {
      unawaited(
        InputSharingCoordinator._ignore(
          _advertiseLocalDisplaySize(next, liveSize),
        ),
      );
    }
    return attached;
  }
}
