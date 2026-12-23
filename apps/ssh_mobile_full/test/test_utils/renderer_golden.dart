// Linux-only golden snapshot helpers for consistent CI visual regression gates.
import 'dart:io' show Platform;

import 'package:flutter_test/flutter_test.dart';

/// Returns the checked-in Linux baseline path for a renderer-specific golden.
String linuxGolden(String name) => 'goldens/${name}_linux.png';

/// Compares [actual] against [goldenPath] only on Linux (the CI baseline OS).
///
/// macOS and Windows hosts still pump the widget tree and verify all
/// structural, semantic, and overflow assertions without maintaining duplicate
/// per-OS PNG fixtures.
Future<void> expectLinuxGolden(Object actual, String goldenPath) async {
  if (!Platform.isLinux) return;
  await expectLater(actual, matchesGoldenFile(goldenPath));
}
