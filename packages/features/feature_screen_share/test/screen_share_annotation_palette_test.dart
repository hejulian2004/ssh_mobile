// Regression coverage for screen share annotation palette.
import 'dart:ui';

import 'package:feature_screen_share/src/screen_share_annotation_codec.dart';
import 'package:feature_screen_share/src/screen_share_annotation_palette.dart';
import 'package:flutter_test/flutter_test.dart';

/// Exercise screen share annotation palette behavior and failure cases.
void main() {
  test('overlay ink matches its swatch with the intended alpha', () {
    const rgb = [0xE53935, 0xFFB300, 0x43A047, 0x1E88E5];
    for (final color in ScreenShareAnnotationColor.values) {
      expect(
        ScreenShareAnnotationPalette.swatch(color),
        Color(0xFF000000 | rgb[color.index]),
      );
      expect(
        ScreenShareAnnotationPalette.ink(color),
        Color(0xD9000000 | rgb[color.index]),
      );
    }
    expect(ScreenShareAnnotationPalette.laser, const Color(0xD9E53935));
  });
}
