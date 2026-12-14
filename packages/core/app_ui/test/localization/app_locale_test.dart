// Regression coverage for app locale.
import 'package:app_ui/app_ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Exercise app locale behavior and failure cases.
void main() {
  test('selects the first supported language and defaults to Chinese', () {
    expect(
      resolveAppLocale(const [Locale('fr'), Locale('en', 'GB'), Locale('zh')]),
      const Locale('en'),
    );
    expect(
      resolveAppLocale(const [Locale('zh', 'TW'), Locale('en')]),
      const Locale('zh'),
    );
    expect(resolveAppLocale(const [Locale('fr')]), const Locale('zh'));
    expect(resolveAppLocale(null), const Locale('zh'));
  });
}
