// Shared settings stay scoped to an existing, locally authorized pairing.
part of 'input_sharing_coordinator.dart';

const _maxRevision = 9007199254740991;

final class _Authorization {
  const _Authorization(
    this.peerId,
    this.pairing,
    this.layout, [
    this.revision = 0,
  ]);
  final int revision;
  final String peerId;
  final String pairing;
  final InputSharingLayout layout;

  /// Stores the layout together with the peer and pairing it was approved for.
  String encode() => jsonEncode({
    'peer': peerId,
    'pairing': pairing,
    'layout': layout.toJson(),
    'revision': revision,
  });

  /// Rejects malformed, oversized or incomplete saved grants.
  static _Authorization? decode(String? value) {
    if (value == null || value.length > 2048) return null;
    try {
      final json = jsonDecode(value);
      if (json is! Map<String, dynamic>) return null;
      final peer = json['peer'];
      final pairing = json['pairing'];
      final layout = InputSharingLayout.fromJson(json['layout']);
      if (peer is! String ||
          peer.isEmpty ||
          peer.length > 128 ||
          pairing is! String ||
          pairing.isEmpty ||
          pairing.length > 128 ||
          layout == null) {
        return null;
      }
      final revision = json['revision'] ?? 0;
      if (revision is! int || revision < 0 || revision > _maxRevision) {
        return null;
      }
      return _Authorization(peer, pairing, layout, revision);
    } on FormatException {
      return null;
    }
  }
}

extension _SharedLayout on _Authorization {
  /// Omit display IDs, shortcuts, clipboard consent and pairing credentials.
  Map<String, int> get shared => {
    'revision': revision,
    'edge': layout.edge.index,
    'low': layout.low,
    'high': layout.high,
    'edgeMapping': layout.edgeMapping.index,
    'pollingRateHz': layout.pollingRateHz,
  };

  /// Preserve a received version across local-only changes and reconnects.
  _Authorization edited(InputSharingLayout next) {
    final same =
        layout.edge == next.edge &&
        layout.span == next.span &&
        layout.edgeMapping == next.edgeMapping &&
        layout.pollingRateHz == next.pollingRateHz;
    final now = DateTime.now().microsecondsSinceEpoch;
    final version = same ? revision : (now > revision ? now : revision + 1);
    return _Authorization(peerId, pairing, next, version);
  }

  /// Move the local crossing point without changing shared fields or saving a fallback.
  _Authorization onDisplay(String displayId) {
    if (layout.displayId == displayId) return this;
    return edited(
      InputSharingLayout(
        displayId: displayId,
        edge: layout.edge,
        span: layout.span,
        options: layout.options,
      ),
    );
  }

  /// Mirror the shared edge and its overlap, retaining all local-only choices.
  _Authorization? mirrored(Map<String, int> data) {
    final version = data['revision'];
    if (data.length != 6 ||
        !data.keys.toSet().containsAll(shared.keys) ||
        version == null ||
        version <= 0 ||
        version >= _maxRevision) {
      return null;
    }
    final source = InputSharingLayout.fromJson({...layout.toJson(), ...data});
    if (source == null) return null;
    final opposite = switch (source.edge) {
      InputSharingEdge.left => InputSharingEdge.right,
      InputSharingEdge.right => InputSharingEdge.left,
      InputSharingEdge.top => InputSharingEdge.bottom,
      InputSharingEdge.bottom => InputSharingEdge.top,
    };
    final next = InputSharingLayout(
      displayId: layout.displayId,
      edge: opposite,
      span: (low: 65535 - source.high, high: 65535 - source.low),
      options: source.options,
    );
    return _Authorization(peerId, pairing, next, version);
  }
}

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

  /// Apply a layout deferred while the previous session owned the desktop.
  void _applyDeferred() {
    if (_closed ||
        !_deferred ||
        InputSharingCoordinator._isActivePhase(_phase)) {
      return;
    }
    _deferred = false;
    unawaited(restore());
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
    return saved.onDisplay(displays.first.id);
  }

  /// Keep the active target visible even if the user manually chose the built-in panel.
  _Authorization _visibleTarget(
    _Authorization saved,
    List<InputSharingDisplay> displays,
  ) {
    final active = _owner;
    if (active != null &&
        active.peerId == saved.peerId &&
        active.pairing == saved.pairing &&
        displays.any((screen) => screen.id == active.layout.displayId)) {
      return saved.onDisplay(active.layout.displayId);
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
    if (!screens.any((screen) => screen.id == next.layout.displayId)) {
      return false;
    }
    return _attach(next, autoKick: autoKick);
  }
}

/// Exposes only validated, peer-scoped layout changes to the LAN adapter.
extension InputSharingLayoutSync on InputSharingCoordinator {
  /// Grant creation never copies a previous peer's version or settings.
  Future<_Authorization> _editedGrant(
    String id,
    String pairing,
    InputSharingLayout layout,
  ) async {
    final previous = await _saved();
    if (previous == null ||
        previous.peerId != id ||
        previous.pairing != pairing) {
      return _Authorization(id, pairing, layout);
    }
    return previous.edited(layout);
  }

  /// Deliver after local persistence and retry saved revisions before connecting.
  Future<InputSharingResult> _publishSaved(InputSharingResult result) async {
    final grant = _owner;
    final send = sendLayout;
    if (result != InputSharingResult.ok ||
        grant == null ||
        grant.revision == 0 ||
        send == null ||
        _closed) {
      return result;
    }
    try {
      if (!await send(
        grant.peerId,
        grant.pairing,
        grant.shared,
      ).timeout(const Duration(seconds: 4))) {
        _record(InputLogEvent.layoutUnavailable);
      } else {
        _record(InputLogEvent.layoutSent);
      }
    } on Object {
      _record(InputLogEvent.layoutFailed);
    }
    return result;
  }

  /// Accept an update only for the still-authorized desktop. Never echo it.
  Future<bool> receiveLayout(String peerId, Map<String, int> data) =>
      _serial(() async {
        if (_closed) return false;
        final saved = await _saved();
        if (saved == null ||
            saved.peerId != peerId ||
            await _backend.pairing(peerId, activate: false) != saved.pairing) {
          return false;
        }
        final next = saved.mirrored(data);
        if (next == null || _closed) return false;
        if (next.revision <= saved.revision) {
          return next.revision == saved.revision && next.layout == saved.layout;
        }
        await _backend.save(next.encode());
        if (_closed) return false;
        if (InputSharingCoordinator._isActivePhase(_phase) ||
            _pairingIntent != null) {
          _deferred = true;
        } else if (!await _attachSaved(next)) {
          _scheduleRecovery();
        }
        _record(InputLogEvent.layoutReceived);
        _notifyLayout();
        return true;
      });
}
