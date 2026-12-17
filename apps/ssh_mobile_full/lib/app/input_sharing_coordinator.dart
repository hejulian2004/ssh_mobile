import 'dart:async';
import 'dart:convert';

import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:flutter/foundation.dart';

import 'input_sharing_clipboard_sync.dart';

abstract interface class AppInputSharingBackend {
  Stream<void> get pairingChanges;
  Future<String?> load();
  Future<void> save(String? value);
  Future<String?> pairing(String peerId, {required bool activate});
  Future<bool> prepareDirect(String peerId, String pairing);
  Future<bool> permitted();

  /// Kinds still closed. Each value opens one system settings list.
  Future<List<String>> missingPermissions();
  Future<bool> requestPermission(String kind);
  Future<List<CollaborationDisplay>> displays();
  Future<AppInputSharingSlot?> attach(
    String peerId,
    String pairing,
    CollaborationLayout layout,
  );
}

abstract interface class AppInputSharingSlot {
  Future<CollaborationPhase> phase();
  Future<bool> start();
  Future<void> end();
  Future<void> close();
}

/// Owns one native input adapter independently of the route. The backend
/// borrows the existing network runtime and LAN identity authority.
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

  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = _ignore(result);
    return result;
  }

  static Future<void> _ignore(Future<Object?> future) async {
    try {
      await future;
    } catch (_) {
      // Callers report bounded status. Serialized cleanup must remain usable.
    }
  }

  Future<_Authorization?> _saved() async =>
      _Authorization.decode(await _backend.load());

  @override
  CollaborationPhase phaseFor(String peerId) =>
      _owner?.peerId == peerId ? _phase : CollaborationPhase.off;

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

  @override
  Future<bool> requestPermission(String kind) =>
      _backend.requestPermission(kind);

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

  /// Automatically connects in the background to the last authorized peer,
  /// retrying briefly while LAN discovery resolves the peer route on launch.
  Future<void> autoConnectSaved({required bool Function() enabled}) async {
    for (var attempt = 0; attempt < 5; attempt++) {
      if (_closed || !enabled() || _isActivePhase(_phase)) return;
      final saved = _owner ?? await _saved();
      if (saved == null) return;
      final result = await start(saved.peerId, saved.layout);
      if (result == CollaborationResult.ok ||
          result != CollaborationResult.route) {
        return;
      }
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

  bool _usesAnotherPeer(String peerId) =>
      _owner != null &&
      _owner!.peerId != peerId &&
      _phase != CollaborationPhase.ready &&
      _phase != CollaborationPhase.disconnected;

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

  void _poll() {
    if (_closed || _polling) return;
    _polling = true;
    unawaited(
      _ignore(
        _serial<void>(() async {
          var lost = false;
          try {
            final slot = _slot;
            if (_closed || slot == null) return;
            final phase = await slot.phase().timeout(
              const Duration(seconds: 2),
            );
            if (phase == CollaborationPhase.off) {
              onDiagnostic?.call(
                'Input sharing native slot closed (previous=$_phase)',
              );
              lost = true;
              await _release();
            } else {
              _setPhase(phase);
            }
          } catch (error) {
            onDiagnostic?.call(
              'Input sharing status poll failed: ${error.runtimeType}',
            );
            lost = true;
            await _release();
          } finally {
            _polling = false;
          }
          if (lost && !_closed) {
            await _recoverSaved();
            if (_slot == null && !_closed) _scheduleRecovery();
          }
        }),
      ),
    );
  }

  /// Schedules periodic re-attach attempts after a display hot-plug or desktop
  /// transition closes the native slot while an authorization is still saved.
  void _scheduleRecovery() {
    if (_closed || _slot != null || _recoveryTimer != null) return;
    _recoveryTimer = Timer.periodic(reattachInterval, (_) {
      if (_closed || _recovering || _slot != null) return;
      _recovering = true;
      unawaited(
        _ignore(
          _serial<void>(() async {
            try {
              await _recoverSaved();
            } finally {
              _recovering = false;
            }
          }),
        ),
      );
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

  void _setPhase(CollaborationPhase phase) {
    if (_phase == phase) return;
    final previous = _phase;
    _phase = phase;
    if (phase == CollaborationPhase.disconnected) {
      onDiagnostic?.call('Input sharing disconnected (previous=$previous)');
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

  Future<void> _verifyCurrent() async {
    if (_closed) return;
    final approval = _owner ?? await _saved();
    if (approval != null &&
        await _backend.pairing(approval.peerId, activate: false) !=
            approval.pairing) {
      await _invalidate(approval.peerId);
    }
  }

  @override
  Future<void> stop(String peerId) => _serial(() async {
    if (_owner?.peerId == peerId) await _slot?.end();
  });

  @override
  Future<void> revoke(String peerId) => _serial(() => _invalidate(peerId));

  Future<void> _invalidate(String peerId) async {
    _cancelRecovery();
    try {
      if (_owner?.peerId == peerId) await _release();
    } finally {
      if ((await _saved())?.peerId == peerId) await _backend.save(null);
    }
  }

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

  String encode() => jsonEncode({
    'peer': peerId,
    'pairing': pairing,
    'layout': layout.toJson(),
  });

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
