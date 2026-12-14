// Channel contract tests using synthetic, bounded byte events.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nearby_bluetooth/nearby_bluetooth.dart';

/// Verify discovery does not leak callbacks between sessions.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('rejects stale or oversized reads and closes once', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('ssh_mobile/nearby');
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    final radio = NearbyBluetooth();
    final reads = <Uint8List>[];
    final sub = radio.events.listen(
      reads.add,
      onError: (Object e) {
        expect(e, isA<PlatformException>());
      },
    );
    await expectLater(radio.start(Uint8List(513)), throwsStateError);
    await radio.start(Uint8List(1));
    final generation = (calls.first.arguments as Map)['generation'];

    /// Deliver callbacks like a platform driver.
    Future<void> found(int gen, int size) async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall('found', {'generation': gen, 'value': Uint8List(size)}),
        ),
        (_) {},
      );
    }

    await found(generation, 512);
    await found(generation, 513);
    final failure = expectLater(
      radio.events.firstWhere((_) => false),
      throwsA(isA<PlatformException>()),
    );
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        MethodCall('error', {'generation': generation, 'value': 'disabled'}),
      ),
      (_) {},
    );
    await failure;
    await radio.stop();
    await radio.start(Uint8List(3));
    await found(generation, 1);
    expect(reads.single.length, 512);
    await radio.close();
    await radio.close();
    expect(calls.map((call) => call.method), [
      'start',
      'stop',
      'start',
      'stop',
    ]);
    await sub.cancel();
    messenger.setMockMethodCallHandler(channel, null);
  });
}
