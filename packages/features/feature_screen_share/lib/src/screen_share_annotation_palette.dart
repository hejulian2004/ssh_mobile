// Client support for screen share annotation palette.
import 'package:material_ui/material_ui.dart';

import 'screen_share_annotation_codec.dart';

/// Overlay colors are fixed because the background is remote video.
abstract final class ScreenShareAnnotationPalette {
  static const toolbarSurface = Colors.black54;
  static const toolbarForeground = Colors.white;
  static const selectedTool = Colors.amber;

  /// Select the toolbar sample color.
  static Color swatch(ScreenShareAnnotationColor color) => switch (color) {
    ScreenShareAnnotationColor.red => const Color(0xFFE53935),
    ScreenShareAnnotationColor.amber => const Color(0xFFFFB300),
    ScreenShareAnnotationColor.green => const Color(0xFF43A047),
    ScreenShareAnnotationColor.blue => const Color(0xFF1E88E5),
  };

  /// Resolve the annotation stroke color.
  static Color ink(ScreenShareAnnotationColor color) =>
      swatch(color).withAlpha(0xD9);

  /// Resolve the pointer highlight color.
  static Color get laser => ink(ScreenShareAnnotationColor.red);
}
