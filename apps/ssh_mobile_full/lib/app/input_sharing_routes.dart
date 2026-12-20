// Orders desktop connection attempts without carrying input across sessions.
part of 'input_sharing_coordinator.dart';

/// Public failure categories contain no peer, route or native exception data.
enum InputSharingFailure { connection, desktop, status }

/// Redacted outcome of a foreground system pairing request.
enum BluetoothPreparation { ready, selected, cancelled, failed }

enum _Launch { manual, background, choose }

abstract interface class AppInputSharingBackend {
  /// Reads the current user preference without acquiring the radio.
  InputSharingRoute get priority;

  /// Signals when the saved pairing must be checked again.
  Stream<void> get pairingChanges;

  /// Reads the serialized grant, if the user has saved one.
  Future<String?> load();

  /// Stores a grant or clears it when given null.
  Future<void> save(String? value);

  /// Looks up the pairing fingerprint, optionally activating the LAN receiver.
  Future<String?> pairing(String peerId, {required bool activate});

  /// Verifies the pairing and prepares a direct route to the selected peer.
  Future<bool> prepareDirect(String peerId, String pairing);

  /// Reports whether the OS currently allows desktop input sharing.
  Future<bool> permitted();

  /// Kinds still closed. Each value opens one system settings list.
  Future<List<String>> missingPermissions();

  /// Opens the system permission prompt or settings for the requested kind.
  Future<bool> requestPermission(String kind);

  /// Lists displays available for attaching an input session.
  Future<List<CollaborationDisplay>> displays();

  /// Binds an authorized layout to a native slot, or returns null on failure.
  Future<AppInputSharingSlot?> attach(
    String peerId,
    String pairing,
    CollaborationLayout layout,
  );
}

abstract interface class AppInputSharingSlot {
  /// Reads the current state of the attached desktop adapter.
  Future<CollaborationPhase> phase();

  /// Allows paired Bluetooth connections only after settings opt-in.
  Future<void> enableBluetooth(bool enabled);

  /// Use the system picker if requested or if there are no paired computers.
  Future<BluetoothPreparation> prepareBluetooth({required bool choose});

  /// Optionally restrict this attempt to the device just selected by the user.
  Future<bool> startBluetooth({bool selected = false});

  /// Requests a connection and reports whether the adapter accepted it.
  Future<bool> start();

  /// Ends the session while keeping the adapter attached.
  Future<void> end();

  /// Releases this adapter and its network lease.
  Future<void> close();
}

extension _InputRoutes on AppInputSharingCoordinator {
  /// The authorized receiver can accept a connection even without IP discovery.
  Future<void> _configureListener(AppInputSharingSlot slot) async {
    final enabled = _backend.priority != InputSharingRoute.lanOnly;
    if (_listening == enabled) return;
    if (enabled || _listening == true) await slot.enableBluetooth(enabled);
    _listening = enabled;
  }

  /// Keep the native dialog outside the serial queue so revocation, shutdown
  /// and status checks are never queued behind an unanswered user prompt.
  Future<CollaborationResult> _requestStart(
    String peerId,
    CollaborationLayout layout,
    _Launch launch,
  ) async {
    final intent = Object();
    Future<BluetoothPreparation>? pending;
    final result = await _serial(() async {
      if (launch == _Launch.choose && !bluetoothEnabled) {
        return CollaborationResult.unavailable;
      }
      final prepared = await _prepareStart(peerId, layout);
      if (prepared != CollaborationResult.ok) return prepared;
      final slot = _slot!;
      await _configureListener(slot);
      final choose = launch == _Launch.choose;
      if (!choose &&
          (launch == _Launch.background ||
              _backend.priority != InputSharingRoute.bluetoothFirst)) {
        return _startPreferred(_owner!, slot);
      }
      if (_closed || !bluetoothEnabled) return CollaborationResult.unavailable;
      _pairingIntent = intent;
      pending = _prepareRadio(slot, choose);
      return CollaborationResult.ok;
    });
    if (pending == null) return result;
    final outcome = await pending!;
    return _serial(() => _finishPairing(intent, outcome));
  }

  /// Unexpected channel failures must not leave future starts permanently busy.
  Future<BluetoothPreparation> _prepareRadio(
    AppInputSharingSlot slot,
    bool choose,
  ) async {
    try {
      return await slot.prepareBluetooth(choose: choose);
    } on Object {
      return BluetoothPreparation.failed;
    }
  }

  /// Discard stale completions and recheck the grant before any native dial.
  Future<CollaborationResult> _finishPairing(
    Object intent,
    BluetoothPreparation outcome,
  ) async {
    if (_closed || _pairingIntent != intent) {
      return CollaborationResult.unavailable;
    }
    _pairingIntent = null;
    if (!bluetoothEnabled || _slot == null || _owner == null) {
      return CollaborationResult.unavailable;
    }
    if (AppInputSharingCoordinator._isActivePhase(_phase)) {
      return CollaborationResult.busy;
    }
    if (outcome == BluetoothPreparation.cancelled) {
      return CollaborationResult.cancelled;
    }
    if (outcome == BluetoothPreparation.failed) {
      final result = await _begin(_owner!, _slot!, false);
      return result == CollaborationResult.route
          ? CollaborationResult.pairing
          : result;
    }
    return _startPreferred(
      _owner!,
      _slot!,
      selected: outcome == BluetoothPreparation.selected,
    );
  }

  /// Remember the second choice only until the first handshake succeeds.
  Future<CollaborationResult> _startPreferred(
    _Authorization grant,
    AppInputSharingSlot slot, {
    bool selected = false,
  }) async {
    final priority = _backend.priority;
    final radio = selected || priority == InputSharingRoute.bluetoothFirst;
    _fallbackRadio = priority == InputSharingRoute.lanOnly ? null : !radio;
    final result = await _begin(grant, slot, radio, selected: selected);
    if (result == CollaborationResult.route && await _tryFallback(slot)) {
      return CollaborationResult.ok;
    }
    if (result != CollaborationResult.ok) _fallbackRadio = null;
    return result;
  }

  /// Check consent again before changing the transport of an initial attempt.
  Future<bool> _tryFallback(AppInputSharingSlot slot) async {
    final next = _fallbackRadio;
    _fallbackRadio = null;
    final grant = _owner;
    if (_closed || next == null || grant == null) return false;
    return await _begin(grant, slot, next) == CollaborationResult.ok;
  }

  /// LAN keeps its pinned HTTPS preflight. Bluetooth authenticates in Rust.
  Future<CollaborationResult> _begin(
    _Authorization grant,
    AppInputSharingSlot slot,
    bool radio, {
    bool selected = false,
  }) async {
    if (radio && _backend.priority == InputSharingRoute.lanOnly) {
      return CollaborationResult.route;
    }
    if (!radio) {
      try {
        if (!await _backend.prepareDirect(grant.peerId, grant.pairing)) {
          return CollaborationResult.route;
        }
      } on Exception {
        return CollaborationResult.route;
      }
    }
    if (_closed || slot != _slot) return CollaborationResult.unavailable;
    if (await _backend.pairing(grant.peerId, activate: false) !=
        grant.pairing) {
      await _invalidate(grant.peerId);
      return CollaborationResult.trust;
    }
    if (_closed) return CollaborationResult.unavailable;
    if (radio && !bluetoothEnabled) return CollaborationResult.route;
    final accepted = radio
        ? await slot.startBluetooth(selected: selected)
        : await slot.start();
    if (!accepted) {
      final current = await slot.phase();
      if (current == CollaborationPhase.ready ||
          current == CollaborationPhase.disconnected) {
        return CollaborationResult.route;
      }
      return CollaborationResult.busy;
    }
    _setPhase(CollaborationPhase.connecting);
    return CollaborationResult.ok;
  }
}
