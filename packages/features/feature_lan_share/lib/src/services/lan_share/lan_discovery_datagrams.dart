import 'dart:convert';
import 'dart:io';

import 'lan_share_models.dart';

/// Processes bounded UDP discovery messages independently of socket ownership.
final class LanDiscoveryDatagramHandler {
  LanDiscoveryDatagramHandler({
    required this.advertisement,
    required this.reply,
    required this.onPeer,
    required this.onRemove,
  });

  final Map<String, Object> advertisement;
  final void Function(List<int> bytes, String address, int port) reply;
  final void Function(LanDiscoveredPeer peer) onPeer;
  final void Function(String peerId) onRemove;

  void handle(List<int> bytes, String sourceAddress, int sourcePort) {
    if (bytes.length > 4096 || sourcePort < 1 || sourcePort > 65535) {
      return;
    }
    try {
      final body = jsonDecode(utf8.decode(bytes));
      if (body is! Map<String, dynamic>) return;
      final id = _peerId(body);
      if (id == null) return;
      final type = body['type'];
      if (_isRemoval(type)) {
        onRemove(id);
        return;
      }
      if (type != 'PING' && type != 'PONG') return;
      final announcement = _announcement(body);
      final address = _routableAddress(sourceAddress);
      if (announcement == null || address == null) return;
      if (type == 'PING') {
        reply(
          utf8.encode(jsonEncode({...advertisement, 'type': 'PONG'})),
          address,
          sourcePort,
        );
      }
      // NAT loopback observations need a separately established local mapping.
      if (InternetAddress(address).isLoopback) return;
      onPeer(_peerFrom(id, announcement, address));
    } on Object {
      // Malformed discovery data cannot create a peer or escape the UDP loop.
    }
  }

  String? _peerId(Map<String, dynamic> body) {
    final rawId = body['id'];
    if (rawId is! String || rawId.length > 128) return null;
    final id = rawId.contains('(') && rawId.endsWith(')')
        ? rawId.substring(rawId.lastIndexOf('(') + 1, rawId.length - 1).trim()
        : rawId.trim();
    if (id.isEmpty || id == advertisement['id']) return null;
    return id;
  }

  bool _isRemoval(Object? type) =>
      type == 'BYE' || type == 'DISCONNECT' || type == 'OFFLINE';

  _LanDiscoveryAnnouncement? _announcement(Map<String, dynamic> body) {
    final alias = body['alias'];
    final os = body['os'];
    final port = body['port'];
    final nativePort = body['nativePort'];
    if (!_validText(alias, 128) || !_validText(os, 64) || !_validPort(port)) {
      return null;
    }
    if (nativePort != null && !_validPort(nativePort)) return null;
    return _LanDiscoveryAnnouncement(
      alias: alias as String,
      os: os as String,
      port: port as int,
      nativePort: nativePort as int?,
    );
  }

  bool _validText(Object? value, int maxLength) =>
      value is String && value.isNotEmpty && value.length <= maxLength;

  bool _validPort(Object? value) =>
      value is int && value >= 1 && value <= 65535;

  String? _routableAddress(String sourceAddress) {
    final address = sourceAddress.startsWith('::ffff:')
        ? sourceAddress.substring(7)
        : sourceAddress;
    if (InternetAddress.tryParse(address) == null) return null;
    return address;
  }

  LanDiscoveredPeer _peerFrom(
    String id,
    _LanDiscoveryAnnouncement announcement,
    String address,
  ) {
    return LanDiscoveredPeer(
      deviceId: id,
      alias: announcement.alias,
      ip: address,
      controlPort: announcement.port,
      advertisedNativePort: announcement.nativePort,
      os: announcement.os,
      deviceType: _deviceType(announcement.os),
      lastSeen: DateTime.now(),
    );
  }

  LanDeviceType _deviceType(String os) {
    final lowerOs = os.toLowerCase();
    if (lowerOs.contains('android') || lowerOs.contains('ios')) {
      return LanDeviceType.mobile;
    }
    if (lowerOs.contains('web')) return LanDeviceType.webBrowser;
    return LanDeviceType.desktop;
  }
}

final class _LanDiscoveryAnnouncement {
  const _LanDiscoveryAnnouncement({
    required this.alias,
    required this.os,
    required this.port,
    this.nativePort,
  });

  final String alias;
  final String os;
  final int port;
  final int? nativePort;
}
