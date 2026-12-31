// UI-neutral models, enums, and port contracts for desktop keyboard & mouse
// sharing across host applications and native desktop runners.

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'input_sharing_geometry.dart';

/// Connection and control lifecycle phase of an attached desktop sharing slot.
enum InputSharingPhase {
  off,
  ready,
  connecting,
  local,
  crossing,
  controlling,
  receiving,
  standby,
  disconnected,
}

/// Bounded outcome reported by coordinator actions without exposing secrets.
enum InputSharingResult {
  ok,
  unavailable,
  permission,
  layout,
  trust,
  route,
  cancelled,
  pairing,
  busy,
}

/// Monitor edge along which the pointer crosses to the paired computer.
enum InputSharingEdge { left, right, top, bottom }

/// Shortcut translation policy applied while controlling a peer desktop.
enum InputSharingShortcuts { physical, semantic }

/// Edge crossing mapping mode between two displays.
enum InputSharingEdgeMapping { proportional, aligned }

/// Transport preference order used when dialing a paired desktop.
enum InputSharingRoute { lanFirst, bluetoothFirst, lanOnly }

/// Public failure categories containing no peer, route, or native exception data.
enum InputSharingFailure { connection, desktop, status }

/// Redacted outcome of a foreground system Bluetooth pairing request.
enum BluetoothPreparation { ready, selected, cancelled, failed }

/// Structured local-only timing journal event names.
enum InputLogEvent {
  phase,
  slotClosed,
  statusFailed,
  closeFailed,
  layoutSent,
  layoutReceived,
  layoutUnavailable,
  layoutFailed,
  motion,
}

/// Normalized u16 `[low, high]` interval along a shared monitor edge.
typedef InputSharingEdgeSpan = ({int low, int high});

/// Behavioral preferences stored alongside a display-edge layout.
typedef InputSharingOptions = ({
  InputSharingShortcuts shortcuts,
  bool syncClipboard,
  int pollingRateHz,
  InputSharingEdgeMapping edgeMapping,
});

/// Describes one physical monitor returned by the desktop runner.
typedef InputSharingDisplay = ({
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

/// Target origin submitted when arranging one local OS display.
typedef InputDisplayOrigin = ({String id, int x, int y, int width, int height});

/// Bounded result reported by native local display arrangement operations.
enum DisplayArrangementOutcome { ok, stale, invalid, unsupported, failed, none }

/// Unconfirmed local display arrangement awaiting user confirmation or revert.
typedef PendingDisplayArrangement = ({
  String peerId,
  DateTime expiresAt,
  bool layoutChanged,
  InputSharingLayout? previewLayout,
});

/// A transient discovery observation from an authenticated radio channel.
typedef InputLanCandidate = ({int ticket, String ip, int port});

/// Settings snapshot read by collaboration editors.
typedef InputSharingSettingsSnapshot = ({
  List<InputSharingDisplay> displays,
  InputSharingLayout? layout,
  InputSharingDisplaySizeMm? peerDisplay,
  Map<String, Uint8List> displayWallpapers,
  Uint8List? peerWallpaper,
  bool authorized,
  bool permitted,
  List<String> missing,
  bool canArrangeDisplays,
});

/// Localized display names shown in desktop tray menus and tooltips.
typedef InputSharingAppNames = ({String en, String zh});

/// Storage keys isolating one app's grant secret and non-secret presence hint.
typedef InputSharingGrantKeys = ({String storageKey, String presencePrefKey});

/// Host application identity used for tray labels and isolated grant storage.
final class InputSharingAppIdentity {
  /// Creates an app identity describing tray strings and secure-storage keys.
  const InputSharingAppIdentity({
    required this.names,
    required this.grantKeys,
    this.journalSubdirectory = 'input-sharing',
  });

  /// English and Chinese display names used in tray tooltips and menus.
  final InputSharingAppNames names;

  /// Secure-storage and SharedPreferences keys holding grant metadata.
  final InputSharingGrantKeys grantKeys;

  /// English display name used in tray tooltips and menu actions.
  String get appName => names.en;

  /// Simplified Chinese display name used in localized tray tooltips and menus.
  String get appNameZh => names.zh;

  /// Secure-storage key holding the serialized peer authorization grant.
  String get grantStorageKey => grantKeys.storageKey;

  /// Non-secret SharedPreferences presence hint avoiding unnecessary keychain
  /// unlocks when no grant has been saved yet.
  String get grantPresencePrefKey => grantKeys.presencePrefKey;

  /// Subdirectory under application support `logs/` for timing diagnostics.
  final String journalSubdirectory;

  /// Default identity matching the Full App's legacy storage keys.
  static const InputSharingAppIdentity sshMobileDefault =
      InputSharingAppIdentity(
        names: (en: 'SSH Mobile', zh: 'SSH Mobile'),
        grantKeys: (
          storageKey: 'desktop_input_sharing_grant_v1',
          presencePrefKey: 'desktop_input_sharing.has_grant',
        ),
      );
}

/// UI-neutral display placement and sharing preferences saved per pairing.
final class InputSharingLayout {
  /// Creates a layout binding [displayId] and [edge] with optional [span] and
  /// [options].
  const InputSharingLayout({
    required this.displayId,
    required this.edge,
    this.span = defaultSpan,
    this.options = defaultOptions,
  }) : offsetMm = 0;

  /// Creates a layout with an explicit physical [alignment] (`span` and
  /// `offsetMm`).
  InputSharingLayout.aligned({
    required this.displayId,
    required this.edge,
    required ({InputSharingEdgeSpan span, int offsetMm}) alignment,
    this.options = defaultOptions,
  }) : span = alignment.span,
       offsetMm = alignment.offsetMm;

  /// Full edge span covering `[0, 65535]`.
  static const InputSharingEdgeSpan defaultSpan = (low: 0, high: 65535);

  /// Supported mouse polling-rate presets (in Hz).
  static const List<int> pollingRatePresets = [125, 250, 500, 1000];

  /// Default mouse polling rate (in Hz).
  static const int defaultPollingRateHz = 1000;

  /// Default shortcut mapping, clipboard sync, polling rate, and edge mapping.
  static const InputSharingOptions defaultOptions = (
    shortcuts: InputSharingShortcuts.physical,
    syncClipboard: true,
    pollingRateHz: defaultPollingRateHz,
    edgeMapping: InputSharingEdgeMapping.proportional,
  );

  /// Platform-specific display identifier.
  final String displayId;

  /// Shared crossing edge on [displayId].
  final InputSharingEdge edge;

  /// Normalized u16 edge interval `[low, high]` that triggers crossing.
  final InputSharingEdgeSpan span;

  /// Signed physical center-to-center offset in millimeters from this display
  /// to the paired display along [edge] (`+` = down on left/right, right on
  /// top/bottom).
  final int offsetMm;

  /// Behavioral options persisted with this layout.
  final InputSharingOptions options;

  /// Lower bound of the normalized crossing interval.
  int get low => span.low;

  /// Upper bound of the normalized crossing interval.
  int get high => span.high;

  /// Active keyboard shortcut translation mode.
  InputSharingShortcuts get shortcuts => options.shortcuts;

  /// Whether clipboard contents sync during active collaboration sessions.
  bool get syncClipboard => options.syncClipboard;

  /// Configured mouse polling rate in Hz.
  int get pollingRateHz => options.pollingRateHz;

  /// Edge crossing mapping mode.
  InputSharingEdgeMapping get edgeMapping => options.edgeMapping;

  /// Returns a copy with updated behavioral options.
  InputSharingLayout withOptions({
    InputSharingShortcuts? shortcuts,
    bool? syncClipboard,
    int? pollingRateHz,
    InputSharingEdgeMapping? edgeMapping,
  }) => InputSharingLayout.aligned(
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

  /// Converts a normalized drag offset into an edge and bounded overlap span.
  InputSharingLayout place(double x, double y) {
    if (!x.isFinite || !y.isFinite) return this;
    final lateral = x.abs() >= y.abs();
    final offset = (lateral ? y : x).clamp(-.85, .85);
    final start = (math.max(0, offset) * 65535).round();
    final end = ((1 + math.min(0, offset)) * 65535).round();
    return InputSharingLayout(
      displayId: displayId,
      edge: lateral
          ? (x < 0 ? InputSharingEdge.left : InputSharingEdge.right)
          : (y < 0 ? InputSharingEdge.top : InputSharingEdge.bottom),
      span: (low: start, high: end),
      options: options,
    );
  }

  /// Encodes display placement and sharing preferences as JSON.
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

  /// Parses behavioral options from a decoded JSON map.
  static InputSharingOptions? _parseOptions(Map<Object?, Object?> value) {
    final shortcutValue = value['shortcuts'];
    final clipboardValue = value['clipboard'];
    final pollingValue = value['pollingRateHz'];
    final mappingValue = value['edgeMapping'];
    final shortcuts =
        shortcutValue == null ||
            (shortcutValue is int &&
                shortcutValue >= 0 &&
                shortcutValue < InputSharingShortcuts.values.length)
        ? InputSharingShortcuts.physical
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
        ? InputSharingEdgeMapping.proportional
        : mappingValue is int &&
              mappingValue >= 0 &&
              mappingValue < InputSharingEdgeMapping.values.length
        ? InputSharingEdgeMapping.values[mappingValue]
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

  /// Decodes and validates a layout object, returning `null` if malformed.
  static InputSharingLayout? fromJson(Object? value) {
    if (value is! Map) return null;
    final display = value['display'];
    final edge = value['edge'];
    final low = value['low'];
    final high = value['high'];
    final rawOffset = value['offsetMm'];
    final offsetMm = rawOffset == null
        ? 0
        : rawOffset is int &&
              rawOffset >= -maxEdgeOffsetMm &&
              rawOffset <= maxEdgeOffsetMm
        ? rawOffset
        : null;
    final options = _parseOptions(value);
    if (display is! String ||
        display.isEmpty ||
        display.length > 512 ||
        edge is! int ||
        edge < 0 ||
        edge >= InputSharingEdge.values.length ||
        low is! int ||
        high is! int ||
        low < 0 ||
        high > 65535 ||
        low >= high ||
        offsetMm == null ||
        options == null) {
      return null;
    }
    return InputSharingLayout.aligned(
      displayId: display,
      edge: InputSharingEdge.values[edge],
      alignment: (span: (low: low, high: high), offsetMm: offsetMm),
      options: options,
    );
  }

  /// Compares placement and options for change detection.
  @override
  bool operator ==(Object other) =>
      other is InputSharingLayout &&
      displayId == other.displayId &&
      edge == other.edge &&
      span == other.span &&
      offsetMm == other.offsetMm &&
      options == other.options;

  /// Hashes all fields participating in equality.
  @override
  int get hashCode => Object.hash(displayId, edge, span, offsetMm, options);
}

/// Host-injected backend bridging pairing trust, discovery, storage, and slots
/// into [InputSharingCoordinator].
abstract interface class InputSharingBackend {
  /// Current route priority preference.
  InputSharingRoute get priority;

  /// Whether background keep-alive and auto-reconnect are enabled.
  bool get autoConnect;

  /// Signals when saved pairings must be revalidated.
  Stream<void> get pairingChanges;

  /// Emits peer IDs whose discovery endpoint newly appeared or changed.
  Stream<String> get peerDiscoveries;

  /// Triggers one lightweight background discovery probe.
  Future<void> probeDiscovery();

  /// Updates the native tray and power-nap assertion with keep-alive state.
  Future<void> setKeepAliveState({
    required bool active,
    required bool reconnecting,
  });

  /// Reads the serialized authorization grant, if any.
  Future<String?> load();

  /// Persists [value] or removes the stored grant when `null`.
  Future<void> save(String? value);

  /// Looks up the pairing fingerprint, optionally activating the receiver.
  Future<String?> pairing(String peerId, {required bool activate});

  /// Verifies the pairing and prepares a direct route to [peerId].
  Future<bool> prepareDirect(
    String peerId,
    String pairing, {
    InputLanCandidate? candidate,
    bool Function()? isCurrent,
  });

  /// Reports whether the OS currently grants desktop input permissions.
  Future<bool> permitted();

  /// Permission kinds still missing on this OS.
  Future<List<String>> missingPermissions();

  /// Opens the system permission prompt or settings pane for [kind].
  Future<bool> requestPermission(String kind);

  /// Enumerates connected displays, prioritizing [preferred] on macOS.
  Future<List<InputSharingDisplay>> displays({String? preferred});

  /// Reads bounded JPEG wallpaper thumbnails keyed by local display ID.
  Future<Map<String, Uint8List>> displayWallpapers();

  /// Whether this host supports rewriting local OS monitor coordinates.
  Future<bool> canArrangeDisplays();

  /// Applies validated target monitor origins, saving a native rollback copy.
  Future<DisplayArrangementOutcome> applyDisplayArrangement(
    List<InputDisplayOrigin> origins,
  );

  /// Clears the native rollback snapshot once the user confirms changes.
  Future<bool> confirmDisplayArrangement();

  /// Restores the saved native monitor-origin snapshot.
  Future<DisplayArrangementOutcome> revertDisplayArrangement();

  /// Binds an authorized layout to a native slot, returning `null` on failure.
  Future<InputSharingSlot?> attach(
    String peerId,
    String pairing,
    InputSharingLayout layout,
  );
}

/// Active native input slot leased to a single paired desktop.
abstract interface class InputSharingSlot {
  /// True only if the latest `off` status resulted from a display transition.
  bool get displayChanged;

  /// Reads the current phase of the attached native adapter.
  Future<InputSharingPhase> phase();

  /// Enables or disables the Bluetooth RFCOMM listener after opt-in.
  Future<void> enableBluetooth(bool enabled);

  /// Prepares system Bluetooth pairing or selection.
  Future<BluetoothPreparation> prepareBluetooth({required bool choose});

  /// Initiates a Bluetooth connection, optionally bound to the chosen device.
  Future<bool> startBluetooth({bool selected = false});

  /// Returns at most one transient LAN candidate from an active radio channel.
  InputLanCandidate? nextCandidate();

  /// Submits a verified HTTPS preflight ticket for native Direct authentication.
  void verified(int ticket);

  /// Requests a direct connection and reports whether the adapter accepted it.
  Future<bool> start();

  /// Ends the active session while keeping the slot attached.
  Future<void> end();

  /// Releases the native slot and its network lease.
  Future<void> close();
}
