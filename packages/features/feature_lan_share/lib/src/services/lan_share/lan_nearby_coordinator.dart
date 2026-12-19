// Keeps BLE nearby discovery on for the life of the LAN receiver.
import 'dart:async';
import 'lan_nearby_network.dart';
import 'package:flutter/foundation.dart';
import '../../domain/lan_nearby.dart';

/// Tracks ephemeral BLE hints independently from trusted/online LAN devices.
final class LanNearbyCoordinator extends ChangeNotifier {
  /// Borrows the platform adapter until final receiver shutdown.
  LanNearbyCoordinator(this._radio, {this.network});
  final LanNearbyNetworkCoordinator? network;
  final LanShareNearbyDiscoveryPort _radio;
  final _seen = <String, ({NearbyDescriptor hint, int tick})>{};
  StreamSubscription<Uint8List>? _subscription;
  Timer? _timer;
  Future<void> _tail = Future.value();
  Future<void>? _closing;
  NearbyDescriptor? _local;
  int _generation = 0;
  int _elapsed = 0;
  bool _running = false;
  bool _starting = false;
  NearbyIssue? _issue;

  /// Only answer an HTTPS correlation request while Bluetooth is on.
  String? get activeNonce => _running ? _local?.nonce : null;

  /// Positive while Bluetooth stays on. This is not a countdown.
  int get remaining => _running ? 1 : 0;

  /// Indicates a pending permission or start request.
  bool get starting => _starting;

  /// Exposes a redacted terminal error.
  NearbyIssue? get issue => _issue;

  /// Returns a snapshot of current observations.
  List<NearbyDescriptor> get observations => [
    for (final row in _seen.values) row.hint,
  ];

  /// Checks for expiration after an asynchronous endpoint probe.
  bool contains(NearbyDescriptor hint) =>
      identical(_seen[hint.nonce]?.hint, hint);

  /// Serialize new starts behind cleanup, invalidating pending operations eagerly.
  Future<void> start(Future<NearbyDescriptor> Function() prepare) {
    if (_closing != null || _starting || _running) return _tail;
    _issue = null;
    _starting = true;
    final generation = ++_generation;
    _tail = _tail.then((_) => _open(generation, prepare));
    notifyListeners();
    return _tail;
  }

  /// Permission completion may arrive after the user left the page.
  Future<void> _open(
    int generation,
    Future<NearbyDescriptor> Function() prepare,
  ) async {
    if (generation != _generation) return;
    try {
      final local = await prepare();
      if (generation != _generation) return;
      _local = local;
      _subscription = _radio.events.listen(
        (data) {
          if (generation != _generation) return;
          final hint = NearbyDescriptor.decode(data);
          if (hint == null || hint.nonce == local.nonce) return;
          final old = _seen[hint.nonce];
          if (old == null && _seen.length >= 32) return;
          if (old != null && old.hint.binding != hint.binding) return;
          _seen[hint.nonce] = (hint: old?.hint ?? hint, tick: _elapsed);
          _armExpiry();
          if (old == null) notifyListeners();
        },
        onError: (Object error) {
          if (generation == _generation) _fail(error);
        },
      );
      await _radio.start(local.encode()).timeout(const Duration(seconds: 30));
      if (generation != _generation) return;
      _elapsed = 0;
      _running = true;
      _starting = false;
      _armExpiry();
      notifyListeners();
    } on Object catch (error) {
      if (generation == _generation) _fail(error);
    }
  }

  /// Drops sightings that have not been seen again for 30 seconds.
  void _armExpiry() {
    _timer?.cancel();
    _timer = null;
    if (!_running || _seen.isEmpty) return;
    var wait = 30;
    for (final row in _seen.values) {
      final left = 30 - (_elapsed - row.tick);
      if (left < wait) wait = left;
    }
    if (wait < 1) wait = 1;
    _timer = Timer(Duration(seconds: wait), () {
      _elapsed += wait;
      final before = _seen.length;
      final elapsed = _elapsed;
      _seen.removeWhere((_, value) => elapsed - value.tick >= 30);
      if (_seen.length != before) notifyListeners();
      _armExpiry();
    });
  }

  /// Preserve only a stable error classification across shutdown.
  void _fail(Object error) {
    _issue = error is NearbyIssue ? error : NearbyIssue.unavailable;
    unawaited(stop());
  }

  /// Revoke all hints before draining subscriptions and platform work.
  Future<void> stop() {
    if (!_starting && !_running && _local == null) return _tail;
    ++_generation;
    _timer?.cancel();
    _timer = null;
    _local = null;
    _elapsed = 0;
    _running = false;
    _starting = false;
    _seen.clear();
    final subscription = _subscription;
    _subscription = null;
    _tail =
        Future.wait<void>([
          _tail,
          if (subscription != null) subscription.cancel(),
          Future.sync(_radio.stop),
        ]).then<void>((_) {}).catchError((Object _) {
          _issue = NearbyIssue.unavailable;
        });
    if (_closing == null) notifyListeners();
    return _tail;
  }

  /// Await final radio disposal exactly once.
  Future<void> close() => _closing ??= _release();

  /// Drain any start or stop before disposing listeners.
  Future<void> _release() async {
    await stop();
    try {
      try {
        await network?.close();
      } finally {
        await _radio.close();
      }
    } finally {
      dispose();
    }
  }
}
