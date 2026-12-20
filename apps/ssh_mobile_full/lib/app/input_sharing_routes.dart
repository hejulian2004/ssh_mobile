// Orders desktop connection attempts without carrying input across sessions.
part of 'input_sharing_coordinator.dart';

/// Public failure categories contain no peer, route or native exception data.
enum InputSharingFailure { connection, desktop, status }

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

  /// Starts a bounded native Bluetooth attempt without LAN discovery.
  Future<bool> startBluetooth();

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

  /// Remember the second choice only until the first handshake succeeds.
  Future<CollaborationResult> _startPreferred(
    _Authorization grant,
    AppInputSharingSlot slot,
  ) async {
    final priority = _backend.priority;
    final radio = priority == InputSharingRoute.bluetoothFirst;
    await _configureListener(slot);
    _fallbackRadio = priority == InputSharingRoute.lanOnly ? null : !radio;
    final result = await _begin(grant, slot, radio);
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
    bool radio,
  ) async {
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
    final accepted = radio ? await slot.startBluetooth() : await slot.start();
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
