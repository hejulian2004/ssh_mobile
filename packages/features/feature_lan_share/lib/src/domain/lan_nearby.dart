// Foreground discovery contract and the bounded GATT descriptor.
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

/// Stable failures only. Never surface platform exception text.
enum NearbyIssue {
  denied,
  disabled,
  unsupported,
  unavailable,
  unreachable,
  conflict,
}

/// App adapter owns permission prompts, system Bluetooth handles and GATT reads.
abstract interface class LanShareNearbyDiscoveryPort {
  /// Emits complete, untrusted descriptors or a [NearbyIssue].
  Stream<Uint8List> get events;

  /// Requests access and publishes only the service UUID over the air.
  Future<void> start(Uint8List descriptor);

  /// Cancels pending work and releases the current discovery generation.
  Future<void> stop();

  /// Releases this adapter permanently.
  Future<void> close();
}

/// A radio observation grants no trust, route or online status.
final class NearbyDescriptor {
  NearbyDescriptor._(
    this.nonce,
    this.binding,
    (String, String) profile,
    (List<String>, int) endpoint,
  ) : alias = profile.$1,
      os = profile.$2,
      addresses = endpoint.$1,
      port = endpoint.$2;
  final String nonce, binding, alias, os;
  final List<String> addresses;
  final int port;

  /// Rotates the identity hint on each new visibility window.
  factory NearbyDescriptor.create({
    required ({String deviceId, String fingerprint}) identity,
    required ({String alias, String os}) profile,
    required Iterable<String> addresses,
    required int port,
  }) {
    final id = const Uuid().v4();
    final label = _label(profile.alias);
    return NearbyDescriptor._(
      id,
      _bind(id, identity.deviceId, identity.fingerprint),
      (label.isEmpty ? profile.os : label, profile.os),
      (
        List<String>.unmodifiable(addresses.where(isLocal).toSet().take(4)),
        port,
      ),
    );
  }

  /// Use an unambiguous, canonical representation for an ephemeral TLS hint.
  static String _bind(String nonce, String id, String fingerprint) => sha256
      .convert(utf8.encode(jsonEncode([nonce, id, fingerprint.toLowerCase()])))
      .toString();

  /// Correlates radio and TLS observations without replacing PIN or trust checks.
  bool matches(String id, String fingerprint) =>
      binding == _bind(nonce, id, fingerprint);

  /// Strip control characters and bidi overrides from untrusted display names.
  static String _label(String input) => String.fromCharCodes(
    input
        .replaceAll(
          RegExp(r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]'),
          '',
        )
        .trim()
        .runes
        .take(32),
  );

  /// Only canonical private IPv4 unicast candidates are eligible for user taps.
  static bool isLocal(String address) {
    final octets = address.split('.');
    if (octets.length != 4) return false;
    for (final part in octets) {
      final n = int.tryParse(part);
      if (n == null || n < 0 || n > 255 || n.toString() != part) return false;
    }
    if (octets.last == '0' || octets.last == '255') return false;
    final b = int.parse(octets[1]);
    return octets.first == '10' ||
        (octets.first == '192' && b == 168) ||
        (octets.first == '172' && b >= 16 && b <= 31);
  }

  /// Fits a single GATT characteristic, including on hosts requiring offset reads.
  Uint8List encode() => Uint8List.fromList(
    utf8.encode(jsonEncode([1, nonce, binding, alias, os, addresses, port])),
  );

  /// Reject malformed, oversized or unsupported observations before publication.
  static NearbyDescriptor? decode(Uint8List value) {
    if (value.isEmpty || value.length > 512) return null;
    try {
      if (jsonDecode(utf8.decode(value)) case [
        1,
        String id,
        String hash,
        String name,
        String platform,
        List<dynamic> ips,
        int p,
      ]) {
        if (!RegExp(
              r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
            ).hasMatch(id) ||
            !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash) ||
            !const ['android', 'ios', 'macos', 'windows'].contains(platform) ||
            name.isEmpty ||
            _label(name) != name ||
            p < 1 ||
            p > 65535 ||
            ips.length > 4 ||
            !ips.every((ip) => ip is String && isLocal(ip))) {
          return null;
        }
        return NearbyDescriptor._(
          id,
          hash,
          (name, platform),
          (List<String>.unmodifiable(ips), p),
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}
