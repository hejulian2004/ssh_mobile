// Client support for monitor series palette.
import 'package:material_ui/material_ui.dart';

/// Stable categorical colors for monitoring series across charts and legends.
Color monitorSeriesColor(int index) {
  const palette = [
    Colors.blue,
    Colors.teal,
    Colors.deepOrange,
    Colors.indigo,
    Colors.pink,
    Colors.green,
    Colors.cyan,
    Colors.brown,
  ];
  return palette[index % palette.length];
}
