// Background keep-alive, exponential backoff, discovery wake and tray state
// synchronization for desktop input sharing.
part of 'input_sharing_coordinator.dart';

/// Timing parameters for polling, slot re-attachment and reconnect backoff.
final class InputSharingSchedule {
  /// Creates a schedule for polling, recovery and background reconnect retries.
  const InputSharingSchedule({
    this.pollInterval = const Duration(milliseconds: 200),
    this.reattachInterval = const Duration(seconds: 2),
    this.reconnectBackoff = defaultBackoff,
    this.probeWait = const Duration(milliseconds: 350),
  });

  /// Default exponential backoff ladder capped at 15 seconds.
  static const List<Duration> defaultBackoff = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
  ];

  /// Interval between native session status polls while attached.
  final Duration pollInterval;

  /// Interval between slot re-attach attempts after sleep or display changes.
  final Duration reattachInterval;

  /// Backoff delays cycled indefinitely while waiting for a peer to return.
  final List<Duration> reconnectBackoff;

  /// Short window to wait for a UDP discovery reply after probing.
  final Duration probeWait;
}

final math.Random _keepAliveRandom = math.Random();

/// Applies ±20% jitter so both desktops do not dial in lockstep.
Duration _defaultKeepAliveJitter(Duration base) {
  if (base <= Duration.zero) return Duration.zero;
  final factor = 0.8 + _keepAliveRandom.nextDouble() * 0.4;
  return Duration(microseconds: (base.inMicroseconds * factor).round());
}

/// Manages continuous background keep-alive and silent disconnect recovery.
extension _InputKeepAlive on InputSharingCoordinator {
  /// Returns `true` when automatic background keep-alive should stay active.
  bool get _shouldKeepAlive =>
      !_closed &&
      _backend.autoConnect &&
      !_keepAlivePaused &&
      (_owner != null || _savedPeerId != null);

  /// Returns `true` when keep-alive is actively waiting or dialing [peerId].
  bool _isReconnectingFor(String peerId) {
    final target = _owner?.peerId ?? _savedPeerId;
    if (!_shouldKeepAlive || target != peerId) return false;
    if (InputSharingCoordinator._isConnectedPhase(_phase)) return false;
    return _reconnectTimer != null ||
        _reconnecting ||
        _recoveryTimer != null ||
        (_phase == InputSharingPhase.connecting && _keepAliveDialing);
  }

  /// Synchronizes keep-alive and reconnecting flags to the native tray once per change.
  void _syncKeepAliveTray() {
    final target = _owner?.peerId ?? _savedPeerId;
    final active =
        _shouldKeepAlive || InputSharingCoordinator._isActivePhase(_phase);
    final reconnecting = target != null && _isReconnectingFor(target);
    if (_lastTrayActive == active && _lastTrayReconnecting == reconnecting) {
      return;
    }
    _lastTrayActive = active;
    _lastTrayReconnecting = reconnecting;
    unawaited(
      InputSharingCoordinator._ignore(
        _backend.setKeepAliveState(active: active, reconnecting: reconnecting),
      ),
    );
  }

  /// Cancels any pending backoff timer or probe wait without touching live sessions.
  void _cancelKeepAlive({bool bumpGeneration = true}) {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _keepAliveDialing = false;
    if (bumpGeneration) _keepAliveGeneration++;
    final pendingProbe = _probeCompleter;
    if (pendingProbe != null && !pendingProbe.isCompleted) {
      pendingProbe.complete();
    }
    _probeCompleter = null;
    _syncKeepAliveTray();
  }

  /// Resets the backoff ladder to its shortest delay.
  void _resetBackoff() => _backoffStep = 0;

  /// Advances the backoff index up to the configured ceiling.
  void _advanceBackoff() {
    final ceiling = schedule.reconnectBackoff.length - 1;
    _backoffStep = ceiling <= 0 ? 0 : math.min(_backoffStep + 1, ceiling);
  }

  /// Returns the jittered delay for the current backoff step.
  Duration _currentBackoffDelay() {
    final ladder = schedule.reconnectBackoff;
    if (ladder.isEmpty) return const Duration(seconds: 1);
    final base = ladder[_backoffStep.clamp(0, ladder.length - 1)];
    return _applyJitter(base);
  }

  /// Wakes an in-flight probe or sleeps through cooldown when the target reappears.
  void _onPeerDiscovered(String peerId) {
    final target = _owner?.peerId ?? _savedPeerId;
    if (target == peerId && _owner?.needsSync == true) {
      unawaited(InputSharingCoordinator._ignore(_retryPendingLayoutSync()));
    }
    if (target == peerId && _resumePending && !_keepAlivePaused) {
      unawaited(InputSharingCoordinator._ignore(_attemptPendingResume()));
    }
    if (!_shouldKeepAlive ||
        peerId != target ||
        InputSharingCoordinator._isActivePhase(_phase) ||
        _pairingIntent != null) {
      return;
    }
    final pendingProbe = _probeCompleter;
    if (pendingProbe != null && !pendingProbe.isCompleted) {
      pendingProbe.complete();
      return;
    }
    if (_reconnectTimer == null) return;
    final now = DateTime.now();
    final last = _lastDiscoveryKick;
    if (last != null && now.difference(last) < const Duration(seconds: 1)) {
      return;
    }
    _lastDiscoveryKick = now;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _resetBackoff();
    _kickKeepAlive();
  }

  /// Arms the next backoff retry timer if keep-alive should continue.
  void _scheduleReconnect() {
    if (!_shouldKeepAlive ||
        InputSharingCoordinator._isConnectedPhase(_phase) ||
        _reconnectTimer != null ||
        _reconnecting ||
        _pairingIntent != null) {
      return;
    }
    final delay = _currentBackoffDelay();
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      _kickKeepAlive();
    });
    _syncKeepAliveTray();
    _notifyChanged();
  }

  /// Starts a single background reconnect attempt if none is currently running.
  void _kickKeepAlive() {
    if (!_shouldKeepAlive ||
        InputSharingCoordinator._isActivePhase(_phase) ||
        _reconnecting ||
        _pairingIntent != null) {
      return;
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnecting = true;
    _keepAliveDialing = true;
    _syncKeepAliveTray();
    _notifyChanged();
    unawaited(
      InputSharingCoordinator._ignore(
        _runKeepAliveAttempt().then<void>(
          (shouldSchedule) {
            _reconnecting = false;
            if (shouldSchedule) {
              _scheduleReconnect();
            } else {
              _syncKeepAliveTray();
              _notifyChanged();
            }
          },
          onError: (Object _) {
            _reconnecting = false;
            _syncKeepAliveTray();
            _notifyChanged();
          },
        ),
      ),
    );
  }

  /// Runs fast-path LAN dial, non-blocking UDP probe, then LAN/silent Bluetooth retry.
  /// Returns `true` when the caller should arm the next backoff timer.
  Future<bool> _runKeepAliveAttempt() async {
    final generation = ++_keepAliveGeneration;
    final fast = await _serial(() => _keepAliveFastPath(generation));
    if (!fast.runProbe) return fast.scheduleBackoff;
    await _waitDiscoveryProbe(generation);
    return _serial(() => _keepAliveAfterProbe(generation));
  }

  /// Recovers a detached slot or attempts immediate direct LAN connection.
  /// Returns whether to run the probe window and whether to schedule backoff.
  Future<({bool runProbe, bool scheduleBackoff})> _keepAliveFastPath(
    int generation,
  ) async {
    if (!_keepAliveStillValid(generation)) {
      return (runProbe: false, scheduleBackoff: false);
    }
    if (_slot == null) {
      await _recoverSaved();
      if (_slot == null) {
        _keepAliveDialing = false;
        _scheduleRecovery();
        return (runProbe: false, scheduleBackoff: false);
      }
    }
    final slot = _slot;
    final owner = _owner;
    if (slot == null || owner == null) {
      return (runProbe: false, scheduleBackoff: false);
    }
    if (owner.needsSync) {
      unawaited(InputSharingCoordinator._ignore(_retryPendingLayoutSync()));
    }
    final direct = await _begin(owner, slot, false);
    if (direct == InputSharingResult.ok) {
      _fallbackRadio = bluetoothEnabled ? true : null;
      return (runProbe: false, scheduleBackoff: false);
    }
    if (direct == InputSharingResult.trust) {
      _keepAliveDialing = false;
      return (runProbe: false, scheduleBackoff: false);
    }
    if (direct != InputSharingResult.route) {
      _keepAliveDialing = false;
      _advanceBackoff();
      return (runProbe: false, scheduleBackoff: true);
    }
    return (runProbe: true, scheduleBackoff: false);
  }

  /// Sends one lightweight discovery probe outside the serial control queue.
  Future<void> _waitDiscoveryProbe(int generation) async {
    final wake = Completer<void>();
    _probeCompleter = wake;
    try {
      try {
        await _backend.probeDiscovery();
      } on Object {
        // Best-effort probe; fallback and backoff still proceed below.
      }
      if (_closed ||
          generation != _keepAliveGeneration ||
          !_shouldKeepAlive ||
          wake.isCompleted ||
          schedule.probeWait <= Duration.zero) {
        return;
      }
      await wake.future.timeout(schedule.probeWait);
    } on TimeoutException {
      // Normal when no discovery reply arrives inside the short window.
    } finally {
      if (identical(_probeCompleter, wake)) _probeCompleter = null;
    }
  }

  /// Retries LAN once after probing, then falls back silently to paired Bluetooth.
  /// Returns `true` when backoff should be scheduled after all routes fail.
  Future<bool> _keepAliveAfterProbe(int generation) async {
    if (!_keepAliveStillValid(generation)) return false;
    final slot = _slot;
    final owner = _owner;
    if (slot == null || owner == null) return false;
    final retryLan = await _begin(owner, slot, false);
    if (retryLan == InputSharingResult.ok) {
      _fallbackRadio = bluetoothEnabled ? true : null;
      return false;
    }
    if (retryLan == InputSharingResult.trust) {
      _keepAliveDialing = false;
      return false;
    }
    if (retryLan == InputSharingResult.route && bluetoothEnabled) {
      final radio = await _begin(owner, slot, true);
      if (radio == InputSharingResult.ok) {
        _fallbackRadio = null;
        return false;
      }
      if (radio == InputSharingResult.trust) {
        _keepAliveDialing = false;
        return false;
      }
    }
    _keepAliveDialing = false;
    _advanceBackoff();
    return true;
  }

  /// Checks whether the in-flight keep-alive attempt may still dial.
  bool _keepAliveStillValid(int generation) =>
      _shouldKeepAlive &&
      generation == _keepAliveGeneration &&
      !InputSharingCoordinator._isActivePhase(_phase) &&
      _pairingIntent == null;

  /// Loads only the saved peer ID so settings changes can arm keep-alive.
  Future<void> _loadSavedPeerId() async {
    final saved = await _saved();
    if (saved == null) return;
    if (await _backend.pairing(saved.peerId, activate: true) != saved.pairing) {
      await _invalidate(saved.peerId);
      return;
    }
    _savedPeerId = saved.peerId;
  }

  /// Reacts to dynamic auto-connect and route priority changes from AppSettings.
  Future<void> _applySettingsChange() async {
    if (_closed) return;
    final autoConnect = _backend.autoConnect;
    final priority = _backend.priority;
    final wasAutoConnect = _lastAutoConnect;
    final priorityChanged = priority != _lastPriority;
    _lastAutoConnect = autoConnect;
    _lastPriority = priority;
    if (_slot != null &&
        (_phase == InputSharingPhase.ready ||
            _phase == InputSharingPhase.disconnected)) {
      await _configureListener(_slot!);
    }
    if (!autoConnect) {
      _cancelKeepAlive();
      _notifyChanged();
      return;
    }
    if (!wasAutoConnect) {
      _keepAlivePaused = false;
      _resetBackoff();
      if (_slot == null && _savedPeerId == null) {
        await _loadSavedPeerId();
      }
      if (_shouldKeepAlive && !InputSharingCoordinator._isActivePhase(_phase)) {
        _kickKeepAlive();
        return;
      }
    } else if (priorityChanged && _reconnectTimer != null) {
      _resetBackoff();
      _kickKeepAlive();
      return;
    }
    _syncKeepAliveTray();
    _notifyChanged();
  }

  /// Restores the saved grant, attaches its slot, and starts keep-alive if enabled.
  Future<void> _restoreKeepAlive() => InputSharingCoordinator._ignore(() async {
    await _serial<void>(() async {
      var saved = await _saved();
      if (_closed || saved == null) return;
      _savedPeerId = saved.peerId;
      if (await _backend.pairing(saved.peerId, activate: true) !=
          saved.pairing) {
        await _invalidate(saved.peerId);
        return;
      }
      if (saved.revision == 0) {
        saved = saved.edited(saved.layout);
        await _backend.save(saved.encode());
      }
      if (!await _attachSaved(saved)) {
        _scheduleRecovery();
      }
    });
    if (!_shouldKeepAlive || InputSharingCoordinator._isActivePhase(_phase)) {
      return;
    }
    if (_slot != null) {
      _kickKeepAlive();
    } else {
      _syncKeepAliveTray();
      _notifyChanged();
    }
  }());

  /// Handles tray toggle actions for the saved peer, including stopping backoff.
  Future<InputSharingResult> _toggleSavedKeepAlive({
    required bool chooseBluetooth,
  }) async {
    final owner = _owner ?? await _saved();
    if (owner == null) return InputSharingResult.unavailable;
    if (chooseBluetooth) return pairAndStart(owner.peerId, owner.layout);
    if (InputSharingCoordinator._isActivePhase(_phase) ||
        reconnectingFor(owner.peerId)) {
      await _stopSavedKeepAlive();
      return InputSharingResult.ok;
    }
    return start(owner.peerId, owner.layout);
  }

  /// Pauses background keep-alive and ends any live session for the saved peer.
  Future<void> _stopSavedKeepAlive() => _serial(() async {
    _keepAlivePaused = true;
    _cancelKeepAlive();
    _cancelPendingResume();
    await _slot?.end();
    if (_slot != null) _setPhase(InputSharingPhase.ready);
    _syncKeepAliveTray();
    _notifyChanged();
  });

  /// Resumes background keep-alive for the saved peer and kicks an immediate dial.
  Future<bool> _retrySavedKeepAlive() async {
    final ready = await _serial(() async {
      final owner = _owner ?? await _saved();
      if (_closed || owner == null) return false;
      _savedPeerId = owner.peerId;
      _keepAlivePaused = false;
      _resetBackoff();
      _cancelKeepAlive();
      return true;
    });
    if (!ready) return false;
    if (!InputSharingCoordinator._isConnectedPhase(_phase)) _kickKeepAlive();
    return true;
  }

  /// Applies a polled non-`off` native phase while driving keep-alive transitions.
  Future<void> _applyLivePhase(
    InputSharingSlot slot,
    InputSharingPhase phase,
  ) async {
    final wasConnected = InputSharingCoordinator._isConnectedPhase(_phase);
    final wasConnecting = _phase == InputSharingPhase.connecting;
    if (phase == InputSharingPhase.disconnected && await _tryFallback(slot)) {
      return;
    }
    // A trust change during fallback may already have released this slot.
    if (slot != _slot || _closed) return;
    if (phase != InputSharingPhase.connecting) _fallbackRadio = null;
    if (InputSharingCoordinator._isConnectedPhase(phase)) {
      _keepAlivePaused = false;
      _keepAliveDialing = false;
      _cancelPendingResume();
      _resetBackoff();
      _cancelKeepAlive(bumpGeneration: false);
      if (!wasConnected && _owner?.needsSync == true) {
        unawaited(InputSharingCoordinator._ignore(_retryPendingLayoutSync()));
      }
    } else if (wasConnected && phase == InputSharingPhase.ready) {
      _keepAlivePaused = true;
      _cancelKeepAlive();
    }
    if (phase == InputSharingPhase.ready ||
        phase == InputSharingPhase.disconnected) {
      await _configureListener(slot);
    }
    _setPhase(phase);
    if (phase == InputSharingPhase.disconnected) {
      _scheduleDisconnectReconnect(
        wasConnected: wasConnected,
        wasConnecting: wasConnecting,
      );
    }
    _pollCandidate(slot, phase);
    _syncKeepAliveTray();
  }

  /// Arms backoff after `_phase` has left the connected state.
  void _scheduleDisconnectReconnect({
    required bool wasConnected,
    required bool wasConnecting,
  }) {
    _keepAliveDialing = false;
    if (!_shouldKeepAlive) return;
    if (wasConnected) {
      _resetBackoff();
    } else if (wasConnecting) {
      _advanceBackoff();
    }
    _scheduleReconnect();
  }
}
