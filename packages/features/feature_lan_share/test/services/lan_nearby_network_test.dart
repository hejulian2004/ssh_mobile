// Temporary hotspot ownership and late completion tests.
import 'dart:async';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:flutter_test/flutter_test.dart';

/// Locks one request until the test simulates the platform callback.
class _Network implements LanShareNearbyNetworkPort {
  final pending = Completer<NearbyNetworkLease>();
  final ended = StreamController<int>.broadcast(sync: true);
  final released = <int>[];

  /// Only the requested owner can be stopped.
  @override
  Future<void> release(int id) async {
    released.add(id);
  }

  /// System hotspot interruptions.
  @override
  Stream<int> get interruptions => ended.stream;

  /// Simulate a delayed system dialog.
  @override
  Future<NearbyNetworkLease> create(int id) => pending.future;
}

/// Use synthetic credentials only inside the in-memory lease.
void main() {
  test('late hotspot completion cannot survive stop', () async {
    final network = _Network();
    final owner = LanNearbyNetworkCoordinator(network);
    final pending = owner.create();
    expect(owner.starting, isTrue);
    await owner.stop();
    network.pending.complete(NearbyNetworkLease(1, 'fixture', 'example-only'));
    await pending;
    expect(owner.lease, isNull);
    expect(network.released, contains(1));
    await owner.close();
    await network.ended.close();
  });
  test('only the current system interruption clears a hotspot', () async {
    final network = _Network();
    final owner = LanNearbyNetworkCoordinator(network);
    network.pending.complete(NearbyNetworkLease(1, 'fixture', 'example-only'));
    await owner.create();
    expect(owner.lease!.ssid, 'fixture');
    expect(owner.lease.toString(), isNot(contains('example-only')));
    network.ended.add(2);
    expect(owner.lease, isNotNull);
    network.ended.add(1);
    expect(owner.lease, isNull);
    expect(owner.failed, isTrue);
    await owner.close();
    await network.ended.close();
  });
  test('permission failure does not claim an active network', () async {
    final network = _Network();
    final owner = LanNearbyNetworkCoordinator(network);
    final pending = owner.create();
    network.pending.completeError(NearbyIssue.denied);
    await pending;
    expect(owner.failed, isTrue);
    expect(owner.lease, isNull);
    await owner.close();
    await network.ended.close();
  });
}
