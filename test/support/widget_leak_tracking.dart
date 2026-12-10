import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';

/// Keeps detection active for app allocations of the same Flutter classes.
void enableWidgetLeakTrackingWithUpstreamExceptions() {
  LeakTesting.enable();
  LeakTesting.settings = LeakTesting.settings
      .withIgnored(createdByTestHelpers: true)
      .withCreationStackTrace();

  final report = LeakTesting.collectedLeaksReporter;
  LeakTesting.collectedLeaksReporter = (leaks) {
    report(
      Leaks({
        ...leaks.byType,
        LeakType.notDisposed: leaks.notDisposed
            .where((leak) => !_isKnownUpstreamAllocation(leak))
            .toList(),
      }),
    );
  };
}

const _upstreamAllocations = <String, List<String>>{
  // shadcn_ui constructs these resources without disposing them.
  'CurvedAnimation': [
    'ShadSonnerState.animation_(package:shadcn_ui/src/components/sonner.dart:',
    'EffectEntry.buildAnimation_(package:flutter_animate/src/flutter_animate.dart:',
  ],
  'ValueNotifier<bool>': [
    'new_ShadInputState_(package:shadcn_ui/src/components/input.dart:',
  ],
  // fl_chart 1.2.0 allocates recognizers even when chart touch is disabled.
  'TapGestureRecognizer': [_chartRecognizer],
  'LongPressGestureRecognizer': [_chartRecognizer],
  'PanGestureRecognizer': [_chartRecognizer],
};

const _chartRecognizer =
    'RenderBaseChart.initGestureRecognizers_(package:fl_chart/src/chart/base/base_chart/render_base_chart.dart:';

bool _isKnownUpstreamAllocation(LeakReport leak) {
  final stack = leak.context?['start']?.toString().replaceAll(' ', '_');
  final frames = _upstreamAllocations[leak.type];
  return stack != null && frames != null && frames.any(stack.contains);
}
