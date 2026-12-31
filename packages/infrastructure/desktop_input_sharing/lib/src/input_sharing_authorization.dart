// Persisted authorization grant model, physical display size tracking, and
// symmetric layout mirroring for desktop input sharing.
part of 'input_sharing_coordinator.dart';

const _maxRevision = 9007199254740991;

/// Computes the initial positive revision for a new or migrated grant.
int _initialRevisionFor(InputSharingLayout layout) {
  final isDefault =
      layout.edge == InputSharingEdge.right &&
      layout.span == InputSharingLayout.defaultSpan &&
      layout.offsetMm == 0 &&
      layout.edgeMapping == InputSharingEdgeMapping.proportional &&
      layout.pollingRateHz == InputSharingLayout.defaultPollingRateHz;
  return isDefault ? 1 : math.max(2, DateTime.now().microsecondsSinceEpoch);
}

/// Tracks local layout version alongside the last peer-acknowledged revision.
typedef _LayoutSyncState = ({int revision, int synced});

/// Tracks local, last-synced local, and peer physical display sizes in mm.
typedef _DisplaySyncSizes = ({
  InputSharingDisplaySizeMm? local,
  InputSharingDisplaySizeMm? syncedLocal,
  InputSharingDisplaySizeMm? peer,
});

/// Sync revision and physical display size metadata stored on [_Authorization].
typedef _GrantMeta = ({_LayoutSyncState sync, _DisplaySyncSizes sizes});

const _GrantMeta _defaultGrantMeta = (
  sync: (revision: 0, synced: 0),
  sizes: (local: null, syncedLocal: null, peer: null),
);

/// Encodes an optional physical display size for grant JSON persistence.
Map<String, int>? _encodeSizeMm(InputSharingDisplaySizeMm? size) =>
    size == null ? null : {'w': size.widthMm, 'h': size.heightMm};

/// Decodes a persisted physical display size map, returning `null` if invalid.
InputSharingDisplaySizeMm? _decodeSizeMm(Object? raw) {
  if (raw == null) return null;
  if (raw is! Map) return null;
  final w = raw['w'];
  final h = raw['h'];
  if (w is! int || h is! int) return null;
  final size = (widthMm: w, heightMm: h);
  return isValidDisplayPhysicalSizeMm(size) ? size : null;
}

/// Required integer keys in the encrypted `/api/lan/input_layout` payload.
const Set<String> _sharedLayoutKeys = {
  'revision',
  'edge',
  'low',
  'high',
  'offsetMm',
  'displayWidthMm',
  'displayHeightMm',
  'edgeMapping',
  'pollingRateHz',
};

/// Persisted authorization binding a paired peer to its layout and display sizes.
final class _Authorization {
  /// Creates an authorization grant with optional sync and display-size metadata.
  const _Authorization(
    this.peerId,
    this.pairing,
    this.layout, [
    this.meta = _defaultGrantMeta,
  ]);
  final _GrantMeta meta;
  final String peerId;
  final String pairing;
  final InputSharingLayout layout;

  /// Sync revision pair for this grant.
  _LayoutSyncState get sync => meta.sync;

  /// Physical display dimensions tracked for this grant.
  _DisplaySyncSizes get displaySizes => meta.sizes;

  /// Monotonic local revision counter for this peer's layout.
  int get revision => sync.revision;

  /// Last revision confirmed delivered to or received from the peer.
  int get syncedRevision => sync.synced;

  /// Latest known physical size of this host's selected cross-screen display.
  InputSharingDisplaySizeMm? get localDisplay => displaySizes.local;

  /// Last local display physical size confirmed delivered to the peer.
  InputSharingDisplaySizeMm? get syncedLocalDisplay => displaySizes.syncedLocal;

  /// Latest known physical size of the peer's selected cross-screen display.
  InputSharingDisplaySizeMm? get peerDisplay => displaySizes.peer;

  /// Whether this local revision has not yet been acknowledged by the peer.
  bool get needsSync => revision > 0 && syncedRevision < revision;

  /// Returns a copy whose [syncedRevision] and [syncedLocalDisplay] match.
  _Authorization markedSynced({InputSharingDisplaySizeMm? sentLocal}) =>
      _Authorization(peerId, pairing, layout, (
        sync: (revision: revision, synced: revision),
        sizes: (
          local: sentLocal ?? localDisplay,
          syncedLocal: sentLocal ?? localDisplay ?? syncedLocalDisplay,
          peer: peerDisplay,
        ),
      ));

  /// Stores the layout together with the peer and pairing it was approved for.
  String encode() => jsonEncode({
    'peer': peerId,
    'pairing': pairing,
    'layout': layout.toJson(),
    'revision': revision,
    'syncedRevision': syncedRevision,
    if (localDisplay != null) 'localDisplay': _encodeSizeMm(localDisplay),
    if (syncedLocalDisplay != null)
      'syncedLocalDisplay': _encodeSizeMm(syncedLocalDisplay),
    if (peerDisplay != null) 'peerDisplay': _encodeSizeMm(peerDisplay),
  });

  /// Rejects malformed, oversized or incomplete saved grants.
  static _Authorization? decode(String? value) {
    if (value == null || value.length > 2048) return null;
    try {
      final json = jsonDecode(value);
      if (json is! Map<String, dynamic>) return null;
      final peer = json['peer'];
      final pairing = json['pairing'];
      final layout = InputSharingLayout.fromJson(json['layout']);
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
      final syncedRevision = json['syncedRevision'] ?? revision;
      if (syncedRevision is! int ||
          syncedRevision < 0 ||
          syncedRevision > revision) {
        return null;
      }
      final localDisplay = _decodeSizeMm(json['localDisplay']);
      final syncedLocalDisplay = _decodeSizeMm(json['syncedLocalDisplay']);
      final peerDisplay = _decodeSizeMm(json['peerDisplay']);
      if ((json['localDisplay'] != null && localDisplay == null) ||
          (json['syncedLocalDisplay'] != null && syncedLocalDisplay == null) ||
          (json['peerDisplay'] != null && peerDisplay == null)) {
        return null;
      }
      return _Authorization(peer, pairing, layout, (
        sync: (revision: revision, synced: syncedRevision),
        sizes: (
          local: localDisplay,
          syncedLocal: syncedLocalDisplay,
          peer: peerDisplay,
        ),
      ));
    } on FormatException {
      return null;
    }
  }
}

extension _SharedLayout on _Authorization {
  /// Builds the 9-field encrypted layout payload using [local] physical mm.
  Map<String, int> sharedFor(InputSharingDisplaySizeMm local) => {
    'revision': revision,
    'edge': layout.edge.index,
    'low': layout.low,
    'high': layout.high,
    'offsetMm': layout.offsetMm,
    'displayWidthMm': local.widthMm,
    'displayHeightMm': local.heightMm,
    'edgeMapping': layout.edgeMapping.index,
    'pollingRateHz': layout.pollingRateHz,
  };

  /// Preserve a received version across local-only changes and reconnects,
  /// while bumping revision when placement, options, or local display size change.
  _Authorization edited(
    InputSharingLayout next, {
    InputSharingDisplaySizeMm? localDisplay,
  }) {
    final effectiveLocal = localDisplay ?? this.localDisplay;
    final localSizeChanged =
        effectiveLocal != null && effectiveLocal != syncedLocalDisplay;
    final nextSizes = (
      local: effectiveLocal,
      syncedLocal: syncedLocalDisplay,
      peer: peerDisplay,
    );
    final same =
        layout.edge == next.edge &&
        layout.span == next.span &&
        layout.offsetMm == next.offsetMm &&
        layout.edgeMapping == next.edgeMapping &&
        layout.pollingRateHz == next.pollingRateHz &&
        !localSizeChanged;
    if (same && revision > 0) {
      return _Authorization(peerId, pairing, next, (
        sync: sync,
        sizes: nextSizes,
      ));
    }
    if (same && revision == 0) {
      return _Authorization(peerId, pairing, next, (
        sync: (revision: _initialRevisionFor(next), synced: 0),
        sizes: nextSizes,
      ));
    }
    final now = DateTime.now().microsecondsSinceEpoch;
    final version = now > revision ? now : revision + 1;
    return _Authorization(peerId, pairing, next, (
      sync: (revision: version, synced: 0),
      sizes: nextSizes,
    ));
  }

  /// Move the local crossing point without changing shared fields unless
  /// physical display size changed.
  _Authorization onDisplay(
    String displayId, {
    InputSharingDisplaySizeMm? localDisplay,
  }) {
    if (layout.displayId == displayId &&
        (localDisplay == null || localDisplay == this.localDisplay)) {
      return this;
    }
    final effectiveLocal = localDisplay ?? this.localDisplay;
    final span = effectiveLocal != null && peerDisplay != null
        ? computeEdgeSpanFromOffsetMm(
            local: effectiveLocal,
            peer: peerDisplay!,
            edge: layout.edge,
            offsetMm: layout.offsetMm,
          )
        : layout.span;
    final offsetMm = effectiveLocal != null && peerDisplay != null
        ? clampEdgeOffsetMm(
            local: effectiveLocal,
            peer: peerDisplay!,
            edge: layout.edge,
            offsetMm: layout.offsetMm.toDouble(),
          )
        : layout.offsetMm;
    return edited(
      InputSharingLayout.aligned(
        displayId: displayId,
        edge: layout.edge,
        alignment: (span: span, offsetMm: offsetMm),
        options: layout.options,
      ),
      localDisplay: effectiveLocal,
    );
  }

  /// Mirror the shared edge, physical offset, and peer display size, retaining
  /// all local-only choices and recomputing local overlap [span].
  _Authorization? mirrored(
    Map<String, int> data, {
    InputSharingDisplaySizeMm? localDisplay,
  }) {
    final version = data['revision'];
    final widthMm = data['displayWidthMm'];
    final heightMm = data['displayHeightMm'];
    if (data.length != _sharedLayoutKeys.length ||
        !data.keys.toSet().containsAll(_sharedLayoutKeys) ||
        version == null ||
        version <= 0 ||
        version >= _maxRevision ||
        widthMm == null ||
        heightMm == null) {
      return null;
    }
    final peerSize = (widthMm: widthMm, heightMm: heightMm);
    if (!isValidDisplayPhysicalSizeMm(peerSize)) return null;
    final source = InputSharingLayout.fromJson({...layout.toJson(), ...data});
    if (source == null) return null;
    final opposite = switch (source.edge) {
      InputSharingEdge.left => InputSharingEdge.right,
      InputSharingEdge.right => InputSharingEdge.left,
      InputSharingEdge.top => InputSharingEdge.bottom,
      InputSharingEdge.bottom => InputSharingEdge.top,
    };
    final effectiveLocal = localDisplay ?? this.localDisplay;
    final mirroredOffset = -source.offsetMm;
    final clampedOffset = effectiveLocal != null
        ? clampEdgeOffsetMm(
            local: effectiveLocal,
            peer: peerSize,
            edge: opposite,
            offsetMm: mirroredOffset.toDouble(),
          )
        : mirroredOffset;
    final span = effectiveLocal != null
        ? computeEdgeSpanFromOffsetMm(
            local: effectiveLocal,
            peer: peerSize,
            edge: opposite,
            offsetMm: clampedOffset,
          )
        : (low: 65535 - source.high, high: 65535 - source.low);
    final next = InputSharingLayout.aligned(
      displayId: layout.displayId,
      edge: opposite,
      alignment: (span: span, offsetMm: clampedOffset),
      options: source.options,
    );
    return _Authorization(peerId, pairing, next, (
      sync: (revision: version, synced: version),
      sizes: (
        local: effectiveLocal,
        syncedLocal: syncedLocalDisplay,
        peer: peerSize,
      ),
    ));
  }
}

/// Wallpaper and HTTP-reply peer-display exchange helpers on [InputSharingCoordinator].
extension InputSharingPeerMediaSync on InputSharingCoordinator {
  /// Sends the selected local display's wallpaper thumbnail once per
  /// `(peerId, displayId)` pair over the encrypted LAN channel.
  Future<void> _publishLocalWallpaper(
    _Authorization grant, {
    Map<String, Uint8List>? cached,
  }) async {
    final send = sendWallpaper;
    final key = '${grant.peerId}:${grant.layout.displayId}';
    if (_closed ||
        send == null ||
        _sendingWallpaper ||
        _sentWallpaperKey == key) {
      return;
    }
    _sendingWallpaper = true;
    try {
      final wallpapers = cached ?? await _backend.displayWallpapers();
      final bytes = wallpapers[grant.layout.displayId];
      if (_closed || bytes == null || bytes.isEmpty || bytes.length > 65536) {
        return;
      }
      final delivered = await send(
        grant.peerId,
        grant.pairing,
        bytes,
      ).timeout(const Duration(seconds: 4));
      if (delivered && !_closed) _sentWallpaperKey = key;
    } on Object {
      // Best-effort visual enhancement; never disrupt layout or input sharing.
    } finally {
      _sendingWallpaper = false;
    }
  }

  /// Returns the selected local display's physical size for an authorized peer
  /// so a NAT-ed sender learns it in the same HTTP 200 layout reply.
  Future<({int widthMm, int heightMm})?> readLocalDisplaySize(
    String peerId,
  ) async {
    if (_closed) return null;
    final saved = await _saved();
    if (saved == null || saved.peerId != peerId) return null;
    return _resolveLocalDisplaySize(saved.layout.displayId);
  }

  /// Returns the selected local display's wallpaper thumbnail for an authorized
  /// peer so a NAT-ed sender receives it in the same HTTP 200 wallpaper reply.
  Future<Uint8List?> readLocalWallpaper(String peerId) async {
    if (_closed) return null;
    final saved = await _saved();
    if (saved == null || saved.peerId != peerId) return null;
    final wallpapers = await _backend.displayWallpapers();
    return wallpapers[saved.layout.displayId];
  }

  /// Records a peer display physical size echoed in an HTTP 200 layout reply,
  /// recomputing the local crossing span and reloading the native slot.
  Future<void> receivePeerDisplay(String peerId, int widthMm, int heightMm) =>
      _serial(() async {
        if (_closed) return;
        final peerSize = (widthMm: widthMm, heightMm: heightMm);
        if (!isValidDisplayPhysicalSizeMm(peerSize)) return;
        final saved = await _saved();
        if (saved == null || saved.peerId != peerId) return;
        final localSize =
            await _resolveLocalDisplaySize(saved.layout.displayId) ??
            saved.localDisplay;
        if (localSize == null) return;
        final clampedOffset = clampEdgeOffsetMm(
          local: localSize,
          peer: peerSize,
          edge: saved.layout.edge,
          offsetMm: saved.layout.offsetMm.toDouble(),
        );
        final nextSpan = computeEdgeSpanFromOffsetMm(
          local: localSize,
          peer: peerSize,
          edge: saved.layout.edge,
          offsetMm: clampedOffset,
        );
        final nextLayout = InputSharingLayout.aligned(
          displayId: saved.layout.displayId,
          edge: saved.layout.edge,
          alignment: (span: nextSpan, offsetMm: clampedOffset),
          options: saved.layout.options,
        );
        if (saved.peerDisplay == peerSize && saved.layout == nextLayout) {
          return;
        }
        final updated = _Authorization(peerId, saved.pairing, nextLayout, (
          sync: saved.sync,
          sizes: (
            local: localSize,
            syncedLocal: saved.syncedLocalDisplay,
            peer: peerSize,
          ),
        ));
        await _backend.save(updated.encode());
        if (_closed) return;
        if (_owner?.peerId == peerId) _owner = updated;
        await _applyReceivedLayout(updated);
      });

  /// Accepts an E2E-encrypted wallpaper thumbnail from an authorized desktop.
  Future<bool> receiveWallpaper(String peerId, Uint8List bytes) =>
      _serial(() async {
        if (_closed || bytes.isEmpty || bytes.length > 65536) return false;
        final saved = await _saved();
        if (saved == null ||
            saved.peerId != peerId ||
            await _backend.pairing(peerId, activate: false) != saved.pairing) {
          return false;
        }
        _peerWallpaper = (peerId: peerId, bytes: Uint8List.fromList(bytes));
        _notifyLayout();
        if (sendWallpaper != null &&
            _sentWallpaperKey != '${saved.peerId}:${saved.layout.displayId}') {
          unawaited(
            InputSharingCoordinator._ignore(_publishLocalWallpaper(saved)),
          );
        }
        return true;
      });
}
