import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/utils/startup_instrumentation.dart';

void main() {
  group('StartupInstrumentation Tests', () {
    final probe = StartupInstrumentation.instance;

    setUp(() {
      probe.reset();
    });

    test('tracks timings correctly', () {
      probe.recordMainStart();
      probe.recordRunAppStart();
      probe.recordCoreReady();
      probe.recordHomeReady();

      final snapshot = probe.snapshot();
      expect(snapshot['timings_ms']['main_start'], equals(0));
      expect(snapshot['timings_ms']['run_app_start'], greaterThanOrEqualTo(0));
      expect(snapshot['timings_ms']['core_ready'], greaterThanOrEqualTo(0));
      expect(snapshot['timings_ms']['home_ready'], greaterThanOrEqualTo(0));
    });

    test('records runtime_ready before home_ready', () {
      probe.recordMainStart();
      probe.recordRuntimeReady();
      probe.recordHomeReady();

      final timings = Map<String, int>.from(
        probe.snapshot()['timings_ms']! as Map,
      );
      expect(timings['runtime_ready'], greaterThanOrEqualTo(0));
      expect(
        timings['home_ready']!,
        greaterThanOrEqualTo(timings['runtime_ready']!),
      );
    });

    test(
      'keeps the main-start origin across repeated recordMainStart calls',
      () {
        probe.recordMainStart();
        // Let real time pass so a stopwatch restart would be observable.
        final deadline = DateTime.now().add(const Duration(milliseconds: 60));
        while (DateTime.now().isBefore(deadline)) {}
        probe.recordCoreReady();
        final coreReady = probe.getTiming('core_ready');
        expect(coreReady, greaterThanOrEqualTo(10));

        // A later phase re-entering main start must not re-zero the origin.
        probe.recordMainStart();
        probe.recordHomeReady();
        expect(probe.getTiming('home_ready'), greaterThanOrEqualTo(coreReady));
      },
    );

    test('records ad-hoc phase marks', () {
      probe.recordMainStart();
      probe.recordMark('factory_core_end');
      probe.recordMark('factory_core_end');

      final timings = Map<String, int>.from(
        probe.snapshot()['timings_ms']! as Map,
      );
      expect(timings['factory_core_end'], greaterThanOrEqualTo(0));
    });

    test('tracks service construct and ensure counts', () {
      probe.recordServiceConstructed('SshService');
      probe.recordServiceConstructed('SshService');
      probe.recordServiceInitialized('SshService');

      expect(probe.getConstructCount('SshService'), equals(2));
      expect(probe.getEnsureCount('SshService'), equals(1));
    });

    test('tracks resource counters', () {
      probe.incrementResource('timer');
      probe.incrementResource('timer');
      expect(probe.getResourceCount('timer'), equals(2));

      probe.decrementResource('timer');
      expect(probe.getResourceCount('timer'), equals(1));
    });
  });
}
