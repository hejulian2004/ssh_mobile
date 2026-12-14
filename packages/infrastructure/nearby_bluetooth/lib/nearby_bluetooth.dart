// Bounded binary channel for a single foreground discovery session.
import 'dart:async';
import 'package:flutter/services.dart';

/// Owns the per-engine callback binding. No native work until explicit start.
final class NearbyBluetooth {
  static const _channel = MethodChannel('ssh_mobile/nearby');
  static int _next = 0;
  int? _active;
  final _events = StreamController<Uint8List>.broadcast(sync: true);
  bool _closed = false;

  /// Delivers complete GATT values with stale sessions filtered out.
  Stream<Uint8List> get events => _events.stream;

  /// The native side checks hardware and requests platform access on demand.
  Future<void> start(Uint8List value) async {
    if (_closed || _active != null || value.isEmpty || value.length > 512)
      throw StateError('Invalid BLE session');
    final generation = ++_next;
    _active = generation;
    _channel.setMethodCallHandler(_callback);
    await _channel.invokeMethod<void>('start', {
      'generation': generation,
      'value': value,
    });
  }

  /// Never deliver raw platform errors or unrelated operation results.
  Future<void> _callback(MethodCall call) async {
    if (_active == null || _closed) return;
    if (call.arguments case {
      'generation': int generation,
      'value': final value,
    }) {
      if (generation != _active) return;
      if (call.method == 'found' &&
          value is Uint8List &&
          value.isNotEmpty &&
          value.length <= 512) {
        _events.add(value);
      } else if (call.method == 'error') {
        _events.addError(
          PlatformException(code: value is String ? value : 'unavailable'),
        );
      }
    }
  }

  /// Invalidate callbacks synchronously before releasing native handles.
  Future<void> stop() async {
    final generation = _active;
    if (generation == null) return;
    _active = null;
    _channel.setMethodCallHandler(null);
    await _channel.invokeMethod<void>('stop', {'generation': generation});
  }

  /// Drain the last generation before closing subscriptions.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await stop();
    } finally {
      await _events.close();
    }
  }
}
