// Regression coverage for terminal palette.
import 'dart:ui';

import 'package:feature_terminal/src/presentation/terminal_palette.dart';
import 'package:flutter_test/flutter_test.dart';

/// Exercise terminal palette behavior and failure cases.
void main() {
  test(
    'keeps the fixed terminal palette families and default OLED fallback',
    () {
      const samples = {
        'monokai': (0xFF272822, 0xFFF92672),
        'nord': (0xFF2E3440, 0xFFBF616A),
        'gruvbox': (0xFF282828, 0xFFCC241D),
        'solarized': (0xFF002B36, 0xFFDC322F),
        'default': (0xFF09090B, 0xFFFF6B6B),
        'unknown': (0xFF09090B, 0xFFFF6B6B),
      };
      for (final entry in samples.entries) {
        final background = terminalPaletteBackground(entry.key, true, false);
        expect(background, Color(entry.value.$1));
        final palette = buildTerminalPalette(true, background, entry.key);
        expect(palette.background, background);
        expect(palette.red, Color(entry.value.$2));
      }
      expect(
        terminalPaletteBackground('default', true, true),
        const Color(0xFF000000),
      );
      final light = terminalPaletteBackground('monokai', false, true);
      expect(light, const Color(0xFFFAFAFA));
      expect(
        buildTerminalPalette(false, light, 'monokai').red,
        const Color(0xFFCF222E),
      );
    },
  );
}
