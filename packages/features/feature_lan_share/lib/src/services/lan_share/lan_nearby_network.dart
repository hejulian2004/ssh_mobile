// Temporary network ownership is independent of the short BLE scan.
import 'dart:async';
import 'package:flutter/foundation.dart';

/// The platform only releases reservations acquired for the supplied ID.
abstract interface class LanShareNearbyNetworkPort {
  /// Request a local hotspot after explicit consent.
  Future<NearbyNetworkLease> create(int id);

  /// Cancel pending creation or release this reservation. Idempotent.
  Future<void> release(int id);

  /// System callbacks for unexpected network loss.
  Stream<int> get interruptions;
}

/// In-memory system credentials for display to the local user only.
final class NearbyNetworkLease {
  /// Never persist or log the SSID or password.
  NearbyNetworkLease(this.id, this.ssid, this.password);
  final int id;
  final String ssid, password;
}

/// Keep the network alive while the user joins or shares files.
final class LanNearbyNetworkCoordinator extends ChangeNotifier {
  /// Interruptions only apply to the exact reservation.
  LanNearbyNetworkCoordinator(this._port) {
    _events = _port.interruptions.listen((id) {
      if (_active == id) {
        _failed = true;
        unawaited(stop());
      }
    });
  }
  final LanShareNearbyNetworkPort _port;
  late final StreamSubscription<int> _events;
  int _generation = 0;
  int? _active;
  NearbyNetworkLease? _lease;
  bool _closed = false;
  bool _failed = false;
  Timer? _idle;
  Future<void> _drain = Future.value();

  /// Exposes no credentials until the platform confirms readiness.
  NearbyNetworkLease? get lease => _lease;

  /// Blocks duplicate starts and permits pending cancellation.
  bool get starting => _active != null && _lease == null;

  /// Stable failure state with no sensitive platform details.
  bool get failed => _failed;

  /// Backstop abandoned reservations without interrupting an active transfer.
  void _watchIdle(bool Function()? busy) {
    _idle = Timer(const Duration(minutes: 10), () {
      if (busy?.call() == true) {
        _watchIdle(busy);
      } else {
        unawaited(stop());
      }
    });
  }

  /// Limit permission and adapter waits and reject stale system callbacks.
  Future<void> create({bool Function()? busy}) async {
    if (_closed || _active != null) return;
    final id = ++_generation;
    _active = id;
    _failed = false;
    notifyListeners();
    try {
      final acquired = await _port
          .create(id)
          .timeout(const Duration(seconds: 45));
      if (_active != id) return;
      if (acquired.id != id ||
          acquired.ssid.isEmpty ||
          acquired.password.length < 8) {
        throw StateError('Invalid hotspot reservation');
      }
      _lease = acquired;
      _watchIdle(busy);
      notifyListeners();
    } on Object {
      if (_active == id) {
        _failed = true;
        await stop();
      }
    }
  }

  /// Drop credentials before any async cleanup and never affect user networks.
  Future<void> stop() {
    final id = _active;
    if (id == null) return _drain;
    _idle?.cancel();
    _lease = null;
    _active = null;
    _drain = Future.sync(() => _port.release(id)).catchError((Object _) {
      _failed = true;
    });
    if (!_closed) notifyListeners();
    return _drain;
  }

  /// Close the module's reservation and system event binding.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await stop();
    await _events.cancel();
    dispose();
  }
}
