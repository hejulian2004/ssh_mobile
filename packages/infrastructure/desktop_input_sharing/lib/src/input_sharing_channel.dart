// Shared MethodChannel definition, app-identity configuration, and platform
// physical-key mapping tables for desktop input sharing plugins.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'input_sharing_models.dart';

/// Shared MethodChannel name registered by macOS, Windows, and Linux plugins.
abstract final class DesktopInputSharingChannel {
  /// Platform method channel shared between the Dart runtime and native runner.
  static const MethodChannel channel = MethodChannel(
    'ssh_mobile/input_sharing',
  );

  /// Returns `true` when the current host supports desktop input sharing.
  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  /// Configures native tray labels using [identity].
  static Future<void> configureIdentity(
    InputSharingAppIdentity identity,
  ) async {
    try {
      await channel.invokeMethod<void>('configure', {
        'appName': identity.appName,
        'appNameZh': identity.appNameZh,
      });
    } on MissingPluginException {
      // Non-desktop targets and unit tests without a mock ignore configure.
    } on PlatformException {
      // Fall back to the plugin's built-in default label if configure fails.
    }
  }

  /// Reads aggregated native motion timing counters without raw coordinates.
  static Future<List<int>?> readMotionStats() async {
    try {
      return await channel.invokeListMethod<int>('motionStats');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Synchronizes keep-alive and reconnecting flags with the native tray.
  static Future<void> setKeepAliveState({
    required bool active,
    required bool reconnecting,
  }) async {
    try {
      await channel.invokeMethod<void>('setKeepAliveState', {
        'active': active,
        'reconnecting': reconnecting,
      });
    } on MissingPluginException {
      // Unsupported targets omit tray keep-alive integration.
    } on PlatformException {
      // Ignore transient tray update errors.
    }
  }

  /// Checks whether required desktop permissions are currently granted.
  static Future<bool> permitted() => _flag('permitted');

  /// Lists permission identifiers still missing on the current desktop.
  static Future<List<String>> missingPermissions() async {
    try {
      return await channel.invokeListMethod<String>('missingPermissions') ??
          const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  /// Opens the OS prompt or settings pane for permission [kind].
  static Future<bool> requestPermission(String kind) async {
    try {
      return await channel.invokeMethod<bool>('requestPermission', kind) ==
          true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Queries connected monitors, passing [preferred] only on macOS.
  static Future<List<InputSharingDisplay>> displays({String? preferred}) async {
    try {
      final values = await channel.invokeListMethod<Object?>(
        'displays',
        defaultTargetPlatform == TargetPlatform.macOS ? preferred : null,
      );
      return [
        for (final value in values ?? const [])
          if (value case {
            'id': final String id,
            'label': final String label,
            'x': final int x,
            'y': final int y,
            'width': final int width,
            'height': final int height,
          } when id.isNotEmpty && width > 0 && height > 0)
            (
              id: id,
              label: label,
              x: x,
              y: y,
              width: width,
              height: height,
              widthMm: value['widthMm'] is int ? value['widthMm'] as int : 0,
              heightMm: value['heightMm'] is int ? value['heightMm'] as int : 0,
              isPrimary: value['isPrimary'] is bool
                  ? value['isPrimary'] as bool
                  : (x == 0 && y == 0),
            ),
      ];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  /// Reads bounded (`<= 64 KB`) JPEG wallpaper thumbnails keyed by display ID.
  static Future<Map<String, Uint8List>> displayWallpapers() async {
    try {
      final raw = await channel.invokeMapMethod<String, Object?>(
        'displayWallpapers',
      );
      if (raw == null || raw.isEmpty) return const {};
      final result = <String, Uint8List>{};
      for (final entry in raw.entries) {
        final value = entry.value;
        if (entry.key.isNotEmpty &&
            value is Uint8List &&
            value.isNotEmpty &&
            value.length <= 65536) {
          result[entry.key] = value;
        }
      }
      return result;
    } on MissingPluginException {
      return const {};
    } on PlatformException {
      return const {};
    }
  }

  /// Shows a non-activating blue highlight bar on the selected monitor edge.
  static Future<void> showEdgeHighlight({
    String? displayId,
    required int edge,
    required ({int low, int high}) span,
    int durationMs = 2200,
  }) async {
    try {
      await channel.invokeMethod<void>('showEdgeHighlight', {
        'displayId': ?displayId,
        'edge': edge,
        'low': span.low,
        'high': span.high,
        'durationMs': durationMs,
      });
    } on MissingPluginException {
      // Non-desktop targets and unit tests without a mock ignore overlays.
    } on PlatformException {
      // Ignore transient overlay errors.
    }
  }

  /// Hides any active blue edge alignment highlight bar immediately.
  static Future<void> hideEdgeHighlight() async {
    try {
      await channel.invokeMethod<void>('hideEdgeHighlight');
    } on MissingPluginException {
      // Non-desktop targets and unit tests without a mock ignore overlays.
    } on PlatformException {
      // Ignore transient overlay errors.
    }
  }

  /// Reports whether the native desktop plugin can rearrange local monitors.
  static Future<bool> canArrangeDisplays() => _flag('canArrangeDisplays');

  /// Sends validated local monitor origins to the native desktop plugin.
  static Future<DisplayArrangementOutcome> applyDisplayArrangement(
    List<InputDisplayOrigin> origins,
  ) async {
    try {
      final result = await channel.invokeMethod<String>(
        'applyDisplayArrangement',
        {
          'displays': [
            for (final origin in origins)
              {
                'id': origin.id,
                'x': origin.x,
                'y': origin.y,
                'width': origin.width,
                'height': origin.height,
              },
          ],
        },
      );
      return _parseArrangementOutcome(result, DisplayArrangementOutcome.failed);
    } on MissingPluginException {
      return DisplayArrangementOutcome.unsupported;
    } on PlatformException {
      return DisplayArrangementOutcome.failed;
    }
  }

  /// Confirms a pending native display arrangement and clears rollback state.
  static Future<bool> confirmDisplayArrangement() =>
      _flag('confirmDisplayArrangement');

  /// Restores the last unconfirmed native display arrangement snapshot.
  static Future<DisplayArrangementOutcome> revertDisplayArrangement() async {
    try {
      final result = await channel.invokeMethod<String>(
        'revertDisplayArrangement',
      );
      return _parseArrangementOutcome(result, DisplayArrangementOutcome.failed);
    } on MissingPluginException {
      return DisplayArrangementOutcome.unsupported;
    } on PlatformException {
      return DisplayArrangementOutcome.failed;
    }
  }

  /// Maps a native string outcome onto [DisplayArrangementOutcome].
  static DisplayArrangementOutcome _parseArrangementOutcome(
    String? value,
    DisplayArrangementOutcome fallback,
  ) => switch (value) {
    'ok' => DisplayArrangementOutcome.ok,
    'stale' => DisplayArrangementOutcome.stale,
    'invalid' => DisplayArrangementOutcome.invalid,
    'unsupported' => DisplayArrangementOutcome.unsupported,
    'none' => DisplayArrangementOutcome.none,
    'failed' => DisplayArrangementOutcome.failed,
    _ => fallback,
  };

  /// Builds flattened `[platformKeyCode, usbHidUsage, ...]` pairs for the host OS.
  ///
  /// Flutter's `kLinuxToPhysicalKey` already maps X11 keycodes (`evdev + 8`),
  /// matching `XKeyEvent.keycode` and `XTestFakeKeyEvent`.
  static List<int> physicalKeyMap({TargetPlatform? platform}) {
    final target = platform ?? defaultTargetPlatform;
    final map = switch (target) {
      TargetPlatform.macOS => kMacOsToPhysicalKey,
      TargetPlatform.linux => kLinuxToPhysicalKey,
      _ => kWindowsToPhysicalKey,
    };
    final words = <int>[];
    for (final entry in map.entries) {
      final hid = entry.value.usbHidUsage;
      final usage = hid & 0xffff;
      if (hid >> 16 == 7 &&
          ((usage >= 4 && usage <= 0x73) || (usage >= 0xe0 && usage <= 0xe7))) {
        words.addAll([entry.key, usage]);
      }
    }
    return words;
  }

  /// Invokes a boolean method, treating unavailable or failing calls as `false`.
  static Future<bool> _flag(String method) async {
    try {
      return await channel.invokeMethod<bool>(method) == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
