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

typedef CollaborationSettings = ({
  List<CollaborationDisplay> displays,
  CollaborationLayout? layout,
  bool authorized,
  bool permitted,
  List<String> missing,
});

/// Borrowed App-wide operation. The route only listens and passes explicit
/// user intents for its selected paired device.
abstract interface class CollaborationPort implements Listenable {
  /// Reports the selected peer's current sharing phase.
  CollaborationPhase phaseFor(String peerId);

  /// Whether background keep-alive is actively retrying a connection to [peerId].
  bool reconnectingFor(String peerId);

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

  /// Ends an active session while retaining permission for future sessions.
  Future<void> stop(String peerId);

  /// Removes the peer's saved authorization.
  Future<void> revoke(String peerId);
}
