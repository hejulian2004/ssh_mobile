// Coordinates desktop input grants, native sessions and clipboard lifetime.
import 'dart:async';
import 'dart:convert';

import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:flutter/foundation.dart';

import 'input_sharing_clipboard_sync.dart';

/// Public failure categories contain no peer, route or native exception data.
enum InputSharingFailure { connection, desktop, status }

abstract interface class AppInputSharingBackend {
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

  /// Requests a connection and reports whether the adapter accepted it.
  Future<bool> start();

  /// Ends the session while keeping the adapter attached.
  Future<void> end();

  /// Releases this adapter and its network lease.
  Future<void> close();
}

/// Owns one adapter across routes and borrows LAN trust and network services.
final class AppInputSharingCoordinator extends ChangeNotifier
    implements CollaborationPort {
  AppInputSharingCoordinator({
    required AppInputSharingBackend backend,
    this.pollInterval = const Duration(milliseconds: 200),
    this.reattachInterval = const Duration(seconds: 2),
    this.clipboardSync,
  }) : _backend = backend {
    _pairings = backend.pairingChanges.listen((_) {
      unawaited(_ignore(_serial(_verifyCurrent)));
    });
  }

  final AppInputSharingBackend _backend;

  /// Optional ephemeral clipboard synchronizer bound to active sessions.
  final InputSharingClipboardSync? clipboardSync;

  /// Reports an unexpected loss once when leaving an active phase.
  void Function(InputSharingFailure failure)? onFailure;

  /// Optional diagnostic sink for recording disconnect and recovery events.
  void Function(String message)? onDiagnostic;

  /// Interval between native session status polls while attached.
  final Duration pollInterval;

  /// Interval between automatic re-attach attempts after display hot-plug.
  final Duration reattachInterval;
  late final StreamSubscription<void> _pairings;
  Future<void> _tail = Future<void>.value();
  Future<void>? _closing;
  bool _closed = false;
  bool _polling = false;
  bool _recovering = false;

  _Authorization? _owner;
  AppInputSharingSlot? _slot;
  Timer? _timer;
  Timer? _recoveryTimer;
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

  /// Returns the saved layout only if the current pairing still matches.
  @override
  Future<CollaborationSettings> settings(String peerId) => _serial(() async {
    final saved = await _saved();
    final authorized =
        saved?.peerId == peerId &&
        saved?.pairing == await _backend.pairing(peerId, activate: false);
    return (
      displays: await _backend.displays(),
      layout: authorized ? saved?.layout : null,
      authorized: authorized,
      permitted: await _backend.permitted(),
      missing: await _backend.missingPermissions(),
    );
  });

  /// Delegates an explicit permission request to the desktop.
  @override
  Future<bool> requestPermission(String kind) =>
      _backend.requestPermission(kind);

  /// Revalidates the saved pairing and retries attachment after display changes.
  Future<void> restore() => _ignore(
    _serial<void>(() async {
      final saved = await _saved();
      if (_closed || saved == null) return;
      if (await _backend.pairing(saved.peerId, activate: true) !=
          saved.pairing) {
        await _invalidate(saved.peerId);
        return;
      }
      if (await _validateLayout(saved.layout) != CollaborationResult.ok ||
          !await _attach(saved)) {
        _scheduleRecovery();
      }
    }),
  );

  /// Starts or stops input sharing for the saved peer from the desktop tray.
  Future<CollaborationResult> toggleSaved() async {
    final owner = _owner ?? await _saved();
    if (owner == null) return CollaborationResult.unavailable;
    if (_isActivePhase(_phase)) {
      await stop(owner.peerId);
      return CollaborationResult.ok;
    }
    return start(owner.peerId, owner.layout);
  }

  /// Retries the saved peer at launch while LAN discovery resolves its route.
  Future<void> autoConnectSaved({required bool Function() enabled}) async {
    for (var attempt = 0; attempt < 5; attempt++) {
      if (_closed || !enabled() || _isActivePhase(_phase)) return;
      final saved = _owner ?? await _saved();
      if (saved == null) return;
      final result = await start(saved.peerId, saved.layout);
      if (result != CollaborationResult.route) return;
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }

  /// Returns `true` when [phase] represents an active or connecting session.
  static bool _isActivePhase(CollaborationPhase phase) =>
      phase == CollaborationPhase.connecting ||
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
    final approval = _Authorization(peerId, pairing, layout);
    await _backend.save(approval.encode());
    return await _attach(approval)
        ? CollaborationResult.ok
        : CollaborationResult.unavailable;
  });

  /// Checks trust, display and direct reachability before starting a session.
  @override
  Future<CollaborationResult> start(
    String peerId,
    CollaborationLayout layout,
  ) => _serial(() async {
    if (_closed) return CollaborationResult.unavailable;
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
    if (!await _backend.prepareDirect(peerId, saved.pairing)) {
      return CollaborationResult.route;
    }
    final approval = _Authorization(peerId, saved.pairing, layout);
    if (!await _attach(approval)) return CollaborationResult.unavailable;
    if (layout != saved.layout) await _backend.save(approval.encode());
    final slot = _slot;
    if (_closed || slot == null) return CollaborationResult.unavailable;
    if (!await slot.start()) return CollaborationResult.busy;
    _setPhase(CollaborationPhase.connecting);
    return CollaborationResult.ok;
  });

  /// Protects another peer's active session from being replaced.
  bool _usesAnotherPeer(String peerId) =>
      _owner != null &&
      _owner!.peerId != peerId &&
      _phase != CollaborationPhase.ready &&
      _phase != CollaborationPhase.disconnected;

  /// Requires system access and a currently connected target display.
  Future<CollaborationResult> _validateLayout(
    CollaborationLayout layout,
  ) async {
    if (_closed) return CollaborationResult.unavailable;
    if (!await _backend.permitted()) return CollaborationResult.permission;
    final screens = await _backend.displays();
    return screens.any((entry) => entry.id == layout.displayId)
        ? CollaborationResult.ok
        : CollaborationResult.layout;
  }

  /// Reuses a matching live slot or releases it before attaching a new one.
  Future<bool> _attach(_Authorization approval) async {
    if (_closed) return false;
    final current = _owner;
    if (_slot != null &&
        current?.peerId == approval.peerId &&
        current?.pairing == approval.pairing &&
        current?.layout == approval.layout) {
      if (await _slot!.phase() != CollaborationPhase.off) return true;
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
    _owner = approval;
    _slot = slot;
    _setPhase(CollaborationPhase.ready);
    _syncClipboardState();
    _timer = Timer.periodic(pollInterval, (_) => _poll());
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
        _setPhase(phase);
        return;
      }
      onDiagnostic?.call('Input sharing native slot closed (previous=$_phase)');
    } catch (error) {
      failure = InputSharingFailure.status;
      onDiagnostic?.call(
        'Input sharing status poll failed: ${error.runtimeType}',
      );
    }
    final active = _isActivePhase(_phase);
    await _release();
    if (_closed) return;
    if (active) onFailure?.call(failure);
    await _recoverSaved();
    if (_slot == null && !_closed) _scheduleRecovery();
  }

  /// Retries the saved grant after display or desktop changes close the slot.
  void _scheduleRecovery() {
    if (_closed || _slot != null || _recoveryTimer != null) return;
    _recoveryTimer = Timer.periodic(reattachInterval, (_) {
      if (_closed || _recovering || _slot != null) return;
      _recovering = true;
      // Retry only after the previous recovery operation has finished.
      final attempt = _serial(_recoverSaved);
      unawaited(_ignore(attempt.whenComplete(() => _recovering = false)));
    });
  }

  /// Cancels any pending hot-plug recovery timer.
  void _cancelRecovery() {
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
  }

  /// Attempts to re-attach the saved authorization when its display is ready.
  Future<void> _recoverSaved() async {
    if (_closed || _slot != null) {
      _cancelRecovery();
      return;
    }
    final saved = await _saved();
    if (saved == null) {
      _cancelRecovery();
      return;
    }
    if (await _backend.pairing(saved.peerId, activate: true) != saved.pairing) {
      await _invalidate(saved.peerId);
      return;
    }
    if (await _validateLayout(saved.layout) != CollaborationResult.ok) return;
    await _attach(saved);
  }

  /// Updates clipboard eligibility before notifying observers of a phase change.
  void _setPhase(CollaborationPhase phase) {
    if (_phase == phase) return;
    final previous = _phase;
    _phase = phase;
    if (phase == CollaborationPhase.disconnected) {
      onDiagnostic?.call('Input sharing disconnected (previous=$previous)');
      if (!_closed && _isActivePhase(previous)) {
        onFailure?.call(InputSharingFailure.connection);
      }
    }
    _syncClipboardState();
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
    if (_owner?.peerId != peerId) return;
    await _slot?.end();
    _setPhase(CollaborationPhase.ready);
  });

  /// Serializes removal of the selected peer's authorization.
  @override
  Future<void> revoke(String peerId) => _serial(() => _invalidate(peerId));

  /// Clears the saved grant even if releasing the matching slot fails.
  Future<void> _invalidate(String peerId) async {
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
    _slot = null;
    _owner = null;
    _setPhase(CollaborationPhase.off);
    _syncClipboardState();
    await slot?.close();
  }

  /// Stops recovery immediately and queues one shutdown after pending work.
  Future<void> close() {
    _closed = true;
    _cancelRecovery();
    return _closing ??= _serial(() async {
      try {
        await _pairings.cancel();
      } finally {
        try {
          await _release();
          await clipboardSync?.close();
        } finally {
          super.dispose();
        }
      }
    });
  }
}

final class _Authorization {
  const _Authorization(this.peerId, this.pairing, this.layout);
  final String peerId;
  final String pairing;
  final CollaborationLayout layout;

  /// Stores the layout together with the peer and pairing it was approved for.
  String encode() => jsonEncode({
    'peer': peerId,
    'pairing': pairing,
    'layout': layout.toJson(),
  });

  /// Rejects malformed, oversized or incomplete saved grants.
  static _Authorization? decode(String? value) {
    if (value == null || value.length > 2048) return null;
    try {
      final json = jsonDecode(value);
      if (json is! Map<String, dynamic>) return null;
      final peer = json['peer'];
      final pairing = json['pairing'];
      final layout = CollaborationLayout.fromJson(json['layout']);
      if (peer is! String ||
          peer.isEmpty ||
          peer.length > 128 ||
          pairing is! String ||
          pairing.isEmpty ||
          pairing.length > 128 ||
          layout == null) {
        return null;
      }
      return _Authorization(peer, pairing, layout);
    } on FormatException {
      return null;
    }
  }
}
