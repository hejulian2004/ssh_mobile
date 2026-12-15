// Verifies BLE observation privacy, endpoint binding and foreground lifetime.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:flutter_test/flutter_test.dart';

/// Simulates a radio without real devices or permissions.
class _Radio implements LanShareNearbyDiscoveryPort {
  final stream = StreamController<Uint8List>.broadcast(sync: true);
  final started = <Uint8List>[];
  Completer<void>? permission;
  NearbyIssue? issue;
  Uint8List? early;
  int stopped = 0;

  /// Captures the GATT descriptor only after access is granted.
  @override
  Future<void> start(Uint8List value) async {
    await permission?.future;
    if (issue != null) throw issue!;
    if (early != null) stream.add(early!);
    started.add(value);
  }

  /// Emits raw, untrusted GATT reads.
  @override
  Stream<Uint8List> get events => stream.stream;

  /// Counts released leases.
  @override
  Future<void> stop() async {
    stopped++;
  }

  /// Ends radio ownership.
  @override
  Future<void> close() => stream.close();
}

/// Builds non-secret deterministic discovery input.
NearbyDescriptor _offer(String name) => NearbyDescriptor.create(
  identity: (deviceId: name, fingerprint: 'a' * 64),
  profile: (alias: 'Phone', os: 'ios'),
  addresses: ['10.1.1.1', '127.0.0.1', '8.8.8.8', '192.168.4.4'],
  port: 4242,
);

/// Controlled timer with real async cancellation.
class _Tick extends Fake implements Timer {
  @override
  int tick = 0;
  @override
  bool isActive = true;

  /// Records cancellation of visibility.
  @override
  void cancel() {
    isActive = false;
  }
}

/// Exercises the public discovery contract.
void main() {
  test(
    'descriptor rotates, binds certificate and excludes stable identities',
    () {
      final local = _offer('test-identity');
      final value = local.encode();
      expect(utf8.decode(value), isNot(contains('test-identity')));
      expect(utf8.decode(value), isNot(contains('a' * 64)));
      final read = NearbyDescriptor.decode(value)!;
      expect(read.addresses, ['10.1.1.1', '192.168.4.4']);
      expect(read.matches('test-identity', 'a' * 64), isTrue);
      expect(read.matches('other', 'a' * 64), isFalse);
      expect(read.matches('test-identity', 'b' * 64), isFalse);
      expect(_offer('test-identity').nonce, isNot(local.nonce));
      for (final bad in ['{}', '[]', 'bad', 'a' * 513]) {
        expect(
          NearbyDescriptor.decode(Uint8List.fromList(utf8.encode(bad))),
          isNull,
        );
      }
      for (final bad in [
        '0.0.0.0',
        '127.0.0.1',
        '::1',
        '8.8.8.8',
        '10.1.1.1/24',
        '192.168.4.255',
        '10.01.1.1',
        '172.32.1.1',
        '169.254.1.2',
      ]) {
        expect(NearbyDescriptor.isLocal(bad), isFalse);
      }
      expect(NearbyDescriptor.isLocal('172.31.1.2'), isTrue);
    },
  );
  test('scans on demand, deduplicates by nonce and expires', () async {
    final timer = _Tick();
    late void Function(Timer) advance;
    final radio = _Radio();
    final owner = LanNearbyCoordinator(radio);
    expect(radio.started, isEmpty);
    final self = _offer('self');
    radio.early = _offer('beforeStartCompletes').encode();
    await runZoned(
      () => owner.start(() async => self),
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer: (zone, parent, origin, duration, callback) {
          expect(duration, const Duration(seconds: 1));
          advance = callback;
          return timer;
        },
      ),
    );
    expect(owner.remaining, 120);
    expect(owner.observations, hasLength(1));
    advance(timer..tick = 30);
    radio.stream.add(self.encode());
    radio.stream.add(Uint8List(2));
    expect(owner.observations, isEmpty);
    final remote = _offer('remote');
    radio.stream.add(remote.encode());
    radio.stream.add(remote.encode());
    expect(owner.observations.single.nonce, remote.nonce);
    advance(timer..tick = 60);
    expect(owner.observations, isEmpty);
    advance(timer..tick = 120);
    expect(timer.isActive, isFalse);
    expect(owner.remaining, 0);
    expect(owner.observations, isEmpty);
    expect(radio.stopped, 1);
    final release = owner.close();

    await release;
    await owner.close();
    expect(radio.stream.isClosed, isTrue);
  });
  test(
    'late permission cannot resurrect cancelled radio and retry succeeds',
    () async {
      final radio = _Radio()..permission = Completer<void>();
      final owner = LanNearbyCoordinator(radio);
      final pending = owner.start(() async => _offer('self'));
      await Future<void>.delayed(Duration.zero);
      final stopped = owner.stop();
      radio.permission!.complete();
      await pending;
      await stopped;
      expect(owner.remaining, 0);
      expect(radio.stopped, greaterThan(0));
      radio.issue = NearbyIssue.denied;
      await owner.start(() async => _offer('self'));
      expect(owner.issue, NearbyIssue.denied);
      radio.issue = null;
      await owner.start(() async => _offer('self'));
      expect(owner.issue, isNull);
      radio.stream.addError(NearbyIssue.disabled);
      await Future<void>.delayed(Duration.zero);
      expect(owner.remaining, 0);
      expect(owner.issue, NearbyIssue.disabled);
      await owner.close();
    },
  );
}
