// Unit tests verifying Flow Link's macOS single-keychain vault keeps all
// entries in one encrypted file and queries Keychain at most once.

import 'dart:io';

import 'package:flow_link/app/macos_single_keychain_vault.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

final class _CountingKeychain extends FlutterSecureStoragePlatform {
  final Map<String, String> items = <String, String>{};
  int readCalls = 0;
  int writeCalls = 0;

  /// Test helper for `containsKey`.
  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => items.containsKey(key);

  /// Test helper for `delete`.
  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async => items.remove(key);

  /// Test helper for `deleteAll`.
  @override
  Future<void> deleteAll({required Map<String, String> options}) async =>
      items.clear();

  /// Test helper for `read`.
  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    readCalls++;
    return items[key];
  }

  /// Test helper for `readAll`.
  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async => Map<String, String>.from(items);

  /// Test helper for `write`.
  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    writeCalls++;
    items[key] = value;
  }
}

/// Runs the test suite.
void main() {
  test(
    'uses isolated single master key across multiple vault entries',
    () async {
      final dir = await Directory.systemTemp.createTemp('flow-link-vault-');
      addTearDown(() => dir.delete(recursive: true));
      final keychain = _CountingKeychain();

      final vault = MacosSingleKeychainVaultPlatform(
        delegate: keychain,
        supportDirectoryProvider: () async => dir,
      );

      await vault.write(
        key: 'flow_link_device_id_v1',
        value: 'input-1',
        options: const {},
      );
      await vault.write(
        key: 'flow_link_device_alias_v1',
        value: 'Mac',
        options: const {},
      );
      await vault.write(
        key: 'flow_link_identity_bundle_v1',
        value: 'bundle',
        options: const {},
      );

      expect(keychain.readCalls, 1);
      expect(keychain.writeCalls, 1);
      expect(keychain.items.keys, [
        MacosSingleKeychainVaultPlatform.masterKeyAccount,
      ]);
      expect(
        MacosSingleKeychainVaultPlatform.masterKeyAccount,
        'flow_link_macos_vault_master_key_v1',
      );

      final reopened = MacosSingleKeychainVaultPlatform(
        delegate: keychain,
        supportDirectoryProvider: () async => dir,
      );
      expect(
        await reopened.read(key: 'flow_link_device_id_v1', options: const {}),
        'input-1',
      );
      expect(
        await reopened.read(
          key: 'flow_link_device_alias_v1',
          options: const {},
        ),
        'Mac',
      );
      expect(
        await reopened.containsKey(
          key: 'flow_link_identity_bundle_v1',
          options: const {},
        ),
        isTrue,
      );
      expect(keychain.readCalls, 2);

      await reopened.delete(
        key: 'flow_link_device_alias_v1',
        options: const {},
      );
      expect(
        await reopened.read(
          key: 'flow_link_device_alias_v1',
          options: const {},
        ),
        isNull,
      );
      expect(await reopened.readAll(options: const {}), hasLength(2));

      await reopened.deleteAll(options: const {});
      expect(await reopened.readAll(options: const {}), isEmpty);
    },
  );

  test('rejects corrupted vault payload', () async {
    final dir = await Directory.systemTemp.createTemp('flow-link-vault-bad-');
    addTearDown(() => dir.delete(recursive: true));
    await File('${dir.path}/secure_vault.enc').writeAsBytes([1, 2, 3]);
    final vault = MacosSingleKeychainVaultPlatform(
      delegate: _CountingKeychain(),
      supportDirectoryProvider: () async => dir,
    );
    await expectLater(
      vault.read(key: 'k', options: const {}),
      throwsStateError,
    );
  });
}
