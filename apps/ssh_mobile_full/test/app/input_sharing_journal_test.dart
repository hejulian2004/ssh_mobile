// Checks retention, schema and graceful local diagnostics shutdown.
import 'dart:convert';
import 'dart:io';

import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/app/input_sharing_journal.dart';

/// Check disk retention using an independent clock.
void main() {
  test(
    'short handoffs retain both directions and their own active durations',
    () async {
      final dir = await Directory.systemTemp.createTemp('input-log');
      addTearDown(() => dir.delete(recursive: true));
      var stats = [12, 9, 0, 2, 130, 8, 21, 1, 9, 105];
      final journal = InputSharingJournal(
        directory: () async => dir,
        sample: () async => stats,
      );
      journal.record(InputLogEvent.phase, CollaborationPhase.controlling, 1000);
      journal.record(InputLogEvent.phase, CollaborationPhase.receiving, 1000);
      journal.record(InputLogEvent.phase, CollaborationPhase.standby, 1000);
      await journal.sampleMotion();
      stats = [
        15,
        40,
        1,
        207,
        283,
        15,
        31,
        7,
        3,
        2,
        4,
        5,
        6,
        7,
        8,
        ...List.filled(15, 0),
      ];
      await journal.sampleMotion();
      await journal.close();
      final rows = (dir.listSync().single as File)
          .readAsLinesSync()
          .map((line) => jsonDecode(line) as Map)
          .where((row) => row['event'] == 'motion')
          .toList();
      expect(rows.map((row) => row['phase']), [
        'controlling',
        'receiving',
        'controlling',
      ]);
      expect(rows.map((row) => row['window_ms']), [130, 105, 283]);
      expect(rows.last['hook_delay_ms'], 3);
      expect(rows.last['status_ms'], 4);
      expect(rows.last['report_ms'], 5);
      expect(rows.last['desktop_ms'], 6);
      expect(rows.last['dispatch_ms'], 7);
      expect(rows.last['action_ms'], 8);
    },
  );

  test('Windows raw input delays stay separate from pump gaps', () async {
    final dir = await Directory.systemTemp.createTemp('input-log');
    addTearDown(() => dir.delete(recursive: true));
    var stats = [500, 90, 2, 4, 501, 88, 3, 6, 20];
    final journal = InputSharingJournal(
      directory: () async => dir,
      sample: () async => stats,
    );
    journal.record(InputLogEvent.phase, CollaborationPhase.controlling, 1000);
    await journal.sampleMotion();
    stats = [1, 2, 3, 4, 5];
    await journal.sampleMotion();
    stats = List.filled(9, 0);
    await journal.sampleMotion();
    stats[4] = 22;
    await journal.sampleMotion();
    await journal.close();
    final rows = (dir.listSync().single as File).readAsLinesSync();
    expect(rows, hasLength(3));
    expect(jsonDecode(rows.last)['hooks'], 22);
    final row = jsonDecode(rows[1]) as Map;
    expect(row['hooks'], 501);
    expect(row['source_gap_ms'], 88);
    expect(row['raw_delay_ms'], 3);
    expect(row['hook_delay_ms'], 6);
    expect(row['capture_ms'], 20);
    expect(row['pump_max_ms'], 4);
  });

  test(
    'local FIFO survives restarts, rotates on UTC minutes and preserves unrelated files',
    () async {
      final dir = await Directory.systemTemp.createTemp('input-log');
      addTearDown(() => dir.delete(recursive: true));
      final keep = File('${dir.path}/notes.txt')..writeAsStringSync('keep');
      var now = DateTime.utc(2026, 12, 1);

      /// Reopen the same log directory after a simulated restart.
      InputSharingJournal open() => InputSharingJournal(
        directory: () async => dir,
        clock: () => now,
        sample: () async => [125, 32, 3, 11],
      );
      final first = open();
      first.record(InputLogEvent.phase, CollaborationPhase.controlling, 500);
      await first.sampleMotion();
      await first.close();
      final second = open();
      for (var i = 1; i <= 30; i++) {
        now = now.add(const Duration(minutes: 1));
        second.record(InputLogEvent.phase, CollaborationPhase.receiving, 250);
        await second.sampleMotion();
      }
      await second.close();
      second.record(InputLogEvent.slotClosed, CollaborationPhase.off, 0);
      final files =
          dir
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.jsonl'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      expect(files, hasLength(30));
      expect(keep.existsSync(), isTrue);
      final rows = files.first
          .readAsLinesSync()
          .map((s) => jsonDecode(s) as Map)
          .toList();
      expect(rows.first['utc'], '2026-12-01T00:01:00.000Z');
      expect(rows.last['event'], 'motion');
      expect(rows.last['moves'], 125);
      expect(rows.last['gap_max_ms'], 32);
      expect(rows.last['gaps_20ms'], 3);
      expect(rows.last['pump_max_ms'], 11);
      expect(rows.last['hz'], 250);
      expect(
        rows.last.keys,
        unorderedEquals([
          'utc',
          'event',
          'phase',
          'os',
          'hz',
          'moves',
          'gap_max_ms',
          'gaps_20ms',
          'pump_max_ms',
          'window_ms',
        ]),
      );
      now = now.add(const Duration(minutes: 31));
      final last = open();
      await last.prune();
      await last.close();
      expect(dir.listSync().single.path, keep.path);
    },
  );

  test(
    'missing storage and invalid samples cannot interrupt a session',
    () async {
      final journal = InputSharingJournal(
        directory: () async => throw const FileSystemException(),
        sample: () async => throw StateError('no native session'),
      );
      journal.record(InputLogEvent.phase, CollaborationPhase.controlling, 125);
      await journal.sampleMotion();
      journal.record(InputLogEvent.phase, CollaborationPhase.ready, 125);
      await journal.prune();
      await journal.close();
      await journal.close();
    },
  );
}
