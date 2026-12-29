// Local-only desktop timing diagnostics. Never accepts free-form input data.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_diagnostics/app_diagnostics.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'input_sharing_models.dart';

/// Owns a bounded, local JSONL journal with one file per UTC minute.
final class InputSharingJournal {
  /// Creates a journal reading aggregate native stats via [sample].
  InputSharingJournal({
    required this.sample,
    this.subdirectory = 'input-sharing',
    Future<Directory> Function()? directory,
    this.clock = DateTime.now,
  }) : _directoryOverride = directory;

  /// Callback returning bounded aggregate motion timing counters.
  final Future<List<int>?> Function() sample;

  /// Subdirectory name under application support `logs/`.
  final String subdirectory;

  final Future<Directory> Function()? _directoryOverride;

  /// Clock function overridable in deterministic unit tests.
  final DateTime Function() clock;

  Future<void> _tail = Future.value();
  Directory? _root;
  RotatingLogWriter? _writer;
  int? _minute;
  int _pending = 0;
  bool _closed = false;
  bool _sampling = false;
  Timer? _expiry;
  Timer? _motion;
  int _hz = 0;
  InputSharingPhase _phase = InputSharingPhase.off;
  final _window = Stopwatch();

  /// Resolves the per-user application support directory outside transfers.
  Future<Directory> _resolveDirectory() async {
    final override = _directoryOverride;
    if (override != null) return override();
    return Directory(
      p.join(
        (await getApplicationSupportDirectory()).path,
        'logs',
        subdirectory,
      ),
    );
  }

  /// Records lifecycle changes and polls aggregate stats during active control.
  void record(InputLogEvent event, InputSharingPhase phase, int hz) {
    if (_closed) return;
    _hz = hz;
    if (_phase != phase) {
      _phase = phase;
      // Drain both native directions on one stable session timer so rapid
      // handoffs between polls are never dropped or mislabeled.
      final connected =
          phase == InputSharingPhase.local ||
          phase == InputSharingPhase.standby ||
          phase == InputSharingPhase.crossing ||
          phase == InputSharingPhase.controlling ||
          phase == InputSharingPhase.receiving;
      if (connected && _motion == null) {
        _window.start();
        _motion = Timer.periodic(
          const Duration(seconds: 5),
          // Poll aggregate motion counters periodically during active sessions.
          (_) => unawaited(sampleMotion()),
        );
      } else if (!connected) {
        _motion?.cancel();
        _motion = null;
        _window
          ..stop()
          ..reset();
      }
    }
    _write(event);
  }

  /// Snapshots fixed counters and discards completions from old sessions.
  Future<void> sampleMotion() async {
    final session = _motion;
    if (session == null || _sampling) return;
    _sampling = true;
    try {
      final stats = await sample().timeout(const Duration(seconds: 2));
      if (session != _motion || _closed || stats == null) return;
      final elapsed = _window.elapsedMilliseconds;
      _window.reset();
      if (stats.length == 10 || stats.length == 30) {
        final half = stats.length ~/ 2;
        _direction(stats.sublist(0, half), InputSharingPhase.controlling);
        _direction(stats.sublist(half), InputSharingPhase.receiving);
      } else if (stats.length == 4 || stats.length == 9) {
        // Older desktop adapters supply just the current direction.
        _direction([...stats.take(4), elapsed, ...stats.skip(4)], _phase);
      }
    } on Object {
      // Missing or detached desktop adapters must not affect sharing.
    } finally {
      _sampling = false;
    }
  }

  /// Emits one motion record tagged with its actual direction [phase].
  void _direction(List<int> counts, InputSharingPhase phase) {
    final windows = counts.length >= 10;
    if (counts[0] == 0 &&
        counts[3] < 20 &&
        (!windows || (counts[5] == 0 && counts.skip(7).every((v) => v < 20)))) {
      return;
    }
    _write(InputLogEvent.motion, {
      'moves': counts[0],
      'gap_max_ms': counts[1],
      'gaps_20ms': counts[2],
      'pump_max_ms': counts[3],
      'window_ms': counts[4],
      if (windows) ...{
        'hooks': counts[5],
        'source_gap_ms': counts[6],
        'raw_delay_ms': counts[7],
        'hook_delay_ms': counts[8],
        'capture_ms': counts[9],
      },
      if (counts.length == 15) ...{
        'status_ms': counts[10],
        'report_ms': counts[11],
        'desktop_ms': counts[12],
        'dispatch_ms': counts[13],
        'action_ms': counts[14],
      },
    }, phase);
  }

  /// Serializes rotation with writes and bounds disk work during failure storms.
  void _enqueue(Future<void> Function(Directory) operation) {
    if (_closed || _pending >= 64) return;
    _pending++;
    _tail = _tail.then((_) async {
      try {
        final dir = _root ??= await _resolveDirectory();
        await operation(dir);
      } on Object {
        // Storage is optional and never blocks desktop input.
      } finally {
        _pending--;
      }
    });
  }

  /// Snapshots one bounded JSONL event line before async file rotation runs.
  void _write(
    InputLogEvent event, [
    Map<String, int> fields = const {},
    InputSharingPhase? direction,
  ]) {
    final now = clock().toUtc();
    final minute = now.millisecondsSinceEpoch ~/ 60000;
    final line = jsonEncode({
      'utc': now.toIso8601String(),
      'os': Platform.operatingSystem,
      'event': event.name,
      'phase': (direction ?? _phase).name,
      'hz': _hz,
      ...fields,
    });
    _enqueue((dir) async {
      if (_minute != minute) {
        await _writer?.close();
        await _expire(dir, minute);
        _writer = RotatingLogWriter(
          File(p.join(dir.path, 'input-$minute.jsonl')),
          maxBytes: 256 * 1024,
          rotations: 0,
          maxQueuedEntries: 64,
        );
        _minute = minute;
      }
      _writer!.write(line);
    });
  }

  /// Removes expired minute files on startup and during idle intervals.
  Future<void> prune() {
    _enqueue((dir) => _expire(dir, clock().millisecondsSinceEpoch ~/ 60000));
    return _tail;
  }

  /// Deletes only expired minute files owned by this journal without following links.
  Future<void> _expire(Directory dir, int current) async {
    if (!_closed) {
      _expiry ??= Timer.periodic(
        const Duration(minutes: 1),
        // Periodically prune files older than the 30-minute rolling window.
        (_) => unawaited(prune()),
      );
    }
    if (!await dir.exists()) return;
    final pattern = RegExp(r'^input-([0-9]+)\.jsonl$');
    await for (final file in dir.list(followLinks: false)) {
      if (file is! File) continue;
      final match = pattern.firstMatch(p.basename(file.path));
      if (match == null) continue;
      final minute = int.tryParse(match[1]!);
      if (minute != null && (minute <= current - 30 || minute > current)) {
        await file.delete();
      }
    }
  }

  /// Cancels periodic wakeups and flushes queued journal writes.
  Future<void> close() async {
    _closed = true;
    _motion?.cancel();
    _motion = null;
    _expiry?.cancel();
    await _tail;
    await _writer?.close();
  }
}
