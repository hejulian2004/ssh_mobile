// Client support for app locale.
import 'package:flutter/widgets.dart';

const appSupportedLocales = [Locale('zh'), Locale('en')];

/// Resolves system preferences in order, with Chinese as the fallback.
Locale resolveAppLocale(List<Locale>? preferences) {
  for (final preference in preferences ?? const <Locale>[]) {
    for (final supported in appSupportedLocales) {
      if (preference.languageCode == supported.languageCode) return supported;
    }
  }
  return appSupportedLocales.first;
}
