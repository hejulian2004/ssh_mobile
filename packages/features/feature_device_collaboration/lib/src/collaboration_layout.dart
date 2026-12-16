import 'dart:math' as math;

enum CollaborationEdge { left, right, top, bottom }

/// `semantic` rewrites copy, paste, and app-switching chords for the other
/// desktop. `physical` sends the HID usage unchanged.
enum CollaborationShortcuts { physical, semantic }

/// Normalized u16 `[low, high]` interval along a shared monitor edge.
typedef CollaborationEdgeSpan = ({int low, int high});

/// Behavioral preferences stored alongside a display-edge layout.
typedef CollaborationOptions = ({
  CollaborationShortcuts shortcuts,
  bool syncClipboard,
});

/// Describes one physical monitor and the portion of its edge that opens a
/// route to another device. Coordinates on that edge use normalized u16.
final class CollaborationLayout {
  /// Creates a layout binding [displayId] and [edge] with optional [span] and
  /// [options].
  const CollaborationLayout({
    required this.displayId,
    required this.edge,
    this.span = defaultSpan,
    this.options = defaultOptions,
  });

  /// Full edge span covering `[0, 65535]`.
  static const CollaborationEdgeSpan defaultSpan = (low: 0, high: 65535);

  /// Default shortcut mapping and clipboard sync preferences.
  static const CollaborationOptions defaultOptions = (
    shortcuts: CollaborationShortcuts.semantic,
    syncClipboard: true,
  );

  final String displayId;
  final CollaborationEdge edge;

  /// Normalized u16 edge interval `[low, high]` that triggers crossing.
  final CollaborationEdgeSpan span;

  /// Shortcut translation and clipboard synchronization preferences.
  final CollaborationOptions options;

  /// Lower bound of the normalized crossing interval.
  int get low => span.low;

  /// Upper bound of the normalized crossing interval.
  int get high => span.high;

  /// Active keyboard shortcut translation mode.
  CollaborationShortcuts get shortcuts => options.shortcuts;

  /// Whether plain-text clipboard changes sync across both computers while a
  /// collaboration session is active.
  bool get syncClipboard => options.syncClipboard;

  /// Returns a copy with updated behavioral [shortcuts] or [syncClipboard].
  CollaborationLayout withOptions({
    CollaborationShortcuts? shortcuts,
    bool? syncClipboard,
  }) => CollaborationLayout(
    displayId: displayId,
    edge: edge,
    span: span,
    options: (
      shortcuts: shortcuts ?? this.shortcuts,
      syncClipboard: syncClipboard ?? this.syncClipboard,
    ),
  );

  CollaborationLayout place(double x, double y) {
    if (!x.isFinite || !y.isFinite) return this;
    final lateral = x.abs() >= y.abs();
    final offset = (lateral ? y : x).clamp(-.85, .85);
    final start = (math.max(0, offset) * 65535).round();
    final end = ((1 + math.min(0, offset)) * 65535).round();
    return CollaborationLayout(
      displayId: displayId,
      edge: lateral
          ? (x < 0 ? CollaborationEdge.left : CollaborationEdge.right)
          : (y < 0 ? CollaborationEdge.top : CollaborationEdge.bottom),
      span: (low: start, high: end),
      options: options,
    );
  }

  Map<String, Object> toJson() => {
    'display': displayId,
    'edge': edge.index,
    'low': low,
    'high': high,
    'shortcuts': shortcuts.index,
    'clipboard': syncClipboard,
  };

  /// Parses behavioral options (`shortcuts` and `clipboard`) from JSON.
  static CollaborationOptions? _parseOptions(Map<Object?, Object?> value) {
    final shortcutValue = value['shortcuts'];
    final clipboardValue = value['clipboard'];
    final shortcuts = shortcutValue == null
        ? CollaborationShortcuts.semantic
        : shortcutValue is int &&
              shortcutValue >= 0 &&
              shortcutValue < CollaborationShortcuts.values.length
        ? CollaborationShortcuts.values[shortcutValue]
        : null;
    final syncClipboard = clipboardValue == null
        ? true
        : clipboardValue is bool
        ? clipboardValue
        : null;
    if (shortcuts == null || syncClipboard == null) return null;
    return (shortcuts: shortcuts, syncClipboard: syncClipboard);
  }

  static CollaborationLayout? fromJson(Object? value) {
    if (value is! Map) return null;
    final display = value['display'];
    final edge = value['edge'];
    final low = value['low'];
    final high = value['high'];
    final options = _parseOptions(value);
    if (display is! String ||
        display.isEmpty ||
        display.length > 512 ||
        edge is! int ||
        edge < 0 ||
        edge >= CollaborationEdge.values.length ||
        low is! int ||
        high is! int ||
        low < 0 ||
        high > 65535 ||
        low >= high ||
        options == null) {
      return null;
    }
    return CollaborationLayout(
      displayId: display,
      edge: CollaborationEdge.values[edge],
      span: (low: low, high: high),
      options: options,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CollaborationLayout &&
      displayId == other.displayId &&
      edge == other.edge &&
      span == other.span &&
      options == other.options;

  @override
  int get hashCode => Object.hash(displayId, edge, span, options);
}

typedef CollaborationDisplay = ({
  String id,
  String label,
  int x,
  int y,
  int width,
  int height,
});
