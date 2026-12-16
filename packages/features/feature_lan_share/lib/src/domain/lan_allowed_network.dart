// User-edited private IPv4 prefixes for the whole LAN share feature.
import 'dart:io';

/// One aligned private IPv4 prefix the share feature may use.
///
/// The prefix must lie wholly inside `10.0.0.0/8`, `172.16.0.0/12`, or
/// `192.168.0.0/16`. Public addresses, carrier-grade NAT, and link-local
/// ranges are not configurable here.
final class LanAllowedNetwork {
  const LanAllowedNetwork._(this._network, this.prefixLength);

  /// Network address in host byte order.
  final int _network;

  /// Prefix length from 8 through 32.
  final int prefixLength;

  /// Smallest list a user can save.
  static const int minimumCount = 1;

  /// Largest list a user can save.
  static const int maximumCount = 8;

  /// Ranges share already treats as local when the user has not edited them.
  static final List<LanAllowedNetwork> defaults = List.unmodifiable([
    LanAllowedNetwork._(0x0A000000, 8),
    LanAllowedNetwork._(0xAC100000, 12),
    LanAllowedNetwork._(0xC0A80000, 16),
  ]);

  /// Parses `a.b.c.d/prefix`.
  ///
  /// Returns null for a public prefix, a prefix shorter than 8, a prefix that
  /// crosses two private classes, or a network whose host bits are not zero.
  static LanAllowedNetwork? tryParse(String raw) {
    final text = raw.trim();
    final slash = text.split('/');
    if (slash.length != 2) return null;
    final prefix = int.tryParse(slash[1]);
    if (prefix == null ||
        slash[1] != prefix.toString() ||
        prefix < 8 ||
        prefix > 32) {
      return null;
    }
    final parts = slash[0].split('.');
    if (parts.length != 4) return null;
    var ip = 0;
    for (final part in parts) {
      final octet = int.tryParse(part);
      if (octet == null ||
          part != octet.toString() ||
          octet < 0 ||
          octet > 255) {
        return null;
      }
      ip = (ip << 8) | octet;
    }
    final mask = _prefixMask(prefix);
    if ((ip & mask) != ip) return null;
    final last = ip | (mask ^ 0xFFFFFFFF);
    final startClass = _privateClass(ip);
    if (startClass == null || startClass != _privateClass(last)) return null;
    return LanAllowedNetwork._(ip, prefix);
  }

  /// Reads a comma-separated list.
  ///
  /// An empty string is the default list. Any invalid token, duplicate, or
  /// count outside 1..=8 also falls back to the defaults so a damaged
  /// preference cannot lock sharing out.
  static List<LanAllowedNetwork> parseList(String stored) {
    final text = stored.trim();
    if (text.isEmpty) return List.unmodifiable(defaults);
    final parsed = <LanAllowedNetwork>[];
    for (final token in text.split(',')) {
      final network = tryParse(token);
      if (network == null) return List.unmodifiable(defaults);
      parsed.add(network);
    }
    if (!accepts(parsed)) return List.unmodifiable(defaults);
    return List.unmodifiable(parsed);
  }

  /// True when [networks] has 1 to 8 unique prefixes.
  static bool accepts(List<LanAllowedNetwork> networks) {
    if (networks.length < minimumCount || networks.length > maximumCount) {
      return false;
    }
    final seen = <String>{};
    for (final network in networks) {
      if (!seen.add(network.cidr)) return false;
    }
    return true;
  }

  /// Stores [networks] as comma-separated CIDR text.
  static String encode(List<LanAllowedNetwork> networks) =>
      networks.map((network) => network.cidr).join(',');

  /// Canonical `a.b.c.d/prefix` text.
  String get cidr {
    final first = (_network >> 24) & 0xFF;
    final second = (_network >> 16) & 0xFF;
    final third = (_network >> 8) & 0xFF;
    final fourth = _network & 0xFF;
    return '$first.$second.$third.$fourth/$prefixLength';
  }

  /// True when [address] is an IPv4 address inside this prefix.
  bool contains(InternetAddress address) {
    if (address.type != InternetAddressType.IPv4) return false;
    final bytes = address.rawAddress;
    final ip = (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
    return (ip & _prefixMask(prefixLength)) == _network;
  }

  /// True when [host] parses as an IPv4 address inside this prefix.
  bool containsHost(String host) {
    final address = InternetAddress.tryParse(host);
    if (address == null) return false;
    return contains(address);
  }

  /// Two prefixes match when the network address and length match.
  @override
  bool operator ==(Object other) =>
      other is LanAllowedNetwork &&
      other._network == _network &&
      other.prefixLength == prefixLength;

  /// Hash of the network address and prefix length.
  @override
  int get hashCode => Object.hash(_network, prefixLength);
}

/// Bits that belong to the network, with the host bits clear.
int _prefixMask(int prefix) {
  if (prefix >= 32) return 0xFFFFFFFF;
  if (prefix <= 0) return 0;
  return (~((1 << (32 - prefix)) - 1)) & 0xFFFFFFFF;
}

/// Valid unicast CIDR check: rejects 0/8, loopback 127/8, link-local 169.254/16,
/// and multicast/reserved ranges (>= 224.0.0.0) without hardcoding VPN subnets.
int? _privateClass(int ip) {
  final first = (ip >> 24) & 0xFF;
  final second = (ip >> 16) & 0xFF;
  if (first == 0 || first == 127 || first >= 224) return null;
  if (first == 169 && second == 254) return null;
  if (first == 10) return 1000;
  if (first == 172) {
    if (second >= 16 && second <= 31) return 1001;
    return second < 16 ? 1002 : 1003;
  }
  if (first == 192 && second == 168) return 1004;
  return first;
}
