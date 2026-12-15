// Regression coverage for monitor series palette.
import 'package:feature_system_admin/src/presentation/views/monitor_series_palette.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Exercise monitor series palette behavior and failure cases.
void main() {
  test('assigns distinct colors and cycles after the eighth series', () {
    final firstCycle = List.generate(8, monitorSeriesColor);
    expect(firstCycle.toSet(), hasLength(8));
    expect(firstCycle.first, Colors.blue);
    expect(monitorSeriesColor(8), firstCycle.first);
  });
}
