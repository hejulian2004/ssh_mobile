// Share allowlist parsing: explicit IPv4 prefixes and private defaults.
import 'dart:io';

import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:flutter_test/flutter_test.dart';

/// Checks the share allowlist parser and its fail-safe default.
void main() {
  test('defaults are the three private ranges share already accepts', () {
    expect(LanAllowedNetwork.defaults.map((network) => network.cidr), [
      '10.0.0.0/8',
      '172.16.0.0/12',
      '192.168.0.0/16',
    ]);
    expect(
      LanAllowedNetwork.parseList('').map((network) => network.cidr),
      LanAllowedNetwork.defaults.map((network) => network.cidr),
    );
  });

  test('accepts an aligned prefix for private and overlay addresses', () {
    final campus = LanAllowedNetwork.tryParse('172.16.0.0/12');
    final subnet = LanAllowedNetwork.tryParse('10.1.0.0/16');
    final overlay = LanAllowedNetwork.tryParse('100.64.0.0/10');
    final host = LanAllowedNetwork.tryParse('192.168.4.9/32');
    expect(campus, isNotNull);
    expect(subnet, isNotNull);
    expect(overlay, isNotNull);
    expect(host, isNotNull);
    expect(campus!.contains(InternetAddress('172.31.0.1')), isTrue);
    expect(campus.contains(InternetAddress('172.15.1.1')), isFalse);
    expect(subnet!.contains(InternetAddress('10.1.2.3')), isTrue);
    expect(subnet.contains(InternetAddress('10.2.0.1')), isFalse);
    expect(overlay!.contains(InternetAddress('100.121.58.35')), isTrue);
    expect(overlay.contains(InternetAddress('100.128.0.1')), isFalse);
    expect(host!.contains(InternetAddress('192.168.4.9')), isTrue);
    expect(host.contains(InternetAddress('192.168.4.10')), isFalse);
  });

  test(
    'rejects unspecified, loopback, link-local, multicast, and unaligned prefixes',
    () {
      for (final cidr in [
        '0.0.0.0/0',
        '0.0.0.0/8',
        '127.0.0.0/8',
        '169.254.0.0/16',
        '224.0.0.0/8',
        '10.0.0.0/7',
        '172.0.0.0/8',
        '192.168.0.0/15',
        '10.1.2.3/16',
        '172.16.0.1/12',
        '10.0.0.0/08',
        '010.0.0.0/8',
        '10.0.0.0',
      ]) {
        expect(LanAllowedNetwork.tryParse(cidr), isNull, reason: cidr);
      }
    },
  );

  test('corrupt storage falls back to the defaults', () {
    expect(
      LanAllowedNetwork.parseList('127.0.0.0/8').map((network) => network.cidr),
      LanAllowedNetwork.defaults.map((network) => network.cidr),
    );
    expect(
      LanAllowedNetwork.parseList(
        '10.0.0.0/8,10.0.0.0/8',
      ).map((network) => network.cidr),
      LanAllowedNetwork.defaults.map((network) => network.cidr),
    );
  });

  test('a saved list must contain one to eight unique prefixes', () {
    final one = [LanAllowedNetwork.tryParse('10.8.0.0/16')!];
    expect(LanAllowedNetwork.accepts(one), isTrue);
    expect(LanAllowedNetwork.accepts([]), isFalse);
    final nine = List.generate(
      9,
      (index) => LanAllowedNetwork.tryParse('10.$index.0.0/16')!,
    );
    expect(LanAllowedNetwork.accepts(nine), isFalse);
    expect(LanAllowedNetwork.accepts([...one, ...one]), isFalse);
    expect(LanAllowedNetwork.encode(one), '10.8.0.0/16');
  });
}
