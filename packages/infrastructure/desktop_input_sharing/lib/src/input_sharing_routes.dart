// Orders desktop connection attempts without carrying input across sessions.
part of 'input_sharing_coordinator.dart';

enum _Launch { manual, background, choose }

extension _InputRoutes on InputSharingCoordinator {
  /// The authorized receiver can accept a connection even without IP discovery.
  Future<void> _configureListener(InputSharingSlot slot) async {
    final enabled = _backend.priority != InputSharingRoute.lanOnly;
    if (_listening == enabled) return;
    if (enabled || _listening == true) await slot.enableBluetooth(enabled);
    _listening = enabled;
  }

  /// Keep HTTPS I/O off the serial control queue. The radio issues tickets
  /// only on the initiating side and backs off after each pass.
  void _pollCandidate(InputSharingSlot slot, InputSharingPhase phase) {
    final grant = _owner;
    if (_probe != null ||
        !bluetoothEnabled ||
        grant == null ||
        phase == InputSharingPhase.connecting ||
        !InputSharingCoordinator._isActivePhase(phase)) {
      return;
    }
    final candidate = slot.nextCandidate();
    if (candidate == null) return;
    final token = Object();
    _probe = token;
    unawaited(
      InputSharingCoordinator._ignore(
        _verifyCandidate(slot, grant, candidate, token),
      ),
    );
  }

  /// Stop, revoke and slot replacement invalidate a pending preflight.
  Future<void> _verifyCandidate(
    InputSharingSlot slot,
    _Authorization grant,
    InputLanCandidate candidate,
    Object token,
  ) async {
    /// Revalidate before applying either the endpoint or the verified ticket.
    bool isCurrent() =>
        !_closed &&
        bluetoothEnabled &&
        _probe == token &&
        slot == _slot &&
        grant == _owner;

    try {
      final verified = await _backend.prepareDirect(
        grant.peerId,
        grant.pairing,
        candidate: candidate,
        isCurrent: isCurrent,
      );
      if (verified && isCurrent()) {
        slot.verified(candidate.ticket);
      }
    } finally {
      if (_probe == token) _probe = null;
    }
  }

  /// Keep the native dialog outside the serial queue so revocation, shutdown
  /// and status checks are never queued behind an unanswered user prompt.
  Future<InputSharingResult> _requestStart(
    String peerId,
    InputSharingLayout layout,
    _Launch launch,
  ) async {
    final intent = Object();
    Future<BluetoothPreparation>? pending;
    final prepared = await _serial(() async {
      if (launch == _Launch.choose && !bluetoothEnabled) {
        return InputSharingResult.unavailable;
      }
      final result = await _prepareStart(peerId, layout);
      if (result == InputSharingResult.ok) _starting = intent;
      return result;
    });
    if (prepared != InputSharingResult.ok) return prepared;
    final approved = _owner;
    await _publishSaved(prepared);
    final result = await _serial(() async {
      final ready = _afterLayoutSync(intent, approved);
      if (ready != InputSharingResult.ok) return ready;
      final slot = _slot!;
      await _configureListener(slot);
      final choose = launch == _Launch.choose;
      if (!choose) {
        final direct = await _begin(_owner!, slot, false);
        if (direct == InputSharingResult.ok) {
          _fallbackRadio = bluetoothEnabled ? true : null;
          return direct;
        }
        if (direct != InputSharingResult.route || !bluetoothEnabled) {
          return direct;
        }
        if (launch == _Launch.background) return _begin(_owner!, slot, true);
      }
      if (_closed || !bluetoothEnabled) return InputSharingResult.unavailable;
      _pairingIntent = intent;
      pending = _prepareRadio(slot, choose);
      return InputSharingResult.ok;
    });
    if (pending == null) return result;
    final outcome = await pending!;
    return _serial(
      () => _finishPairing(intent, outcome, launch == _Launch.choose),
    );
  }

  /// Only the original request may continue after a network round trip.
  InputSharingResult _afterLayoutSync(Object intent, _Authorization? approved) {
    if (_starting != intent) return InputSharingResult.unavailable;
    _starting = null;
    if (_closed || approved == null || _owner != approved || _slot == null) {
      return InputSharingResult.unavailable;
    }
    if (_pairingIntent != null ||
        InputSharingCoordinator._isActivePhase(_phase)) {
      return InputSharingResult.busy;
    }
    return InputSharingResult.ok;
  }

  /// Unexpected channel failures must not leave future starts permanently busy.
  Future<BluetoothPreparation> _prepareRadio(
    InputSharingSlot slot,
    bool choose,
  ) async {
    try {
      return await slot.prepareBluetooth(choose: choose);
    } on Object {
      return BluetoothPreparation.failed;
    }
  }

  /// Discard stale completions and recheck the grant before any native dial.
  Future<InputSharingResult> _finishPairing(
    Object intent,
    BluetoothPreparation outcome,
    bool explicit,
  ) async {
    if (_closed || _pairingIntent != intent) {
      return InputSharingResult.unavailable;
    }
    _pairingIntent = null;
    if (!bluetoothEnabled || _slot == null || _owner == null) {
      return InputSharingResult.unavailable;
    }
    if (InputSharingCoordinator._isActivePhase(_phase)) {
      return InputSharingResult.busy;
    }
    if (outcome == BluetoothPreparation.cancelled) {
      return InputSharingResult.cancelled;
    }
    if (!explicit) {
      if (outcome == BluetoothPreparation.failed) {
        return InputSharingResult.pairing;
      }
      return _begin(
        _owner!,
        _slot!,
        true,
        selected: outcome == BluetoothPreparation.selected,
      );
    }
    if (outcome == BluetoothPreparation.failed) {
      final result = await _begin(_owner!, _slot!, false);
      return result == InputSharingResult.route
          ? InputSharingResult.pairing
          : result;
    }
    return _startPreferred(
      _owner!,
      _slot!,
      selected: outcome == BluetoothPreparation.selected,
    );
  }

  /// Reconnect only the active peer displaced by a screen change. No system picker.
  Future<InputSharingResult> _resumeAfterDisplayChange() async {
    final grant = _owner;
    final slot = _slot;
    if (_closed || grant == null || slot == null) {
      return InputSharingResult.unavailable;
    }
    var result = await _begin(grant, slot, false);
    if (result == InputSharingResult.ok && bluetoothEnabled) {
      _fallbackRadio = true;
    } else if (result == InputSharingResult.route && bluetoothEnabled) {
      result = await _begin(grant, slot, true);
    }
    return result;
  }

  /// Remember the second choice only until the first handshake succeeds.
  Future<InputSharingResult> _startPreferred(
    _Authorization grant,
    InputSharingSlot slot, {
    bool selected = false,
  }) async {
    _fallbackRadio = false;
    final result = await _begin(grant, slot, true, selected: selected);
    if (result == InputSharingResult.route && await _tryFallback(slot)) {
      return InputSharingResult.ok;
    }
    if (result != InputSharingResult.ok) _fallbackRadio = null;
    return result;
  }

  /// Check consent again before changing the transport of an initial attempt.
  Future<bool> _tryFallback(InputSharingSlot slot) async {
    final next = _fallbackRadio;
    _fallbackRadio = null;
    final grant = _owner;
    if (_closed || next == null || grant == null) return false;
    return await _begin(grant, slot, next) == InputSharingResult.ok;
  }

  /// LAN keeps its pinned HTTPS preflight. Bluetooth authenticates in Rust.
  Future<InputSharingResult> _begin(
    _Authorization grant,
    InputSharingSlot slot,
    bool radio, {
    bool selected = false,
  }) async {
    if (radio && _backend.priority == InputSharingRoute.lanOnly) {
      return InputSharingResult.route;
    }
    if (!radio) {
      try {
        if (!await _backend.prepareDirect(grant.peerId, grant.pairing)) {
          return InputSharingResult.route;
        }
      } on Exception {
        return InputSharingResult.route;
      }
    }
    if (_closed || slot != _slot) return InputSharingResult.unavailable;
    if (await _backend.pairing(grant.peerId, activate: false) !=
        grant.pairing) {
      await _invalidate(grant.peerId);
      return InputSharingResult.trust;
    }
    if (_closed) return InputSharingResult.unavailable;
    if (radio && !bluetoothEnabled) return InputSharingResult.route;
    final accepted = radio
        ? await slot.startBluetooth(selected: selected)
        : await slot.start();
    if (!accepted) {
      final current = await slot.phase();
      if (current == InputSharingPhase.ready ||
          current == InputSharingPhase.disconnected) {
        return InputSharingResult.route;
      }
      return InputSharingResult.busy;
    }
    _setPhase(InputSharingPhase.connecting);
    return InputSharingResult.ok;
  }
}
