// Screenshot fixtures that differ between the Linux and macOS Flutter engines.
import 'dart:io' show Platform;

/// Use only for snapshots with measured renderer differences. An absent
/// reference must fail comparison rather than falling back to another OS.
String rendererGolden(String name) =>
    'goldens/$name${Platform.isLinux ? '_linux' : ''}.png';
