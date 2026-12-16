import 'dart:io';

import '../../domain/lan_share_ports.dart';

/// Loads the current eligible local IPv4 candidates from the host OS.
abstract interface class LanShareLocalIpv4CandidateSource {
  Future<List<LanShareLocalIpv4Candidate>> loadCandidates();
}

/// Feature-owned candidate collection through the cross-platform Dart API.
final class DartLanShareLocalIpv4CandidateSource
    implements LanShareLocalIpv4CandidateSource {
  const DartLanShareLocalIpv4CandidateSource();

  @override
  Future<List<LanShareLocalIpv4Candidate>> loadCandidates() async {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.IPv4,
    );
    final candidates = <LanShareLocalIpv4Candidate>[];
    for (final interface in interfaces) {
      final virtual = _isVirtualNetworkInterface(interface.name);
      for (final address in interface.addresses) {
        if (address.type != InternetAddressType.IPv4 ||
            address.isLoopback ||
            address.address.startsWith('169.254.')) {
          continue;
        }
        // 物理网卡直接保留；虚拟/TUN 网卡仅放行标准 RFC6598（100.64.0.0/10）覆盖网，
        // 既主动识别 Tailscale 等覆盖网卡，又继续过滤 Docker/VM 虚拟网桥。
        if (virtual && !isSharedCgnatIpv4(address.address)) {
          continue;
        }
        candidates.add(
          LanShareLocalIpv4Candidate(
            address: address.address,
            interfaceName: interface.name,
            interfaceIndex: interface.index,
          ),
        );
      }
    }
    return sortLanShareLocalIpv4Candidates(candidates);
  }

  /// 返回 [address] 是否属于 RFC6598 共享内网段（`100.64.0.0/10`）。
  static bool isSharedCgnatIpv4(String address) {
    final parts = address.split('.');
    if (parts.length != 4) return false;
    final first = int.tryParse(parts[0]);
    final second = int.tryParse(parts[1]);
    return first == 100 && second != null && second >= 64 && second <= 127;
  }

  static bool _isVirtualNetworkInterface(String name) {
    final lowerName = name.toLowerCase();
    const markers = <String>[
      'docker',
      'vethernet',
      'vbox',
      'vmnet',
      'wireguard',
      'wintun',
      'tailscale',
      'zerotier',
      'hamachi',
      'nordlynx',
      'mullvad',
      'vpn',
      'tun',
      'tap',
      'utun',
      'ppp',
    ];
    return markers.any(lowerName.contains);
  }
}

/// Applies explicit override precedence before delegating Automatic selection.
final class LanShareLocalAddressResolver {
  const LanShareLocalAddressResolver({
    required this.candidateSource,
    required this.selectionPort,
  });

  final LanShareLocalIpv4CandidateSource candidateSource;
  final LanShareLocalAddressSelectionPort selectionPort;

  Future<LanShareLocalAddressSelectionResult> resolve({
    String? override,
  }) async {
    late final List<LanShareLocalIpv4Candidate> candidates;
    try {
      candidates = await candidateSource.loadCandidates();
    } on Object {
      return const LanShareLocalAddressUnavailable();
    }

    if (override != null) {
      for (final candidate in candidates) {
        if (candidate.address == override) {
          return LanShareLocalAddressSelected(candidate);
        }
      }
      return LanShareLocalAddressStaleOverride(override);
    }

    try {
      return await selectionPort.selectPreferredIpv4(
        sortLanShareLocalIpv4Candidates(candidates),
      );
    } on Object {
      return const LanShareLocalAddressUnavailable();
    }
  }
}
