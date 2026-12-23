// Coordinates desktop input grants, native sessions and clipboard lifetime.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:flutter/foundation.dart';

import '../services/app_settings.dart' show InputSharingRoute;
import 'input_sharing_clipboard_sync.dart';
import 'input_sharing_journal.dart';

part 'input_sharing_keepalive.dart';
part 'input_sharing_routes.dart';
part 'input_sharing_layout.dart';

/// Owns one adapter across routes and borrows LAN trust and network services.
final class AppInputSharingCoordinator extends ChangeNotifier
    implements CollaborationPort {
  /// Creates a coordinator backed by [backend] and optional [schedule],
  /// [clipboardSync], and [applyJitter] overrides.
  AppInputSharingCoordinator({
    required AppInputSharingBackend backend,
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

  final AppInputSharingBackend _backend;

  /// Timing parameters for status polling, hot-plug recovery and backoff.
  final InputSharingSchedule schedule;

  /// Optional ephemeral clipboard synchronizer bound to active sessions.
  final InputSharingClipboardSync? clipboardSync;

  /// Optional encrypted LAN delivery. Never runs on the serialized grant queue.
  Future<bool> Function(String, String, Map<String, int>)? sendLayout;

  final Duration Function(Duration base) _applyJitter;

  /// Reports an unexpected loss once when leaving an active phase.
  void Function(InputSharingFailure failure)? onFailure;

  /// Optional diagnostic sink for recording disconnect and recovery events.
  void Function(InputLogEvent, CollaborationPhase, int)? onDiagnostic;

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
  bool _polling = false;
  bool _recovering = false;
  bool _reconnecting = false;
  bool _keepAlivePaused = false;
  bool _keepAliveDialing = false;
  bool _lastAutoConnect;
  InputSharingRoute _lastPriority;
  bool? _lastTrayActive;
  bool? _lastTrayReconnecting;
  bool? _fallbackRadio;
  bool? _listening;
  int _backoffStep = 0;
  int _keepAliveGeneration = 0;
  Object? _pairingIntent;
  Object? _starting;
  Object? _probe;
  String? _savedPeerId;
  Completer<void>? _probeCompleter;
  DateTime? _lastDiscoveryKick;

  _Authorization? _owner;
  ({String peerId, String pairing, Stopwatch age})? _resumeDisplay;
  AppInputSharingSlot? _slot;
  Timer? _timer;
  Timer? _recoveryTimer;
  Timer? _reconnectTimer;
  CollaborationPhase _phase = CollaborationPhase.off;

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
  @override
  CollaborationPhase phaseFor(String peerId) =>
      _owner?.peerId == peerId ? _phase : CollaborationPhase.off;

  /// Reports whether background keep-alive is retrying [peerId].
  @override
  bool reconnectingFor(String peerId) => _isReconnectingFor(peerId);

  /// Reports whether the coordinator currently holds an established session.
  bool get hasConnectedSession => _isConnectedPhase(_phase);

  /// Notifies observers only while the coordinator remains open.
  void _notifyChanged() {
    if (!_closed) notifyListeners();
  }

  /// Re-evaluates keep-alive and listener preferences after settings change.
  Future<void> onSettingsChanged() => _ignore(_serial(_applySettingsChange));

  /// Returns the saved layout only if the current pairing still matches.
  @override
  Future<CollaborationSettings> settings(String peerId) => _serial(() async {
    final saved = await _saved();
    final authorized =
        saved?.peerId == peerId &&
        saved?.pairing == await _backend.pairing(peerId, activate: false);
    final screens = await _backend.displays(
      preferred: authorized ? saved?.layout.displayId : null,
    );
    return (
      displays: screens,
      layout: authorized && saved != null
          ? _visibleTarget(saved, screens).layout
          : null,
      authorized: authorized,
      permitted: await _backend.permitted(),
      missing: await _backend.missingPermissions(),
    );
  });

  /// Delegates an explicit permission request to the desktop.
  @override
  Future<bool> requestPermission(String kind) =>
      _backend.requestPermission(kind);

  /// Revalidates the saved pairing, attaches its adapter and arms keep-alive.
  Future<void> restore() => _restoreKeepAlive();

  /// Starts, pauses or stops input sharing for the saved peer from the tray.
  Future<CollaborationResult> toggleSaved({bool chooseBluetooth = false}) =>
      _toggleSavedKeepAlive(chooseBluetooth: chooseBluetooth);

  /// Pauses background keep-alive and ends any live session for the saved peer.
  Future<void> stopSaved() => _stopSavedKeepAlive();

  /// Resumes background keep-alive for the saved peer and retries immediately.
  Future<bool> retrySaved() => _retrySavedKeepAlive();

  /// Returns `true` when [phase] represents an active or connecting session.
  static bool _isActivePhase(CollaborationPhase phase) =>
      phase == CollaborationPhase.connecting || _isConnectedPhase(phase);

  /// Returns `true` when [phase] represents an established peer session.
  static bool _isConnectedPhase(CollaborationPhase phase) =>
      phase == CollaborationPhase.local ||
      phase == CollaborationPhase.crossing ||
      phase == CollaborationPhase.controlling ||
      phase == CollaborationPhase.receiving ||
      phase == CollaborationPhase.standby;

  /// Saves approval for the current pairing before attaching its adapter.
  @override
  Future<CollaborationResult> authorize(
    String peerId,
    CollaborationLayout layout,
  ) => _serial(() async {
    final validation = await _validateLayout(layout);
    if (_closed || validation != CollaborationResult.ok) return validation;
    final pairing = await _backend.pairing(peerId, activate: true);
    if (pairing == null || _closed) return CollaborationResult.trust;
    if (_usesAnotherPeer(peerId)) return CollaborationResult.busy;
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
    return attached ? CollaborationResult.ok : CollaborationResult.unavailable;
  }).then(_publishSaved);

  /// Checks trust, display and direct reachability before starting a session.
  @override
  Future<CollaborationResult> start(
    String peerId,
    CollaborationLayout layout,
  ) => _startWithKeepAlive(peerId, layout, _Launch.manual);

  /// Only show the system picker after Bluetooth is enabled in settings.
  @override
  bool get bluetoothEnabled => _backend.priority != InputSharingRoute.lanOnly;

  /// An explicit selection overrides the route order for this attempt only.
  @override
  Future<CollaborationResult> pairAndStart(
    String peerId,
    CollaborationLayout layout,
  ) => _startWithKeepAlive(peerId, layout, _Launch.choose);

  /// Resumes keep-alive for an explicit start and schedules backoff if offline.
  Future<CollaborationResult> _startWithKeepAlive(
    String peerId,
    CollaborationLayout layout,
    _Launch launch,
  ) async {
    _keepAlivePaused = false;
    _resetBackoff();
    _cancelKeepAlive();
    final result = await _requestStart(peerId, layout, launch);
    final retryable =
        result == CollaborationResult.route ||
        result == CollaborationResult.pairing ||
        result == CollaborationResult.cancelled;
    if (retryable && _shouldKeepAlive && !_isActivePhase(_phase)) {
      _scheduleReconnect();
    }
    return result;
  }

  /// Attach only after validating the saved application identity.
  Future<CollaborationResult> _prepareStart(
    String peerId,
    CollaborationLayout layout,
  ) async {
    if (_closed) return CollaborationResult.unavailable;
    if (_pairingIntent != null) return CollaborationResult.busy;
    final saved = await _saved();
    if (saved == null || saved.peerId != peerId) {
      return CollaborationResult.trust;
    }
    if (_usesAnotherPeer(peerId)) return CollaborationResult.busy;
    final validation = await _validateLayout(layout);
    if (validation != CollaborationResult.ok) return validation;
    if (await _backend.pairing(peerId, activate: true) != saved.pairing) {
      await _invalidate(peerId);
      return CollaborationResult.trust;
    }
    if (_isActivePhase(_phase)) return CollaborationResult.busy;
    // Starting the current automatic target must not replace the saved external.
    final unchanged = _owner?.layout == layout && _owner?.peerId == peerId;
    final approval = saved.edited(layout);
    if (!await _attach(approval)) return CollaborationResult.unavailable;
    if (!unchanged && layout != saved.layout) {
      await _backend.save(approval.encode());
    }
    return _closed || _slot == null
        ? CollaborationResult.unavailable
        : CollaborationResult.ok;
  }

  /// Protects another peer's active session from being replaced.
  bool _usesAnotherPeer(String peerId) =>
      _owner != null &&
      _owner!.peerId != peerId &&
      _phase != CollaborationPhase.ready &&
      _phase != CollaborationPhase.disconnected;

  /// Reuses a matching live slot or releases it before attaching a new one.
  Future<bool> _attach(_Authorization approval, {bool autoKick = false}) async {
    if (_closed) return false;
    final current = _owner;
    if (_slot != null &&
        current?.peerId == approval.peerId &&
        current?.pairing == approval.pairing &&
        current?.layout == approval.layout) {
      if (await _slot!.phase() != CollaborationPhase.off) {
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
    _setPhase(CollaborationPhase.ready);
    _timer = Timer.periodic(schedule.pollInterval, (_) => _poll());
    _syncKeepAliveTray();
    if (autoKick && _shouldKeepAlive) {
      _resetBackoff();
      scheduleMicrotask(_kickKeepAlive);
    }
    return true;
  }

  /// Polls once at a time and recovers a lost or unresponsive native slot.
  void _poll() {
    if (_closed || _polling) return;
    _polling = true;
    // Serialize with user actions so an intentional stop cannot race a poll.
    unawaited(
      _ignore(_serial(_checkSlot).whenComplete(() => _polling = false)),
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
      if (phase != CollaborationPhase.off) {
        await _applyLivePhase(slot, phase);
        return;
      }
      _record(InputLogEvent.slotClosed);
    } catch (_) {
      failure = InputSharingFailure.status;
      _record(InputLogEvent.statusFailed);
    }
    await _handleClosedSlot(slot, failure);
  }

  bool _deferred = false;

  /// Updates clipboard eligibility before notifying observers of a phase change.
  void _setPhase(CollaborationPhase phase) {
    if (_phase == phase) return;
    final previous = _phase;
    _phase = phase;
    _record(InputLogEvent.phase);
    if (!_isActivePhase(phase)) _probe = null;
    if (phase == CollaborationPhase.disconnected) {
      if (!_closed && _isActivePhase(previous) && !_shouldKeepAlive) {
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
  @override
  Future<void> stop(String peerId) => _serial(() async {
    if (_resumeDisplay?.peerId == peerId) _resumeDisplay = null;
    if (_owner?.peerId != peerId && _savedPeerId != peerId) return;
    _keepAlivePaused = true;
    _cancelKeepAlive();
    _fallbackRadio = null;
    _starting = null;
    _pairingIntent = null;
    await _slot?.end();
    if (_slot != null) _setPhase(CollaborationPhase.ready);
    _syncKeepAliveTray();
    if (!_closed) notifyListeners();
  });

  /// Serializes removal of the selected peer's authorization.
  @override
  Future<void> revoke(String peerId) => _serial(() => _invalidate(peerId));

  /// Clears the saved grant even if releasing the matching slot fails.
  Future<void> _invalidate(String peerId) async {
    if (_savedPeerId == peerId || _owner?.peerId == peerId) {
      _savedPeerId = null;
      _keepAlivePaused = false;
      _cancelKeepAlive();
    }
    _cancelRecovery();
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
    _setPhase(CollaborationPhase.off);
    await slot?.close();
  }

  /// Stops recovery immediately and queues one shutdown after pending work.
  Future<void> close() {
    _closed = true;
    _cancelKeepAlive();
    _cancelRecovery();
    return _closing ??= _serial(_shutdown);
  }

  /// Cancels backend subscriptions before releasing owned runtime resources.
  Future<void> _shutdown() async {
    try {
      sendLayout = null;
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
