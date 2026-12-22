// Orders desktop connection attempts without carrying input across sessions.
part of 'input_sharing_coordinator.dart';

/// Public failure categories contain no peer, route or native exception data.
enum InputSharingFailure { connection, desktop, status }

/// Redacted outcome of a foreground system pairing request.
enum BluetoothPreparation { ready, selected, cancelled, failed }

/// A transient observation, never evidence of peer identity or reachability.
typedef InputLanCandidate = ({int ticket, String ip, int port});

enum _Launch { manual, background, choose }

abstract interface class AppInputSharingBackend {
  /// Reads the current user preference without acquiring the radio.
  InputSharingRoute get priority;

  /// Whether background keep-alive and auto-reconnect are enabled.
  bool get autoConnect;

  /// Signals when the saved pairing must be checked again.
  Stream<void> get pairingChanges;

  /// Emits peer IDs whose LAN discovery endpoint newly appeared or changed.
  Stream<String> get peerDiscoveries;

  /// Triggers one lightweight background LAN discovery probe.
  Future<void> probeDiscovery();

  /// Updates the native tray and power-nap activity with keep-alive state.
  Future<void> setKeepAliveState({
    required bool active,
    required bool reconnecting,
  });

  /// Reads the serialized grant, if the user has saved one.
  Future<String?> load();

  /// Stores a grant or clears it when given null.
  Future<void> save(String? value);

  /// Looks up the pairing fingerprint, optionally activating the LAN receiver.
  Future<String?> pairing(String peerId, {required bool activate});

  /// Verifies the pairing and prepares a direct route to the selected peer.
  Future<bool> prepareDirect(
    String peerId,
    String pairing, {
    InputLanCandidate? candidate,
    bool Function()? isCurrent,
  });

  /// Reports whether the OS currently allows desktop input sharing.
  Future<bool> permitted();

  /// Kinds still closed. Each value opens one system settings list.
  Future<List<String>> missingPermissions();

  /// Opens the system permission prompt or settings for the requested kind.
  Future<bool> requestPermission(String kind);

  /// macOS puts its automatic target first, favoring a preferred external screen.
  Future<List<CollaborationDisplay>> displays({String? preferred});

  /// Binds an authorized layout to a native slot, or returns null on failure.
  Future<AppInputSharingSlot?> attach(
    String peerId,
    String pairing,
    CollaborationLayout layout,
  );
}

abstract interface class AppInputSharingSlot {
  /// True only if the latest off status was caused by a display change.
  bool get displayChanged;

  /// Reads the current state of the attached desktop adapter.
  Future<CollaborationPhase> phase();

  /// Allows paired Bluetooth connections only after settings opt-in.
  Future<void> enableBluetooth(bool enabled);

  /// Use the system picker if requested or if there are no paired computers.
  Future<BluetoothPreparation> prepareBluetooth({required bool choose});

  /// Optionally restrict this attempt to the device just selected by the user.
  Future<bool> startBluetooth({bool selected = false});

  /// Return at most one address from a live encrypted Bluetooth channel.
  InputLanCandidate? nextCandidate();

  /// Submit a successful pinned preflight for native Direct authentication.
  void verified(int ticket);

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

  /// Keep HTTPS I/O off the serial control queue. The radio issues tickets
  /// only on the initiating side and backs off after each pass.
  void _pollCandidate(AppInputSharingSlot slot, CollaborationPhase phase) {
    final grant = _owner;
    if (_probe != null ||
        !bluetoothEnabled ||
        grant == null ||
        phase == CollaborationPhase.connecting ||
        !AppInputSharingCoordinator._isActivePhase(phase)) {
      return;
    }
    final candidate = slot.nextCandidate();
    if (candidate == null) return;
    final token = Object();
    _probe = token;
    unawaited(
      AppInputSharingCoordinator._ignore(
        _verifyCandidate(slot, grant, candidate, token),
      ),
    );
  }

  /// Stop, revoke and slot replacement invalidate a pending preflight.
  Future<void> _verifyCandidate(
    AppInputSharingSlot slot,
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
  Future<CollaborationResult> _requestStart(
    String peerId,
    CollaborationLayout layout,
    _Launch launch,
  ) async {
    final intent = Object();
    Future<BluetoothPreparation>? pending;
    final prepared = await _serial(() async {
      if (launch == _Launch.choose && !bluetoothEnabled) {
        return CollaborationResult.unavailable;
      }
      final result = await _prepareStart(peerId, layout);
      if (result == CollaborationResult.ok) _starting = intent;
      return result;
    });
    if (prepared != CollaborationResult.ok) return prepared;
    final approved = _owner;
    await _publishSaved(prepared);
    final result = await _serial(() async {
      final ready = _afterLayoutSync(intent, approved);
      if (ready != CollaborationResult.ok) return ready;
      final slot = _slot!;
      await _configureListener(slot);
      final choose = launch == _Launch.choose;
      if (!choose) {
        final direct = await _begin(_owner!, slot, false);
        if (direct == CollaborationResult.ok) {
          _fallbackRadio = bluetoothEnabled ? true : null;
          return direct;
        }
        if (direct != CollaborationResult.route || !bluetoothEnabled) {
          return direct;
        }
        if (launch == _Launch.background) return _begin(_owner!, slot, true);
      }
      if (_closed || !bluetoothEnabled) return CollaborationResult.unavailable;
      _pairingIntent = intent;
      pending = _prepareRadio(slot, choose);
      return CollaborationResult.ok;
    });
    if (pending == null) return result;
    final outcome = await pending!;
    return _serial(
      () => _finishPairing(intent, outcome, launch == _Launch.choose),
    );
  }

  /// Only the original request may continue after a network round trip.
  CollaborationResult _afterLayoutSync(
    Object intent,
    _Authorization? approved,
  ) {
    if (_starting != intent) return CollaborationResult.unavailable;
    _starting = null;
    if (_closed || approved == null || _owner != approved || _slot == null) {
      return CollaborationResult.unavailable;
    }
    if (_pairingIntent != null ||
        AppInputSharingCoordinator._isActivePhase(_phase)) {
      return CollaborationResult.busy;
    }
    return CollaborationResult.ok;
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
    bool explicit,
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
    if (!explicit) {
      if (outcome == BluetoothPreparation.failed) {
        return CollaborationResult.pairing;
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

  /// Reconnect only the active peer displaced by a screen change. No system picker.
  Future<CollaborationResult> _resumeAfterDisplayChange() async {
    final grant = _owner;
    final slot = _slot;
    if (_closed || grant == null || slot == null) {
      return CollaborationResult.unavailable;
    }
    var result = await _begin(grant, slot, false);
    if (result == CollaborationResult.ok && bluetoothEnabled) {
      _fallbackRadio = true;
    } else if (result == CollaborationResult.route && bluetoothEnabled) {
      result = await _begin(grant, slot, true);
    }
    return result;
  }

  /// Remember the second choice only until the first handshake succeeds.
  Future<CollaborationResult> _startPreferred(
    _Authorization grant,
    AppInputSharingSlot slot, {
    bool selected = false,
  }) async {
    _fallbackRadio = false;
    final result = await _begin(grant, slot, true, selected: selected);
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
