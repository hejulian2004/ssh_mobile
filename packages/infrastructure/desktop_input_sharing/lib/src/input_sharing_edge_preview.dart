// Coordinates local and peer physical edge highlight bars during alignment.
part of 'input_sharing_coordinator.dart';

/// Shows and clears physical blue edge alignment bars locally and on the peer.
extension InputSharingEdgePreview on InputSharingCoordinator {
  /// Reports whether [peerId] currently has an active session or online LAN
  /// endpoint, enabling screen-position edits only when the peer is reachable.
  bool peerOnlineFor(String peerId) {
    if (_owner?.peerId == peerId &&
        InputSharingCoordinator._isConnectedPhase(_phase)) {
      return true;
    }
    return isPeerOnlineProvider?.call(peerId) ?? true;
  }

  /// Displays the alignment blue bar on this host's selected monitor and
  /// throttles matching encrypted preview updates to [peerId].
  Future<void> previewEdgeHighlight(
    String peerId,
    InputSharingLayout layout,
  ) async {
    if (_closed) return;
    await _showLocalHighlight(
      layout.displayId,
      layout.edge.index,
      layout.span,
      2200,
    );
    _pendingPreview = (peerId: peerId, layout: layout);
    if (_previewThrottleTimer != null) return;
    _previewThrottleTimer = Timer(const Duration(milliseconds: 90), () {
      _previewThrottleTimer = null;
      final pending = _pendingPreview;
      _pendingPreview = null;
      if (pending != null && !_closed) {
        unawaited(_sendPeerEdgePreview(pending.peerId, pending.layout));
      }
    });
  }

  /// Hides the local blue alignment bar immediately and notifies [peerId].
  Future<void> clearEdgeHighlight(String peerId) async {
    _previewThrottleTimer?.cancel();
    _previewThrottleTimer = null;
    _pendingPreview = null;
    await _hideLocalHighlight();
    final sender = sendEdgePreview;
    if (_closed || sender == null) return;
    unawaited(sender(peerId, const {'active': false}));
  }

  /// Applies an incoming E2E-encrypted edge alignment preview from [peerId].
  Future<bool> receiveEdgePreview(
    String peerId,
    Map<String, Object?> payload,
  ) async {
    if (_closed) return false;
    final authorized =
        _owner?.peerId == peerId ||
        (await _saved())?.peerId == peerId ||
        await _backend.pairing(peerId, activate: false) != null;
    if (!authorized) return false;
    final active = payload['active'];
    if (active == false) {
      await _hideLocalHighlight();
      return true;
    }
    if (active != true) return false;
    final edgeIndex = payload['edge'];
    final offsetMm = payload['offsetMm'];
    final peerW = payload['peerWidthMm'];
    final peerH = payload['peerHeightMm'];
    final durationMs = payload['durationMs'];
    if (edgeIndex is! int ||
        edgeIndex < 0 ||
        edgeIndex >= InputSharingEdge.values.length ||
        offsetMm is! int ||
        offsetMm.abs() > 10000 ||
        peerW is! int ||
        peerW < 50 ||
        peerW > 5000 ||
        peerH is! int ||
        peerH < 50 ||
        peerH > 5000) {
      return false;
    }
    final duration = durationMs is int ? durationMs.clamp(300, 10000) : 2200;
    final target = await _resolveHighlightDisplay(peerId);
    if (target == null || _closed) return false;
    final edge = InputSharingEdge.values[edgeIndex];
    final localMm = inputDisplayPhysicalSizeMm(target);
    final peerMm = (widthMm: peerW, heightMm: peerH);
    final span = computeEdgeSpanFromOffsetMm(
      local: localMm,
      peer: peerMm,
      edge: edge,
      offsetMm: offsetMm,
    );
    await _showLocalHighlight(target.id, edge.index, span, duration);
    return true;
  }

  /// Returns the opposite screen edge across a shared desktop boundary.
  static InputSharingEdge _oppositeEdge(InputSharingEdge edge) =>
      switch (edge) {
        InputSharingEdge.left => InputSharingEdge.right,
        InputSharingEdge.right => InputSharingEdge.left,
        InputSharingEdge.top => InputSharingEdge.bottom,
        InputSharingEdge.bottom => InputSharingEdge.top,
      };

  /// Sends one preview update describing the peer's opposite edge and our
  /// selected display physical size so the peer draws its exact overlap bar.
  Future<void> _sendPeerEdgePreview(
    String peerId,
    InputSharingLayout layout,
  ) async {
    final sender = sendEdgePreview;
    if (_closed || sender == null) return;
    final localMm = await _resolveLocalDisplayMm(layout.displayId);
    if (localMm == null || _closed) return;
    await sender(peerId, {
      'active': true,
      'edge': _oppositeEdge(layout.edge).index,
      'offsetMm': -layout.offsetMm,
      'peerWidthMm': localMm.widthMm,
      'peerHeightMm': localMm.heightMm,
      'durationMs': 2200,
    });
  }

  /// Resolves the physical size in mm for [displayId] using cached or live info.
  Future<InputSharingDisplaySizeMm?> _resolveLocalDisplayMm(
    String displayId,
  ) async {
    final cached = _cachedDisplayMm[displayId];
    if (cached != null) return cached;
    final displays = await _backend.displays(preferred: displayId);
    for (final d in displays) {
      _cachedDisplayMm[d.id] = inputDisplayPhysicalSizeMm(d);
    }
    return _cachedDisplayMm[displayId] ?? _owner?.localDisplay;
  }

  /// Resolves the local monitor on which to render an incoming peer preview.
  Future<InputSharingDisplay?> _resolveHighlightDisplay(String peerId) async {
    final preferred = _owner?.peerId == peerId
        ? _owner!.layout.displayId
        : null;
    final displays = await _backend.displays(preferred: preferred);
    if (displays.isEmpty) return null;
    if (preferred != null) {
      for (final d in displays) {
        if (d.id == preferred) return d;
      }
    }
    return displays.first;
  }

  /// Shows the local OS blue highlight bar through the injected or default channel.
  Future<void> _showLocalHighlight(
    String? displayId,
    int edge,
    ({int low, int high}) span,
    int durationMs,
  ) async {
    _edgeHighlightShown = true;
    final override = showLocalEdgeHighlight;
    if (override != null) {
      await override(displayId, edge, span, durationMs);
      return;
    }
    await DesktopInputSharingChannel.showEdgeHighlight(
      displayId: displayId,
      edge: edge,
      span: span,
      durationMs: durationMs,
    );
  }

  /// Hides the local OS blue highlight bar through the injected or default channel.
  Future<void> _hideLocalHighlight() async {
    _edgeHighlightShown = false;
    final override = hideLocalEdgeHighlight;
    if (override != null) {
      await override();
      return;
    }
    await DesktopInputSharingChannel.hideEdgeHighlight();
  }
}
