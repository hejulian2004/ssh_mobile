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
  CollaborationPhase phaseFor(String peerId);
  Future<CollaborationSettings> settings(String peerId);
  Future<bool> requestPermission(String kind);
  Future<CollaborationResult> authorize(
    String peerId,
    CollaborationLayout layout,
  );
  Future<CollaborationResult> start(String peerId, CollaborationLayout layout);
  Future<void> stop(String peerId);
  Future<void> revoke(String peerId);
}
