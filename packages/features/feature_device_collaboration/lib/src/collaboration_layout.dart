// Models display placement and the options saved with a desktop pairing.
import 'dart:math' as math;

enum CollaborationEdge { left, right, top, bottom }

/// `semantic` rewrites copy, paste, and app-switching chords for the other
/// desktop. `physical` sends the HID usage unchanged.
enum CollaborationShortcuts { physical, semantic }

/// Normalized u16 `[low, high]` interval along a shared monitor edge.
typedef CollaborationEdgeSpan = ({int low, int high});

/// `proportional` maps the entire shared edge proportionally to the peer.
/// `aligned` only crosses inside the dragged `[low, high]` overlap and blocks
/// pointer movement outside it.
enum CollaborationEdgeMapping { proportional, aligned }

/// Behavioral preferences stored alongside a display-edge layout.
typedef CollaborationOptions = ({
  CollaborationShortcuts shortcuts,
  bool syncClipboard,
  int pollingRateHz,
  CollaborationEdgeMapping edgeMapping,
});

/// Physical width and height of a single monitor in millimeters.
typedef CollaborationDisplaySizeMm = ({int widthMm, int heightMm});

/// Maximum absolute signed center-to-center edge offset in millimeters.
const int maxCollaborationOffsetMm = 10000;

/// Describes one physical monitor and the portion of its edge that opens a
/// route to another device. Coordinates on that edge use normalized u16.
final class CollaborationLayout {
  /// Creates a layout binding [displayId] and [edge] with optional [span],
  /// [offsetMm], and [options].
  const CollaborationLayout({
    required this.displayId,
    required this.edge,
    this.span = defaultSpan,
    this.options = defaultOptions,
  }) : offsetMm = 0;

  /// Creates a layout with an explicit physical [alignment] (`span` and
  /// `offsetMm`).
  CollaborationLayout.aligned({
    required this.displayId,
    required this.edge,
    required ({CollaborationEdgeSpan span, int offsetMm}) alignment,
    this.options = defaultOptions,
  }) : span = alignment.span,
       offsetMm = alignment.offsetMm;

  /// Full edge span covering `[0, 65535]`.
  static const CollaborationEdgeSpan defaultSpan = (low: 0, high: 65535);

  /// Supported mouse polling-rate presets (in Hz).
  static const List<int> pollingRatePresets = [125, 250, 500, 1000];

  /// Default mouse polling rate (in Hz).
  static const int defaultPollingRateHz = 1000;

  /// Default shortcut mapping, clipboard sync, mouse polling, and edge mapping.
  static const CollaborationOptions defaultOptions = (
    shortcuts: CollaborationShortcuts.physical,
    syncClipboard: true,
    pollingRateHz: defaultPollingRateHz,
    edgeMapping: CollaborationEdgeMapping.proportional,
  );

  final String displayId;
  final CollaborationEdge edge;

  /// Normalized u16 edge interval `[low, high]` that triggers crossing.
  final CollaborationEdgeSpan span;

  /// Signed physical center-to-center offset in millimeters from this display
  /// to the paired display along [edge] (`+` = down on left/right, right on
  /// top/bottom).
  final int offsetMm;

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

  /// Configured mouse polling rate in Hz.
  int get pollingRateHz => options.pollingRateHz;

  /// Whether edge crossing scales proportionally across the full edge or
  /// restricts crossing to the aligned `[low, high]` span.
  CollaborationEdgeMapping get edgeMapping => options.edgeMapping;

  /// Returns a copy with updated behavioral options.
  CollaborationLayout withOptions({
    CollaborationShortcuts? shortcuts,
    bool? syncClipboard,
    int? pollingRateHz,
    CollaborationEdgeMapping? edgeMapping,
  }) => CollaborationLayout.aligned(
    displayId: displayId,
    edge: edge,
    alignment: (span: span, offsetMm: offsetMm),
    options: (
      shortcuts: shortcuts ?? this.shortcuts,
      syncClipboard: syncClipboard ?? this.syncClipboard,
      pollingRateHz: pollingRateHz ?? this.pollingRateHz,
      edgeMapping: edgeMapping ?? this.edgeMapping,
    ),
  );

  /// Apply the latest saved fields without discarding independent edits.
  CollaborationLayout mergePeerSettings(
    CollaborationLayout previous,
    CollaborationLayout saved,
  ) {
    final moved =
        edge != previous.edge ||
        span != previous.span ||
        offsetMm != previous.offsetMm;
    // Follow automatic screen changes unless this draft explicitly changed displays.
    return CollaborationLayout.aligned(
      displayId: displayId == previous.displayId ? saved.displayId : displayId,
      edge: moved ? edge : saved.edge,
      alignment: (
        span: moved ? span : saved.span,
        offsetMm: moved ? offsetMm : saved.offsetMm,
      ),
      options: options,
    ).withOptions(
      pollingRateHz: pollingRateHz == previous.pollingRateHz
          ? saved.pollingRateHz
          : pollingRateHz,
      edgeMapping: edgeMapping == previous.edgeMapping
          ? saved.edgeMapping
          : edgeMapping,
    );
  }

  /// Converts a drag offset into an edge and a bounded overlap interval.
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

  /// Encodes the display, crossing interval and sharing preferences.
  Map<String, Object> toJson() => {
    'display': displayId,
    'edge': edge.index,
    'low': low,
    'high': high,
    'offsetMm': offsetMm,
    'shortcuts': shortcuts.index,
    'clipboard': syncClipboard,
    'pollingRateHz': pollingRateHz,
    'edgeMapping': edgeMapping.index,
  };

  /// Parses behavioral options from JSON.
  static CollaborationOptions? _parseOptions(Map<Object?, Object?> value) {
    final shortcutValue = value['shortcuts'];
    final clipboardValue = value['clipboard'];
    final pollingValue = value['pollingRateHz'];
    final mappingValue = value['edgeMapping'];
    final shortcuts =
        shortcutValue == null ||
            (shortcutValue is int &&
                shortcutValue >= 0 &&
                shortcutValue < CollaborationShortcuts.values.length)
        ? CollaborationShortcuts.physical
        : null;
    final syncClipboard = clipboardValue == null
        ? true
        : clipboardValue is bool
        ? clipboardValue
        : null;
    final pollingRateHz = pollingValue == null
        ? defaultPollingRateHz
        : pollingValue is int && pollingRatePresets.contains(pollingValue)
        ? pollingValue
        : null;
    final edgeMapping = mappingValue == null
        ? CollaborationEdgeMapping.proportional
        : mappingValue is int &&
              mappingValue >= 0 &&
              mappingValue < CollaborationEdgeMapping.values.length
        ? CollaborationEdgeMapping.values[mappingValue]
        : null;
    if (shortcuts == null ||
        syncClipboard == null ||
        pollingRateHz == null ||
        edgeMapping == null) {
      return null;
    }
    return (
      shortcuts: shortcuts,
      syncClipboard: syncClipboard,
      pollingRateHz: pollingRateHz,
      edgeMapping: edgeMapping,
    );
  }

  /// Rejects invalid display identifiers, spans, edges or option values.
  static CollaborationLayout? fromJson(Object? value) {
    if (value is! Map) return null;
    final display = value['display'];
    final edge = value['edge'];
    final low = value['low'];
    final high = value['high'];
    final rawOffset = value['offsetMm'];
    final offsetMm = rawOffset == null
        ? 0
        : rawOffset is int &&
              rawOffset >= -maxCollaborationOffsetMm &&
              rawOffset <= maxCollaborationOffsetMm
        ? rawOffset
        : null;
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
        offsetMm == null ||
        options == null) {
      return null;
    }
    return CollaborationLayout.aligned(
      displayId: display,
      edge: CollaborationEdge.values[edge],
      alignment: (span: (low: low, high: high), offsetMm: offsetMm),
      options: options,
    );
  }

  /// Compares placement and options so the editor can detect unsaved changes.
  @override
  bool operator ==(Object other) =>
      other is CollaborationLayout &&
      displayId == other.displayId &&
      edge == other.edge &&
      span == other.span &&
      offsetMm == other.offsetMm &&
      options == other.options;

  /// Hashes the same display, edge, span, offset and options used for equality.
  @override
  int get hashCode => Object.hash(displayId, edge, span, offsetMm, options);
}

typedef CollaborationDisplay = ({
  String id,
  String label,
  int x,
  int y,
  int width,
  int height,
  int widthMm,
  int heightMm,
  bool isPrimary,
});
