// Shared settings stay scoped to an existing, locally authorized pairing.
part of 'input_sharing_coordinator.dart';

const _maxBootstrapGlareRetries = 3;
final math.Random _glareRandom = math.Random.secure();

/// Exposes only validated, peer-scoped layout changes to the LAN adapter.
extension InputSharingLayoutSync on InputSharingCoordinator {
  /// Builds the current settings snapshot for [peerId] on the serial queue.
  Future<InputSharingSettingsSnapshot> _readSettings(String peerId) async {
    final saved = await _saved();
    final authorized =
        saved?.peerId == peerId &&
        saved?.pairing == await _backend.pairing(peerId, activate: false);
    final screens = await _backend.displays(
      preferred: authorized ? saved?.layout.displayId : null,
    );
    final wallpapers = await _backend.displayWallpapers();
    final target = authorized && saved != null
        ? _visibleTarget(saved, screens)
        : null;
    if (target != null &&
        sendWallpaper != null &&
        _sentWallpaperKey != '${target.peerId}:${target.layout.displayId}') {
      unawaited(
        InputSharingCoordinator._ignore(
          _publishLocalWallpaper(target, cached: wallpapers),
        ),
      );
    }
    return (
      displays: screens,
      layout: target?.layout,
      peerDisplay: authorized ? saved?.peerDisplay : null,
      displayWallpapers: wallpapers,
      peerWallpaper: authorized && _peerWallpaper?.peerId == peerId
          ? _peerWallpaper!.bytes
          : null,
      authorized: authorized,
      permitted: await _backend.permitted(),
      missing: await _backend.missingPermissions(),
      canArrangeDisplays: await _backend.canArrangeDisplays(),
    );
  }

  /// Resolves the physical millimeter size for [displayId] from connected monitors.
  Future<InputSharingDisplaySizeMm?> _resolveLocalDisplaySize(
    String displayId,
  ) async {
    final screens = await _backend.displays(preferred: displayId);
    for (final screen in screens) {
      if (screen.id == displayId) return inputDisplayPhysicalSizeMm(screen);
    }
    return screens.isEmpty ? null : inputDisplayPhysicalSizeMm(screens.first);
  }

  /// Grant creation never copies a previous peer's version or settings.
  /// A brand-new default layout starts at revision 1 so it publishes and
  /// converges on first pairing without overwriting a peer's customized layout;
  /// a customized initial layout gets a microsecond timestamp revision.
  Future<_Authorization> _editedGrant(
    String id,
    String pairing,
    InputSharingLayout layout,
  ) async {
    final localSize = await _resolveLocalDisplaySize(layout.displayId);
    final previous = await _saved();
    if (previous == null ||
        previous.peerId != id ||
        previous.pairing != pairing) {
      return _Authorization(id, pairing, layout, (
        sync: (revision: _initialRevisionFor(layout), synced: 0),
        sizes: (local: localSize, syncedLocal: null, peer: null),
      ));
    }
    return previous.edited(layout, localDisplay: localSize);
  }

  /// Deliver after local persistence and retry saved revisions before connecting.
  Future<InputSharingResult> _publishSaved(InputSharingResult result) async {
    final send = sendLayout;
    if (result != InputSharingResult.ok || send == null || _closed) {
      return result;
    }
    for (var attempt = 0; attempt <= _maxBootstrapGlareRetries; attempt++) {
      final grant = _owner;
      if (grant == null || grant.revision == 0 || _closed) return result;
      final localSize =
          grant.localDisplay ??
          await _resolveLocalDisplaySize(grant.layout.displayId) ??
          const (widthMm: 527, heightMm: 296);
      var delivered = false;
      var timedOut = false;
      _bootstrapGlare = false;
      _publishingLayout = true;
      try {
        delivered = await send(
          grant.peerId,
          grant.pairing,
          grant.sharedFor(localSize),
        ).timeout(const Duration(seconds: 4));
        _record(
          delivered
              ? InputLogEvent.layoutSent
              : InputLogEvent.layoutUnavailable,
        );
      } on TimeoutException {
        timedOut = true;
        _record(InputLogEvent.layoutFailed);
      } on Object {
        _record(InputLogEvent.layoutFailed);
      } finally {
        _publishingLayout = false;
      }
      if (delivered) {
        _bootstrapTimedOut = false;
        _cancelLayoutSyncRetry();
        await _markLayoutSynced(grant, sentLocal: localSize);
        return result;
      }
      if (timedOut && grant.revision == 1 && grant.needsSync) {
        _bootstrapTimedOut = true;
      }
      if (_bootstrapGlare && attempt < _maxBootstrapGlareRetries) {
        final bumped = await _bumpGlareRevision(grant);
        if (bumped) continue;
      }
      _scheduleLayoutSyncRetry();
      _notifyLayout();
      return result;
    }
    return result;
  }

  /// Cancels any scheduled background retry for an unacknowledged layout sync.
  void _cancelLayoutSyncRetry() {
    _layoutSyncTimer?.cancel();
    _layoutSyncTimer = null;
    _layoutSyncStep = 0;
  }

  /// Schedules a bounded retry while [_owner] still has an unsynced revision
  /// (e.g. when a peer just restarted and LAN discovery has not refreshed yet).
  void _scheduleLayoutSyncRetry() {
    if (_closed || sendLayout == null || _layoutSyncTimer != null) return;
    final grant = _owner;
    if (grant == null || !grant.needsSync) return;
    final base = schedule.reconnectBackoff;
    final delay = base.isEmpty
        ? const Duration(seconds: 3)
        : base[_layoutSyncStep.clamp(0, base.length - 1)];
    if (base.isNotEmpty && _layoutSyncStep < base.length - 1) {
      _layoutSyncStep++;
    }
    _layoutSyncTimer = Timer(delay, () {
      _layoutSyncTimer = null;
      if (_closed) return;
      unawaited(InputSharingCoordinator._ignore(_backend.probeDiscovery()));
      unawaited(InputSharingCoordinator._ignore(_retryPendingLayoutSync()));
    });
  }

  /// Resolves a late bootstrap collision after an earlier sender timeout by
  /// bumping to a unique revision and publishing once outside the receive call.
  Future<void> _resolveLateBootstrapGlare(_Authorization grant) async {
    if (_closed) return;
    if (await _bumpGlareRevision(grant)) {
      await _publishSaved(InputSharingResult.ok);
    }
  }

  /// Bumps a colliding bootstrap revision to a unique positive value so
  /// concurrent initial grants converge deterministically without both mirroring.
  Future<bool> _bumpGlareRevision(_Authorization grant) => _serial(() async {
    if (_closed) return false;
    final current = _owner;
    if (current == null ||
        current.peerId != grant.peerId ||
        current.pairing != grant.pairing ||
        current.revision != grant.revision ||
        !current.needsSync) {
      return false;
    }
    final now = DateTime.now().microsecondsSinceEpoch;
    final jitter = 1 + _glareRandom.nextInt(10000);
    final nextRev = math.max(now, current.revision) + jitter;
    final bumped = _Authorization(current.peerId, current.pairing, current.layout, (
      sync: (revision: nextRev, synced: 0),
      sizes: current.displaySizes,
    ));
    _owner = bumped;
    await _backend.save(bumped.encode());
    return true;
  });

  /// Persists the acknowledged sync revision when [grant] is still current.
  Future<void> _markLayoutSynced(
    _Authorization grant, {
    InputSharingDisplaySizeMm? sentLocal,
  }) => _serial(() async {
    if (_closed) return;
    final current = _owner;
    if (current == null ||
        current.peerId != grant.peerId ||
        current.pairing != grant.pairing ||
        current.revision != grant.revision ||
        !current.needsSync) {
      return;
    }
    final synced = current.markedSynced(sentLocal: sentLocal);
    _owner = synced;
    await _backend.save(synced.encode());
    _notifyLayout();
    if (sendWallpaper != null &&
        _sentWallpaperKey != '${synced.peerId}:${synced.layout.displayId}') {
      unawaited(
        InputSharingCoordinator._ignore(_publishLocalWallpaper(synced)),
      );
    }
  });

  /// Sends the selected local display's wallpaper thumbnail once per
  /// `(peerId, displayId)` pair over the encrypted LAN channel.
  Future<void> _publishLocalWallpaper(
    _Authorization grant, {
    Map<String, Uint8List>? cached,
  }) async {
    final send = sendWallpaper;
    final key = '${grant.peerId}:${grant.layout.displayId}';
    if (_closed ||
        send == null ||
        _sendingWallpaper ||
        _sentWallpaperKey == key) {
      return;
    }
    _sendingWallpaper = true;
    try {
      final wallpapers = cached ?? await _backend.displayWallpapers();
      final bytes = wallpapers[grant.layout.displayId];
      if (_closed || bytes == null || bytes.isEmpty || bytes.length > 65536) {
        return;
      }
      final delivered = await send(
        grant.peerId,
        grant.pairing,
        bytes,
      ).timeout(const Duration(seconds: 4));
      if (delivered && !_closed) _sentWallpaperKey = key;
    } on Object {
      // Best-effort visual enhancement; never disrupt layout or input sharing.
    } finally {
      _sendingWallpaper = false;
    }
  }

  /// Accepts an E2E-encrypted wallpaper thumbnail from an authorized desktop.
  Future<bool> receiveWallpaper(String peerId, Uint8List bytes) =>
      _serial(() async {
        if (_closed || bytes.isEmpty || bytes.length > 65536) return false;
        final saved = await _saved();
        if (saved == null ||
            saved.peerId != peerId ||
            await _backend.pairing(peerId, activate: false) != saved.pairing) {
          return false;
        }
        _peerWallpaper = (peerId: peerId, bytes: Uint8List.fromList(bytes));
        _notifyLayout();
        if (sendWallpaper != null &&
            _sentWallpaperKey != '${saved.peerId}:${saved.layout.displayId}') {
          unawaited(
            InputSharingCoordinator._ignore(_publishLocalWallpaper(saved)),
          );
        }
        return true;
      });

  /// Advertises this host's local physical display size once after receiving
  /// a peer layout when the peer has not yet received our current dimensions.
  Future<void> _advertiseLocalDisplaySize(
    _Authorization base,
    InputSharingDisplaySizeMm localSize,
  ) async {
    if (_closed || sendLayout == null) return;
    final shouldPublish = await _serial<bool>(() async {
      if (_closed) return false;
      final current = _owner ?? await _saved();
      if (current == null ||
          current.peerId != base.peerId ||
          current.pairing != base.pairing ||
          current.syncedLocalDisplay == localSize) {
        return false;
      }
      final now = DateTime.now().microsecondsSinceEpoch;
      final nextRev = math.max(now, current.revision) + 1;
      final bumped = _Authorization(
        current.peerId,
        current.pairing,
        current.layout,
        (
          sync: (revision: nextRev, synced: 0),
          sizes: (
            local: localSize,
            syncedLocal: current.syncedLocalDisplay,
            peer: current.peerDisplay,
          ),
        ),
      );
      await _backend.save(bumped.encode());
      if (_owner?.peerId == bumped.peerId) _owner = bumped;
      return true;
    });
    if (shouldPublish) await _publishSaved(InputSharingResult.ok);
  }

  /// Retries an unacknowledged local layout revision when the peer becomes
  /// reachable again (via LAN discovery, keep-alive, or session connect).
  Future<void> _retryPendingLayoutSync() async {
    if (_closed || _syncingLayout) return;
    final grant = _owner;
    if (grant == null || !grant.needsSync || sendLayout == null) return;
    _syncingLayout = true;
    try {
      await _publishSaved(InputSharingResult.ok);
    } finally {
      _syncingLayout = false;
    }
  }

  /// Returns `true` when the live native slot is already attached with
  /// [expected]'s peer, pairing, layout, and revision.
  bool _isLayoutApplied(_Authorization expected) {
    final active = _owner;
    return _slot != null &&
        active != null &&
        active.peerId == expected.peerId &&
        active.pairing == expected.pairing &&
        active.layout == expected.layout &&
        active.revision == expected.revision;
  }

  /// Arbitrates a simultaneous `revision == 1` bootstrap tie with [peerId].
  ///
  /// Returns `true` when this host should mirror [saved] onto the peer layout,
  /// or `false` when it should keep its own layout (triggering glare retry on
  /// anonymous late timeouts).
  bool _resolveBootstrapTie(_Authorization saved, String peerId) {
    final localId = localDeviceId ?? localDeviceIdProvider?.call();
    if (localId != null && localId.isNotEmpty) {
      if (localId.compareTo(peerId) > 0) return true;
      // This host won deterministic tie-breaking while still unsynced; push
      // its winning layout back so a peer that just came online converges.
      if (!_publishingLayout && !_syncingLayout) {
        unawaited(InputSharingCoordinator._ignore(_retryPendingLayoutSync()));
      }
      return false;
    }
    if (_publishingLayout) {
      _bootstrapGlare = true;
      return false;
    }
    if (_bootstrapTimedOut) {
      _bootstrapGlare = true;
      unawaited(
        InputSharingCoordinator._ignore(_resolveLateBootstrapGlare(saved)),
      );
      return false;
    }
    return true;
  }

  /// Applies an accepted peer layout to the native slot (or defers while
  /// remote controls are held), returning `false` if immediate reload fails.
  Future<bool> _applyReceivedLayout(_Authorization next) async {
    if (InputSharingCoordinator._holdsRemoteControls(_phase) ||
        _pairingIntent != null) {
      _deferred = true;
      _record(InputLogEvent.layoutReceived);
      _notifyLayout();
      return true;
    }
    final applied =
        (InputSharingCoordinator._isConnectedPhase(_phase) || _resumePending)
        ? await _reloadConnectedSlot(next)
        : await _attachSaved(next);
    if (!applied) {
      if (!_isLayoutApplied(next)) {
        _deferred = true;
        _scheduleRecovery();
      }
      _notifyLayout();
      return false;
    }
    _deferred = false;
    _record(InputLogEvent.layoutReceived);
    _notifyLayout();
    return true;
  }

  /// Accept an update only for the still-authorized desktop. Never echo it.
  ///
  /// Distinguishes persisted (`saved`), native-applied (`_owner`), and deferred
  /// states: returns `false` when an immediate native reload fails so the peer
  /// knows to retry, and re-applies an identical-revision retry when the saved
  /// layout has not yet been applied to the native slot.
  Future<bool> receiveLayout(String peerId, Map<String, int> data) =>
      _serial(() async {
        if (_closed) return false;
        final saved = await _saved();
        if (saved == null ||
            saved.peerId != peerId ||
            await _backend.pairing(peerId, activate: false) != saved.pairing) {
          return false;
        }
        final localSize = await _resolveLocalDisplaySize(
          saved.layout.displayId,
        );
        final next = saved.mirrored(data, localDisplay: localSize);
        if (next == null || _closed || next.revision < saved.revision) {
          return false;
        }
        final identical =
            next.revision == saved.revision &&
            next.layout == saved.layout &&
            next.peerDisplay == saved.peerDisplay;
        if (identical) {
          if ((_isLayoutApplied(next) && !_resumePending) ||
              InputSharingCoordinator._holdsRemoteControls(_phase)) {
            return true;
          }
          return _applyReceivedLayout(next);
        }
        final bootstrapTie =
            saved.revision == 1 && next.revision == 1 && saved.needsSync;
        if (next.revision == saved.revision &&
            (!bootstrapTie || !_resolveBootstrapTie(saved, peerId))) {
          return false;
        }
        await _backend.save(next.encode());
        if (_closed) return false;
        final ok = await _applyReceivedLayout(next);
        if (localSize != null &&
            next.syncedLocalDisplay != localSize &&
            sendLayout != null) {
          // Advertise our physical display dimensions once so the peer renders
          // both screens in real proportions without waiting for a manual Save.
          unawaited(
            InputSharingCoordinator._ignore(
              _advertiseLocalDisplaySize(next, localSize),
            ),
          );
        }
        return ok;
      });
}
