// Shared settings stay scoped to an existing, locally authorized pairing.
part of 'input_sharing_coordinator.dart';

const _maxRevision = 9007199254740991;

final class _Authorization {
  const _Authorization(
    this.peerId,
    this.pairing,
    this.layout, [
    this.revision = 0,
  ]);
  final int revision;
  final String peerId;
  final String pairing;
  final CollaborationLayout layout;

  /// Stores the layout together with the peer and pairing it was approved for.
  String encode() => jsonEncode({
    'peer': peerId,
    'pairing': pairing,
    'layout': layout.toJson(),
    'revision': revision,
  });

  /// Rejects malformed, oversized or incomplete saved grants.
  static _Authorization? decode(String? value) {
    if (value == null || value.length > 2048) return null;
    try {
      final json = jsonDecode(value);
      if (json is! Map<String, dynamic>) return null;
      final peer = json['peer'];
      final pairing = json['pairing'];
      final layout = CollaborationLayout.fromJson(json['layout']);
      if (peer is! String ||
          peer.isEmpty ||
          peer.length > 128 ||
          pairing is! String ||
          pairing.isEmpty ||
          pairing.length > 128 ||
          layout == null) {
        return null;
      }
      final revision = json['revision'] ?? 0;
      if (revision is! int || revision < 0 || revision > _maxRevision) {
        return null;
      }
      return _Authorization(peer, pairing, layout, revision);
    } on FormatException {
      return null;
    }
  }
}

extension _SharedLayout on _Authorization {
  /// Omit display IDs, shortcuts, clipboard consent and pairing credentials.
  Map<String, int> get shared => {
    'revision': revision,
    'edge': layout.edge.index,
    'low': layout.low,
    'high': layout.high,
    'edgeMapping': layout.edgeMapping.index,
    'pollingRateHz': layout.pollingRateHz,
  };

  /// Preserve a received version across local-only changes and reconnects.
  _Authorization edited(CollaborationLayout next) {
    final same =
        layout.edge == next.edge &&
        layout.span == next.span &&
        layout.edgeMapping == next.edgeMapping &&
        layout.pollingRateHz == next.pollingRateHz;
    final now = DateTime.now().microsecondsSinceEpoch;
    final version = same ? revision : (now > revision ? now : revision + 1);
    return _Authorization(peerId, pairing, next, version);
  }

  /// Mirror the shared edge and its overlap, retaining all local-only choices.
  _Authorization? mirrored(Map<String, int> data) {
    final version = data['revision'];
    if (data.length != 6 ||
        !data.keys.toSet().containsAll(shared.keys) ||
        version == null ||
        version <= 0 ||
        version >= _maxRevision) {
      return null;
    }
    final source = CollaborationLayout.fromJson({...layout.toJson(), ...data});
    if (source == null) return null;
    final opposite = switch (source.edge) {
      CollaborationEdge.left => CollaborationEdge.right,
      CollaborationEdge.right => CollaborationEdge.left,
      CollaborationEdge.top => CollaborationEdge.bottom,
      CollaborationEdge.bottom => CollaborationEdge.top,
    };
    final next = CollaborationLayout(
      displayId: layout.displayId,
      edge: opposite,
      span: (low: 65535 - source.high, high: 65535 - source.low),
      options: source.options,
    );
    return _Authorization(peerId, pairing, next, version);
  }
}

/// Exposes only validated, peer-scoped layout changes to the LAN adapter.
extension InputSharingLayoutSync on AppInputSharingCoordinator {
  /// Grant creation never copies a previous peer's version or settings.
  Future<_Authorization> _editedGrant(
    String id,
    String pairing,
    CollaborationLayout layout,
  ) async {
    final previous = await _saved();
    if (previous == null ||
        previous.peerId != id ||
        previous.pairing != pairing) {
      return _Authorization(id, pairing, layout);
    }
    return previous.edited(layout);
  }

  /// Deliver after local persistence and retry saved revisions before connecting.
  Future<CollaborationResult> _publishSaved(CollaborationResult result) async {
    final grant = _owner;
    final send = sendLayout;
    if (result != CollaborationResult.ok ||
        grant == null ||
        grant.revision == 0 ||
        send == null ||
        _closed) {
      return result;
    }
    try {
      if (!await send(
        grant.peerId,
        grant.pairing,
        grant.shared,
      ).timeout(const Duration(seconds: 4))) {
        _record(InputLogEvent.layoutUnavailable);
      } else {
        _record(InputLogEvent.layoutSent);
      }
    } on Object {
      _record(InputLogEvent.layoutFailed);
    }
    return result;
  }

  /// Accept an update only for the still-authorized desktop. Never echo it.
  Future<bool> receiveLayout(String peerId, Map<String, int> data) =>
      _serial(() async {
        if (_closed) return false;
        final saved = await _saved();
        if (saved == null ||
            saved.peerId != peerId ||
            await _backend.pairing(peerId, activate: false) != saved.pairing) {
          return false;
        }
        final next = saved.mirrored(data);
        if (next == null || _closed) return false;
        if (next.revision <= saved.revision) {
          return next.revision == saved.revision && next.layout == saved.layout;
        }
        await _backend.save(next.encode());
        if (_closed) return false;
        if (AppInputSharingCoordinator._isActivePhase(_phase) ||
            _pairingIntent != null) {
          _deferred = true;
        } else if (!await _attach(next)) {
          _scheduleRecovery();
        }
        _record(InputLogEvent.layoutReceived);
        _notifyLayout();
        return true;
      });
}
