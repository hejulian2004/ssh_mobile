// Coordinates desktop input grants, native sessions and clipboard lifetime.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'input_sharing_channel.dart';
import 'input_sharing_clipboard_sync.dart';
import 'input_sharing_geometry.dart';
import 'input_sharing_models.dart';

part 'input_sharing_authorization.dart';
part 'input_sharing_edge_preview.dart';
part 'input_sharing_keepalive.dart';
part 'input_sharing_routes.dart';
part 'input_sharing_layout.dart';
part 'input_sharing_recovery.dart';
part 'input_sharing_display_transaction.dart';

/// Owns one adapter across routes and borrows LAN trust and network services.
final class InputSharingCoordinator extends ChangeNotifier {
  /// Creates a coordinator backed by [backend] and optional [schedule],
  /// [clipboardSync], and [applyJitter] overrides.
  InputSharingCoordinator({
    required InputSharingBackend backend,
    this.schedule = const InputSharingSchedule(),
    this.clipboardSync,
    Duration Function(Duration base)? applyJitter,
  }) : _backend = backend,
       _applyJitter = applyJitter ?? _defaultKeepAliveJitter,
       _lastAutoConnect = backend.autoConnect,
       _lastPriority = backend.priority {
    _pairings = backend.pairingChanges.listen((_) {
      unawaited(_ignore(_serial(_verifyCurrent)));
    });
    _peerDiscoveries = backend.peerDiscoveries.listen(_onPeerDiscovered);
  }

  final InputSharingBackend _backend;

  /// Timing parameters for status polling, hot-plug recovery and backoff.
  final InputSharingSchedule schedule;

  /// Optional ephemeral clipboard synchronizer bound to active sessions.
  final InputSharingClipboardSync? clipboardSync;

  /// Optional encrypted LAN delivery. Never runs on the serialized grant queue.
  Future<bool> Function(String, String, Map<String, int>)? sendLayout;

  /// Optional encrypted LAN delivery for bounded (`<= 64 KB`) wallpaper thumbs.
  Future<bool> Function(String, String, Uint8List)? sendWallpaper;

  /// Optional encrypted LAN delivery for ephemeral edge alignment bar previews.
  Future<bool> Function(String, Map<String, Object>)? sendEdgePreview;

  /// Optional provider reporting whether a paired peer is currently online.
  bool Function(String peerId)? isPeerOnlineProvider;

  /// Optional override for displaying the local OS blue edge highlight bar.
  Future<void> Function(
    String? displayId,
    int edge,
    ({int low, int high}) span,
    int durationMs,
  )?
  showLocalEdgeHighlight;

  /// Optional override for hiding the local OS blue edge highlight bar.
  Future<void> Function()? hideLocalEdgeHighlight;

  /// Optional local device ID used for deterministic tie-breaking on
  /// simultaneous initial bootstrap grants.
  String? localDeviceId;

  /// Optional lazy provider returning the current host's local device ID when
  /// security/identity services initialize after coordinator construction.
  String? Function()? localDeviceIdProvider;

  final Duration Function(Duration base) _applyJitter;

  /// Reports an unexpected loss once when leaving an active phase.
  void Function(InputSharingFailure failure)? onFailure;

  /// Optional diagnostic sink for recording disconnect and recovery events.
  void Function(InputLogEvent, InputSharingPhase, int)? onDiagnostic;

  /// Only bounded metadata crosses the local diagnostic boundary.
  void _record(InputLogEvent event) =>
      onDiagnostic?.call(event, _phase, _owner?.layout.pollingRateHz ?? 0);

  /// Refresh the settings route even when the native phase is unchanged.
  void _notifyLayout() {
    if (!_closed) notifyListeners();
  }

  late final StreamSubscription<void> _pairings;
  late final StreamSubscription<String> _peerDiscoveries;
  Future<void> _tail = Future<void>.value();
  Future<void>? _closing;
  bool _closed = false;
  bool _edgeHighlightShown = false;
  bool _polling = false;
  bool _syncingLayout = false;
  bool _publishingLayout = false;
  bool _sendingWallpaper = false;
  bool _bootstrapGlare = false;
  bool _bootstrapTimedOut = false;
  bool _resumePending = false;
  int _statusTimeouts = 0;
  bool _recovering = false;
  bool _reconnecting = false;
  bool _keepAlivePaused = false;
  bool _keepAliveDialing = false;
  bool _suppressFailure = false;
  bool _lastAutoConnect;
  InputSharingRoute _lastPriority;
  bool? _lastTrayActive;
  bool? _lastTrayReconnecting;
  bool? _fallbackRadio;
  bool? _listening;
  int _backoffStep = 0;
  int _layoutSyncStep = 0;
  int _keepAliveGeneration = 0;
  Object? _pairingIntent;
  Object? _starting;
  Object? _probe;
  String? _savedPeerId;
  Completer<void>? _probeCompleter;
  DateTime? _lastDiscoveryKick;

  _Authorization? _owner;
  ({String peerId, Uint8List bytes})? _peerWallpaper;
  String? _sentWallpaperKey;
  ({String peerId, String pairing, Stopwatch age})? _resumeDisplay;
  InputSharingSlot? _slot;
  Timer? _timer;
  Timer? _recoveryTimer;
  Timer? _reconnectTimer;
  Timer? _resumeTimer;
  Timer? _displayRevertTimer;
  Timer? _layoutSyncTimer;
  Timer? _previewThrottleTimer;
  ({String peerId, InputSharingLayout layout})? _pendingPreview;
  final Map<String, InputSharingDisplaySizeMm> _cachedDisplayMm = {};
  _PendingDisplayTx? _pendingDisplay;
  InputSharingPhase _phase = InputSharingPhase.off;

  /// Queues operations in order while returning errors to the original caller.
  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = _ignore(result);
    return result;
  }

  /// Absorbs background errors so later cleanup can still run.
  static Future<void> _ignore(Future<Object?> future) async {
    try {
      await future;
    } catch (_) {
      // Callers report bounded status. Serialized cleanup must remain usable.
    }
  }

  /// Validates the stored authorization before any attempt to reuse it.
  Future<_Authorization?> _saved() async =>
      _Authorization.decode(await _backend.load());

  /// Shows an active phase only to the peer that owns the slot.
  InputSharingPhase phaseFor(String peerId) =>
      _owner?.peerId == peerId ? _phase : InputSharingPhase.off;

  /// Reports whether background keep-alive is retrying [peerId].
  bool reconnectingFor(String peerId) => _isReconnectingFor(peerId);

  /// Reports whether [peerId] has a local layout edit awaiting peer sync.
  bool layoutSyncPendingFor(String peerId) =>
      _owner?.peerId == peerId && _owner!.needsSync;

  /// Reports whether the coordinator currently holds an established session.
  bool get hasConnectedSession => _isConnectedPhase(_phase);

  /// Notifies observers only while the coordinator remains open.
  void _notifyChanged() {
    if (!_closed) notifyListeners();
  }

  /// Re-evaluates keep-alive and listener preferences after settings change.
  Future<void> onSettingsChanged() => _ignore(_serial(_applySettingsChange));

  /// Reports any unconfirmed local OS display arrangement transaction.
  PendingDisplayArrangement? get pendingDisplayArrangement =>
      _pendingDisplay?.publicState;

  /// Applies validated local OS monitor origins with 15-second auto-revert.
  Future<DisplayArrangementOutcome> applyDisplayArrangement(
    String peerId,
    List<InputDisplayOrigin> origins,
  ) => _applyDisplayArrangement(peerId, origins);

  /// Confirms the pending local OS monitor arrangement and syncs edge changes.
  Future<bool> confirmDisplayArrangement(String peerId) =>
      _confirmDisplayArrangement(peerId);

  /// Reverts the unconfirmed local OS monitor arrangement and restores state.
  Future<DisplayArrangementOutcome> revertDisplayArrangement() =>
      _revertDisplayArrangement();

  /// Returns the saved layout only if the current pairing still matches.
  Future<InputSharingSettingsSnapshot> settings(String peerId) =>
      _serial(() => _readSettings(peerId));

  /// Delegates an explicit permission request to the desktop.
  Future<bool> requestPermission(String kind) =>
      _backend.requestPermission(kind);

  /// Revalidates the saved pairing, attaches its adapter and arms keep-alive.
  Future<void> restore() => _restoreKeepAlive();

  /// Starts, pauses or stops input sharing for the saved peer from the tray.
  Future<InputSharingResult> toggleSaved({bool chooseBluetooth = false}) =>
      _toggleSavedKeepAlive(chooseBluetooth: chooseBluetooth);

  /// Pauses background keep-alive and ends any live session for the saved peer.
  Future<void> stopSaved() => _stopSavedKeepAlive();

  /// Resumes background keep-alive for the saved peer and retries immediately.
  Future<bool> retrySaved() => _retrySavedKeepAlive();

  /// Returns `true` when [phase] represents an active or connecting session.
  static bool _isActivePhase(InputSharingPhase phase) =>
      phase == InputSharingPhase.connecting || _isConnectedPhase(phase);

  /// Returns `true` when [phase] is mid-handshake or actively holding remote
  /// input controls (crossing, controlling, or receiving).
  static bool _holdsRemoteControls(InputSharingPhase phase) =>
      phase == InputSharingPhase.connecting ||
      phase == InputSharingPhase.crossing ||
      phase == InputSharingPhase.controlling ||
      phase == InputSharingPhase.receiving;

  /// Returns `true` when [phase] represents an established peer session.
  static bool _isConnectedPhase(InputSharingPhase phase) =>
      phase == InputSharingPhase.local ||
      phase == InputSharingPhase.crossing ||
      phase == InputSharingPhase.controlling ||
      phase == InputSharingPhase.receiving ||
      phase == InputSharingPhase.standby;

  /// Saves approval for the current pairing before attaching its adapter.
  Future<InputSharingResult> authorize(
    String peerId,
    InputSharingLayout layout,
  ) => _serial(() async {
    final validation = await _validateLayout(layout);
    if (_closed || validation != InputSharingResult.ok) return validation;
    final pairing = await _backend.pairing(peerId, activate: true);
    if (pairing == null || _closed) return InputSharingResult.trust;
    if (_usesAnotherPeer(peerId)) return InputSharingResult.busy;
    final wasSame = (await _saved())?.peerId == peerId;
    if (!wasSame) _keepAlivePaused = true;
    _savedPeerId = peerId;
    final approval = await _editedGrant(peerId, pairing, layout);
    await _backend.save(approval.encode());
    final attached = await _attach(approval);
    if (attached && wasSame && _shouldKeepAlive && !_isActivePhase(_phase)) {
      _resetBackoff();
      _kickKeepAlive();
    }
    return attached ? InputSharingResult.ok : InputSharingResult.unavailable;
  }).then(_publishSaved);

  /// Checks trust, display and direct reachability before starting a session.
  Future<InputSharingResult> start(String peerId, InputSharingLayout layout) =>
      _startWithKeepAlive(peerId, layout, _Launch.manual);

  /// Only show the system picker after Bluetooth is enabled in settings.
  bool get bluetoothEnabled => _backend.priority != InputSharingRoute.lanOnly;

  /// An explicit selection overrides the route order for this attempt only.
  Future<InputSharingResult> pairAndStart(
    String peerId,
    InputSharingLayout layout,
  ) => _startWithKeepAlive(peerId, layout, _Launch.choose);

  /// Resumes keep-alive for an explicit start and schedules backoff if offline.
  Future<InputSharingResult> _startWithKeepAlive(
    String peerId,
    InputSharingLayout layout,
    _Launch launch,
  ) async {
    _keepAlivePaused = false;
    _resetBackoff();
    _cancelKeepAlive();
    final result = await _requestStart(peerId, layout, launch);
    final retryable =
        result == InputSharingResult.route ||
        result == InputSharingResult.pairing ||
        result == InputSharingResult.cancelled;
    if (retryable && _shouldKeepAlive && !_isActivePhase(_phase)) {
      _scheduleReconnect();
    }
    return result;
  }

  /// Attach only after validating the saved application identity.
  Future<InputSharingResult> _prepareStart(
    String peerId,
    InputSharingLayout layout,
  ) async {
    if (_closed) return InputSharingResult.unavailable;
    if (_pairingIntent != null) return InputSharingResult.busy;
    final saved = await _saved();
    if (saved == null || saved.peerId != peerId) {
      return InputSharingResult.trust;
    }
    if (_usesAnotherPeer(peerId)) return InputSharingResult.busy;
    final validation = await _validateLayout(layout);
    if (validation != InputSharingResult.ok) return validation;
    if (await _backend.pairing(peerId, activate: true) != saved.pairing) {
      await _invalidate(peerId);
      return InputSharingResult.trust;
    }
    if (_isActivePhase(_phase)) return InputSharingResult.busy;
    final unchanged = _owner?.layout == layout && _owner?.peerId == peerId;
    final approval = saved.edited(
      layout,
      localDisplay: await _resolveLocalDisplaySize(layout.displayId),
    );
    if (!await _attach(approval)) return InputSharingResult.unavailable;
    if ((!unchanged && layout != saved.layout) ||
        approval.localDisplay != saved.localDisplay) {
      await _backend.save(approval.encode());
    }
    return _closed || _slot == null
        ? InputSharingResult.unavailable
        : InputSharingResult.ok;
  }

  /// Protects another peer's active session from being replaced.
  bool _usesAnotherPeer(String peerId) =>
      _owner != null &&
      _owner!.peerId != peerId &&
      _phase != InputSharingPhase.ready &&
      _phase != InputSharingPhase.disconnected;

  /// Reuses a matching live slot or releases it before attaching a new one.
  Future<bool> _attach(_Authorization approval, {bool autoKick = false}) async {
    if (_closed) return false;
    final current = _owner;
    if (_slot != null &&
        current?.peerId == approval.peerId &&
        current?.pairing == approval.pairing &&
        current?.layout == approval.layout) {
      if (await _slot!.phase() != InputSharingPhase.off) {
        _owner = approval;
        return true;
      }
    }
    await _release();
    if (_closed) return false;
    final slot = await _backend.attach(
      approval.peerId,
      approval.pairing,
      approval.layout,
    );
    if (slot == null) return false;
    if (_closed) {
      await slot.close();
      return false;
    }
    _cancelRecovery();
    _savedPeerId = approval.peerId;
    _owner = approval;
    _slot = slot;
    await _configureListener(slot);
    _setPhase(InputSharingPhase.ready);
    _timer = Timer.periodic(schedule.pollInterval, (_) => _poll());
    _syncKeepAliveTray();
    if (autoKick && _shouldKeepAlive) {
      _resetBackoff();
      scheduleMicrotask(_kickKeepAlive);
    }
    return true;
  }

  bool _deferred = false;

  /// Updates clipboard eligibility before notifying observers of a phase change.
  void _setPhase(InputSharingPhase phase) {
    if (_phase == phase) return;
    final previous = _phase;
    _phase = phase;
    _record(InputLogEvent.phase);
    if (!_isActivePhase(phase)) _probe = null;
    if (phase == InputSharingPhase.disconnected) {
      if (!_closed &&
          !_suppressFailure &&
          _isActivePhase(previous) &&
          !_shouldKeepAlive) {
        onFailure?.call(InputSharingFailure.connection);
      }
    }
    _applyDeferred();
    _syncClipboardState();
    _syncKeepAliveTray();
    if (!_closed) notifyListeners();
  }

  /// Synchronizes the ephemeral clipboard sync worker with the active session.
  void _syncClipboardState() {
    clipboardSync?.updateSession(
      peerId: _owner?.peerId,
      enabled: _owner?.layout.syncClipboard ?? false,
      phase: _phase,
    );
  }

  /// Revokes access if the LAN pairing was replaced or removed.
  Future<void> _verifyCurrent() async {
    if (_closed) return;
    final approval = _owner ?? await _saved();
    if (approval != null &&
        await _backend.pairing(approval.peerId, activate: false) !=
            approval.pairing) {
      await _invalidate(approval.peerId);
    }
  }

  /// Ends only the selected peer's session and keeps its authorization.
  Future<void> stop(String peerId) => _serial(() async {
    if (_resumeDisplay?.peerId == peerId) _resumeDisplay = null;
    if (_owner?.peerId != peerId && _savedPeerId != peerId) return;
    _keepAlivePaused = true;
    _cancelKeepAlive();
    _cancelPendingResume();
    _fallbackRadio = null;
    _starting = null;
    _pairingIntent = null;
    await _slot?.end();
    if (_slot != null) _setPhase(InputSharingPhase.ready);
    _syncKeepAliveTray();
    if (!_closed) notifyListeners();
  });

  /// Serializes removal of the selected peer's authorization.
  Future<void> revoke(String peerId) => _serial(() => _invalidate(peerId));

  /// Clears the saved grant even if releasing the matching slot fails.
  Future<void> _invalidate(String peerId) async {
    if (_savedPeerId == peerId || _owner?.peerId == peerId) {
      _savedPeerId = null;
      _keepAlivePaused = false;
      _cancelKeepAlive();
    }
    _cancelRecovery();
    _cancelPendingResume();
    _cancelLayoutSyncRetry();
    if (_peerWallpaper?.peerId == peerId) _peerWallpaper = null;
    if (_sentWallpaperKey?.startsWith('$peerId:') == true) {
      _sentWallpaperKey = null;
    }
    try {
      if (_owner?.peerId == peerId) await _release();
    } finally {
      if ((await _saved())?.peerId == peerId) await _backend.save(null);
    }
  }

  /// Stops polling and detaches clipboard state before closing the slot.
  Future<void> _release() async {
    final slot = _slot;
    _timer?.cancel();
    _timer = null;
    _fallbackRadio = null;
    _starting = null;
    _pairingIntent = null;
    _probe = null;
    _listening = null;
    _slot = null;
    _owner = null;
    _statusTimeouts = 0;
    _setPhase(InputSharingPhase.off);
    await slot?.close();
  }

  /// Stops recovery immediately and queues one shutdown after pending work.
  Future<void> close() {
    _closed = true;
    _previewThrottleTimer?.cancel();
    _previewThrottleTimer = null;
    _pendingPreview = null;
    _cancelKeepAlive();
    _cancelRecovery();
    _cancelPendingResume();
    _cancelLayoutSyncRetry();
    return _closing ??= _serial(_shutdown);
  }

  /// Cancels backend subscriptions before releasing owned runtime resources.
  Future<void> _shutdown() async {
    try {
      sendLayout = null;
      sendWallpaper = null;
      sendEdgePreview = null;
      if (_edgeHighlightShown) await _hideLocalHighlight();
      await _pairings.cancel();
    } finally {
      try {
        await _peerDiscoveries.cancel();
      } finally {
        await _closeOwnedResources();
      }
    }
  }

  /// Releases the native slot, clipboard bridge, and notifier state in order.
  Future<void> _closeOwnedResources() async {
    try {
      await _revertPendingOnShutdown();
      await _release();
    } finally {
      try {
        await clipboardSync?.close();
      } finally {
        super.dispose();
      }
    }
  }
}
