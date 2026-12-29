// Regression tests for lazy desktop input sharing grant storage.
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:desktop_input_sharing/desktop_input_sharing.dart';

/// Verifies cold-start grant loading avoids touching secure storage when empty.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'skips secure storage read after observing no saved grant and reloads after save',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final storage = _CountingSecureStorage();
      final store = DesktopInputSharingGrantStore(storage: storage);

      // First check after upgrade probes once and records absence.
      expect(await store.load(), isNull);
      expect(storage.readCalls, 1);

      // Subsequent cold starts skip secure storage.
      expect(await store.load(), isNull);
      expect(storage.readCalls, 1);

      // Deleting when already absent also skips secure storage.
      await store.save(null);
      expect(storage.deleteCalls, 0);

      // Saving a grant writes it and re-enables loading.
      await store.save('{"peer":"p1"}');
      expect(storage.writeCalls, 1);
      expect(await store.load(), '{"peer":"p1"}');
      expect(storage.readCalls, 2);

      // Clearing deletes once and suppresses subsequent reads.
      await store.save(null);
      expect(storage.deleteCalls, 1);
      expect(await store.load(), isNull);
      expect(storage.readCalls, 2);
    },
  );
}

final class _CountingSecureStorage implements FlutterSecureStorage {
  final Map<String, String> values = <String, String>{};
  int readCalls = 0;
  int writeCalls = 0;
  int deleteCalls = 0;

  /// Records read, write, and delete invocations for assertions.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    final key = invocation.namedArguments[#key] as String?;
    switch (invocation.memberName) {
      case #read:
        readCalls++;
        return Future<String?>.value(key == null ? null : values[key]);
      case #write:
        writeCalls++;
        final value = invocation.namedArguments[#value] as String?;
        if (key != null && value != null) values[key] = value;
        return Future<void>.value();
      case #delete:
        deleteCalls++;
        if (key != null) values.remove(key);
        return Future<void>.value();
      default:
        throw UnimplementedError('Unexpected secure-storage call: $invocation');
    }
  }
}
