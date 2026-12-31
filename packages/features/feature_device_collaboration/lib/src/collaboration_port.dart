// Defines the settings snapshot and session actions borrowed by the route.
import 'package:flutter/foundation.dart';

import 'collaboration_layout.dart';

enum CollaborationPhase {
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

enum CollaborationResult {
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

/// Editing mode inside the display arrangement canvas.
enum CollaborationArrangementMode { peerEdge, localDisplays }

/// Bounded result reported when writing local OS display coordinates.
enum CollaborationDisplayWriteOutcome {
  ok,
  stale,
  invalid,
  unsupported,
  failed,
  none,
}

/// Target origin submitted when rearranging one local OS monitor.
typedef CollaborationDisplayOrigin = ({
  String id,
  int x,
  int y,
  int width,
  int height,
});

/// Active unconfirmed local OS display arrangement awaiting confirmation.
typedef CollaborationPendingArrangement = ({
  String peerId,
  DateTime expiresAt,
  bool layoutChanged,
});

typedef CollaborationSettings = ({
  List<CollaborationDisplay> displays,
  CollaborationLayout? layout,
  CollaborationDisplaySizeMm? peerDisplay,
  Map<String, Uint8List> displayWallpapers,
  Uint8List? peerWallpaper,
  bool authorized,
  bool permitted,
  List<String> missing,
  bool canArrangeLocalDisplays,
});

/// Borrowed App-wide operation. The route only listens and passes explicit
/// user intents for its selected paired device.
abstract interface class CollaborationPort implements Listenable {
  /// Reports the selected peer's current sharing phase.
  CollaborationPhase phaseFor(String peerId);

  /// Whether background keep-alive is actively retrying a connection to [peerId].
  bool reconnectingFor(String peerId);

  /// Whether [peerId] has a local layout edit waiting to sync to the peer.
  bool layoutSyncPendingFor(String peerId);

  /// Whether [peerId] is currently online (discovered or actively connected).
  bool peerOnlineFor(String peerId);

  /// Shows a live blue alignment bar on both local and peer monitors for [layout].
  Future<void> previewEdgeHighlight(String peerId, CollaborationLayout layout);

  /// Hides any active alignment bar locally and on [peerId].
  Future<void> clearEdgeHighlight(String peerId);

  /// Active unconfirmed local OS display arrangement, if any.
  CollaborationPendingArrangement? get pendingDisplayArrangement;

  /// Reads display, authorization and permission state for the editor.
  Future<CollaborationSettings> settings(String peerId);

  /// Requests one named platform permission.
  Future<bool> requestPermission(String kind);

  /// Grants the paired peer access using the selected display layout.
  Future<CollaborationResult> authorize(
    String peerId,
    CollaborationLayout layout,
  );

  /// Starts a direct session for an authorized peer.
  Future<CollaborationResult> start(String peerId, CollaborationLayout layout);

  /// Whether the user has opted into Bluetooth for input sharing.
  bool get bluetoothEnabled;

  /// Chooses a system Bluetooth device and connects using the existing grant.
  Future<CollaborationResult> pairAndStart(
    String peerId,
    CollaborationLayout layout,
  );

  /// Applies validated local OS monitor origins with 15-second auto-revert.
  Future<CollaborationDisplayWriteOutcome> applyDisplayArrangement(
    String peerId,
    List<CollaborationDisplayOrigin> origins,
  );

  /// Confirms the pending local OS monitor arrangement and syncs edge changes.
  Future<bool> confirmDisplayArrangement(String peerId);

  /// Reverts the unconfirmed local OS monitor arrangement.
  Future<CollaborationDisplayWriteOutcome> revertDisplayArrangement();

  /// Ends an active session while retaining permission for future sessions.
  Future<void> stop(String peerId);

  /// Removes the peer's saved authorization.
  Future<void> revoke(String peerId);
}
