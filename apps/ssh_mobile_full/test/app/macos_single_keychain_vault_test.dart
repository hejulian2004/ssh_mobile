// Regression coverage for macOS single keychain vault.
import 'dart:io';

import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/app/macos_single_keychain_vault.dart';

/// Exercise macOS single keychain vault behavior and failure cases.
void main() {
  late Directory tempDir;
  late _CountingSecureStorageDelegate delegate;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('macos-vault-test-');
    delegate = _CountingSecureStorageDelegate();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'bulk reads are snapshots and deletion persists across reopen',
    () async {
      /// Create a vault backed by the test storage.
      MacosSingleKeychainVaultPlatform open() =>
          MacosSingleKeychainVaultPlatform(
            delegate: delegate,
            supportDirectoryProvider: () async =>
                Directory('${tempDir.path}/nested'),
          );
      final vault = open();
      await vault.write(key: 'first', value: 'one', options: {});
      await vault.write(key: 'second', value: 'two', options: {});
      final snapshot = await vault.readAll(options: {});
      expect(snapshot, {'first': 'one', 'second': 'two'});
      snapshot.clear();
      expect(await vault.containsKey(key: 'first', options: {}), isTrue);
      await vault.deleteAll(options: {});
      await vault.deleteAll(options: {});
      expect(await open().readAll(options: {}), isEmpty);
      expect(delegate.deleteCount, 0);
    },
  );

  test('invalid master key cannot be silently replaced', () async {
    delegate.store[MacosSingleKeychainVaultPlatform.masterKeyAccount] = 'AQ==';
    final vault = MacosSingleKeychainVaultPlatform(
      delegate: delegate,
      supportDirectoryProvider: () async => tempDir,
    );
    await expectLater(
      vault.write(key: 'secret', value: 'value', options: {}),
      throwsStateError,
    );
    expect(delegate.writeCount, 0);
  });

  test(
    'read, containsKey, delete, readAll, and deleteAll skip master key when vault file is absent',
    () async {
      var reads = 0;
      final vault = MacosSingleKeychainVaultPlatform(
        delegate: delegate,
        supportDirectoryProvider: () async => tempDir,
        readMasterKey: () async {
          reads += 1;
          return 'BwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwc';
        },
      );

      expect(await vault.read(key: 'missing', options: const {}), isNull);
      expect(
        await vault.containsKey(key: 'missing', options: const {}),
        isFalse,
      );
      expect(await vault.readAll(options: const {}), isEmpty);
      await vault.delete(key: 'missing', options: const {});
      await vault.deleteAll(options: const {});
      expect(reads, 0);
      expect(delegate.readCount, 0);
      expect(delegate.writeCount, 0);

      await vault.write(key: 'first', value: '1', options: const {});
      expect(reads, 1);
      expect(await vault.read(key: 'first', options: const {}), '1');
    },
  );

  test(
    'a supplied master-key reader is used once for the whole vault',
    () async {
      var reads = 0;
      final vault = MacosSingleKeychainVaultPlatform(
        delegate: delegate,
        supportDirectoryProvider: () async => tempDir,
        readMasterKey: () async {
          reads += 1;
          return 'BwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwc';
        },
      );
      await vault.write(key: 'a', value: '1', options: const {});
      await vault.write(key: 'b', value: '2', options: const {});
      expect(await vault.read(key: 'a', options: const {}), '1');
      expect(reads, 1);
      expect(delegate.readCount, 0);
      expect(delegate.writeCount, 0);
    },
  );

  test('stores many keys behind one single Keychain master key access', () async {
    final vault1 = MacosSingleKeychainVaultPlatform(
      delegate: delegate,
      supportDirectoryProvider: () async => tempDir,
    );

    await vault1.write(key: 'lan_tls_cert_pem', value: 'cert-1', options: {});
    await vault1.write(
      key: 'lan_tls_private_key_pem',
      value: 'key-1',
      options: {},
    );
    await vault1.write(
      key: 'network_identity_bundle_v2',
      value: 'net-1',
      options: {},
    );
    await vault1.write(
      key: 'connection.v2.password.srv-1',
      value: 'pw-1',
      options: {},
    );

    // Even after 4 writes, the delegate Keychain was read once and written once
    // (only for the single master key).
    expect(delegate.readCount, 1);
    expect(delegate.writeCount, 1);
    expect(
      delegate.store.keys.single,
      MacosSingleKeychainVaultPlatform.masterKeyAccount,
    );

    // A fresh process (new vault instance) unlocks all 4 keys with ONLY 1 Keychain read.
    final vault2 = MacosSingleKeychainVaultPlatform(
      delegate: delegate,
      supportDirectoryProvider: () async => tempDir,
    );
    expect(await vault2.read(key: 'lan_tls_cert_pem', options: {}), 'cert-1');
    expect(
      await vault2.read(key: 'lan_tls_private_key_pem', options: {}),
      'key-1',
    );
    expect(
      await vault2.read(key: 'network_identity_bundle_v2', options: {}),
      'net-1',
    );
    expect(
      await vault2.read(key: 'connection.v2.password.srv-1', options: {}),
      'pw-1',
    );
    expect(delegate.readCount, 2); // 1 from vault1 + 1 from vault2
    expect(delegate.writeCount, 1);

    // Deleting a non-existent or existing key never touches Keychain delete.
    await vault2.delete(key: 'non_existent', options: {});
    await vault2.delete(key: 'lan_tls_cert_pem', options: {});
    expect(
      await vault2.containsKey(key: 'lan_tls_cert_pem', options: {}),
      isFalse,
    );
    expect(delegate.deleteCount, 0);
  });

  test('fails closed when encrypted vault file is tampered', () async {
    final vault1 = MacosSingleKeychainVaultPlatform(
      delegate: delegate,
      supportDirectoryProvider: () async => tempDir,
    );
    await vault1.write(key: 'secret', value: 'value', options: {});

    final file = File('${tempDir.path}/secure_vault.enc');
    final bytes = await file.readAsBytes();
    bytes[bytes.length - 1] ^= 0xff;
    await file.writeAsBytes(bytes, flush: true);

    final vault2 = MacosSingleKeychainVaultPlatform(
      delegate: delegate,
      supportDirectoryProvider: () async => tempDir,
    );
    await expectLater(
      vault2.read(key: 'secret', options: {}),
      throwsA(anything),
    );
  });
}

final class _CountingSecureStorageDelegate
    extends FlutterSecureStoragePlatform {
  final Map<String, String> store = {};
  int readCount = 0;
  int writeCount = 0;
  int deleteCount = 0;

  /// Check whether the vault contains this key.
  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => store.containsKey(key);

  /// Remove one entry without disturbing other keys.
  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {
    deleteCount++;
    store.remove(key);
  }

  /// Clear vault entries as one operation.
  @override
  Future<void> deleteAll({required Map<String, String> options}) async {
    deleteCount++;
    store.clear();
  }

  /// Read a single entry by key.
  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    readCount++;
    return store[key];
  }

  /// Read the current vault contents.
  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async {
    readCount++;
    return Map<String, String>.from(store);
  }

  /// Store an entry under its vault key.
  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    writeCount++;
    store[key] = value;
  }
}
