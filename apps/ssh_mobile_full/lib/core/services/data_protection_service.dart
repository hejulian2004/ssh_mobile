import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:isolate';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../services/app_log_service.dart';

/// AES-256-GCM 加密/解密层，用于保护持久化到 SharedPreferences 的敏感数据。
///
/// 架构：密钥生成 → 存入平台 Keychain → 内存缓存 → 加解密。
/// 首次运行时自动生成 256 位密钥并存入 FlutterSecureStorage，
/// 后续从内存缓存读取（避免频繁访问 Keychain）。
///
/// 加密输出格式：`ssh-mobile-v1:<base64(json({n:nonce, m:mac, c:ciphertext}))>`
/// 通过前缀判断是否已加密，兼容历史明文数据。
class DataProtectionService {
  // FlutterSecureStorage 中存储 AES 密钥的键名
  static const _keyStorageKey = 'data_protection_key_v1';
  // 加密数据的前缀标识，用于 isEncrypted 检测
  static const encryptedPrefix = 'ssh-mobile-v1:';
  static const encryptedBytesPrefix = 'ssh-mobile-bin-v1:';
  static const _workerThreshold = 256 * 1024;
  static final List<int> _encryptedBytesPrefixBytes = utf8.encode(
    encryptedBytesPrefix,
  );

  static final DataProtectionService instance = DataProtectionService._();

  // macOS Data Protection Keychain 需要额外的签名授权，否则返回 -34018 错误
  // 因此显式关闭 usesDataProtectionKeychain
  final FlutterSecureStorage _secureStorage;
  final AesGcm _algorithm;
  final bool _useWorkerCipher;
  SecretKey? _cachedKey; // 内存缓存，避免高频 Keychain 读取
  Future<SecretKey>? _keyLoad;

  DataProtectionService._({
    FlutterSecureStorage? secureStorage,
    AesGcm? algorithm,
  }) : _secureStorage =
           secureStorage ??
           const FlutterSecureStorage(
             mOptions: MacOsOptions(usesDataProtectionKeychain: false),
           ),
       _algorithm = algorithm ?? AesGcm.with256bits(),
       _useWorkerCipher = algorithm == null;

  @visibleForTesting
  DataProtectionService.forTesting({
    FlutterSecureStorage? secureStorage,
    AesGcm? algorithm,
  }) : this._(secureStorage: secureStorage, algorithm: algorithm);

  /// 加密明文字符串，返回带前缀的密文。
  /// 空字符串直接返回特化格式 '$encryptedPrefix.' 以保持判据一致性。
  Future<String> encryptString(String plaintext) async {
    if (plaintext.isEmpty) return '$encryptedPrefix.';
    try {
      final key = await _getOrCreateKey();
      final secretBox = await _algorithm.encryptString(
        plaintext,
        secretKey: key,
      );
      final payload = {
        'n': base64Encode(secretBox.nonce), // 随机 nonce（每次加密不同）
        'm': base64Encode(secretBox.mac.bytes), // 认证标签，防篡改
        'c': base64Encode(secretBox.cipherText), // 密文
      };
      return '$encryptedPrefix${base64Encode(utf8.encode(jsonEncode(payload)))}';
    } catch (e, stackTrace) {
      AppLogService.instance.error(
        'Failed to encrypt string',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// 解密密文。如果输入不以 encryptedPrefix 开头，视为未加密直接返回。
  Future<String> decryptString(String value) async {
    if (!isEncrypted(value)) return value;
    final body = value.substring(encryptedPrefix.length);
    if (body == '.') return '';

    try {
      final decoded = utf8.decode(base64Decode(body));
      final payload = jsonDecode(decoded) as Map<String, dynamic>;
      final key = await _getOrCreateKey();
      // 重建 SecretBox（nonce + ciphertext + mac）
      final box = SecretBox(
        base64Decode(payload['c'] as String),
        nonce: base64Decode(payload['n'] as String),
        mac: Mac(base64Decode(payload['m'] as String)),
      );
      return await _algorithm.decryptString(box, secretKey: key);
    } catch (e, stackTrace) {
      AppLogService.instance.error(
        'Failed to decrypt string',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// 判断字符串是否已加密（以 'ssh-mobile-v1:' 开头）
  bool isEncrypted(String value) => value.startsWith(encryptedPrefix);

  Future<Uint8List> encryptBytes(Uint8List bytes) async {
    if (bytes.isEmpty) {
      return Uint8List.fromList(utf8.encode('$encryptedBytesPrefix.'));
    }
    try {
      final key = await _getOrCreateKey();
      if (!kIsWeb && _useWorkerCipher && bytes.length >= _workerThreshold) {
        return await compute(_encryptBinary, (
          bytes: TransferableTypedData.fromList([bytes]),
          key: key,
          androidToken: _androidBinaryToken,
        ));
      }
      final secretBox = await _algorithm.encrypt(bytes, secretKey: key);
      return _encodeBinaryEnvelope(secretBox);
    } catch (_, stackTrace) {
      AppLogService.instance.error(
        'Failed to encrypt bytes',
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<Uint8List> decryptBytes(
    Uint8List bytes, {
    int? maxPlaintextBytes,
  }) async {
    if (maxPlaintextBytes != null && maxPlaintextBytes < 0) {
      throw ArgumentError.value(maxPlaintextBytes, 'maxPlaintextBytes');
    }
    if (!isEncryptedBytes(bytes)) {
      _checkPlaintextLength(bytes.length, maxPlaintextBytes);
      return bytes;
    }
    try {
      final offload = !kIsWeb && bytes.length >= _workerThreshold;
      final cachedKey = _cachedKey;
      if (offload && _useWorkerCipher && cachedKey != null) {
        return await compute(_openBinaryEnvelope, (
          bytes: TransferableTypedData.fromList([bytes]),
          limit: maxPlaintextBytes,
          key: cachedKey,
          androidToken: _androidBinaryToken,
        ));
      }
      final box = offload
          ? await compute(_decodeLargeBinaryEnvelope, (
              bytes: TransferableTypedData.fromList([bytes]),
              limit: maxPlaintextBytes,
            ))
          : _decodeBinaryEnvelope(bytes, maxPlaintextBytes);
      if (box == null) return Uint8List(0);
      final key = await _getOrCreateKey();
      if (!kIsWeb &&
          _useWorkerCipher &&
          box.cipherText.length >= _workerThreshold) {
        return await compute(_decryptBinary, (
          box: box,
          key: key,
          androidToken: _androidBinaryToken,
        ));
      }
      final plaintext = await _algorithm.decrypt(box, secretKey: key);
      return _asBytes(plaintext);
    } catch (_, stackTrace) {
      AppLogService.instance.error(
        'Failed to decrypt bytes',
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  bool isEncryptedBytes(Uint8List bytes) {
    if (bytes.length < _encryptedBytesPrefixBytes.length) return false;
    for (var i = 0; i < _encryptedBytesPrefixBytes.length; i++) {
      if (bytes[i] != _encryptedBytesPrefixBytes[i]) return false;
    }
    return true;
  }

  RootIsolateToken? get _androidBinaryToken =>
      !kIsWeb && Platform.isAndroid ? RootIsolateToken.instance : null;

  /// 获取或创建 AES-256 密钥。
  /// 优先从内存缓存 _cachedKey 读，其次读 Keychain，
  /// 最后生成新密钥并存入 Keychain。
  Future<SecretKey> _getOrCreateKey() async {
    final existing = _cachedKey;
    if (existing != null) return existing;
    final load = _keyLoad ??= _loadOrCreateKey();
    try {
      return await load;
    } finally {
      if (identical(_keyLoad, load)) _keyLoad = null;
    }
  }

  Future<SecretKey> _loadOrCreateKey() async {
    try {
      final stored = await _secureStorage.read(key: _keyStorageKey);
      if (stored?.isNotEmpty == true) {
        final key = SecretKey(base64Decode(stored!));
        _cachedKey = key;
        return key;
      }

      final key = await _algorithm.newSecretKey();
      final bytes = await key.extractBytes();
      await _secureStorage.write(
        key: _keyStorageKey,
        value: base64Encode(bytes),
      );
      _cachedKey = key;
      return key;
    } catch (e, stackTrace) {
      AppLogService.instance.error(
        'Failed to read or generate data protection key from secure storage',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}

const _androidBinaryCipher = MethodChannel('ssh_mobile/binary_data_cipher');
const _androidCipherMaxBytes = 32 * 1024 * 1024;
const _gcmTagBytes = 16;

Future<Uint8List> _encryptBinary(
  ({TransferableTypedData bytes, SecretKey key, RootIsolateToken? androidToken})
  request,
) async {
  final bytes = request.bytes.materialize().asUint8List();
  final token = request.androidToken;
  if (token != null && bytes.length <= _androidCipherMaxBytes) {
    BackgroundIsolateBinaryMessenger.ensureInitialized(token);
    try {
      final sealed = await _androidBinaryCipher
          .invokeMapMethod<String, Uint8List>('seal', {
            'key': _asBytes(await request.key.extractBytes()),
            'bytes': bytes,
          });
      final combined = sealed?['combined'];
      final nonce = sealed?['nonce'];
      if (combined == null ||
          combined.length != bytes.length + _gcmTagBytes ||
          nonce == null ||
          nonce.length != 12) {
        throw StateError('Invalid binary cipher result.');
      }
      return _encodeBinaryEnvelope(
        SecretBox(
          Uint8List.sublistView(combined, 0, bytes.length),
          nonce: nonce,
          mac: Mac(Uint8List.sublistView(combined, bytes.length)),
        ),
      );
    } on MissingPluginException {
      // Some engines do not register the App's Android accelerator.
    }
  }
  final box = await AesGcm.with256bits().encrypt(bytes, secretKey: request.key);
  return _encodeBinaryEnvelope(box);
}

Future<Uint8List> _decryptBinary(
  ({SecretBox box, SecretKey key, RootIsolateToken? androidToken}) request,
) async {
  final box = request.box;
  final token = request.androidToken;
  if (token != null &&
      box.cipherText.length <= _androidCipherMaxBytes &&
      box.nonce.length == 12 &&
      box.mac.bytes.length == _gcmTagBytes) {
    BackgroundIsolateBinaryMessenger.ensureInitialized(token);
    try {
      final plaintext = await _androidBinaryCipher
          .invokeMethod<Uint8List>('open', {
            'key': _asBytes(await request.key.extractBytes()),
            'nonce': _asBytes(box.nonce),
            'bytes': _asBytes(box.cipherText),
            'tag': _asBytes(box.mac.bytes),
          });
      if (plaintext == null || plaintext.length != box.cipherText.length) {
        throw StateError('Invalid binary cipher result.');
      }
      return plaintext;
    } on MissingPluginException {
      // Some engines do not register the App's Android accelerator.
    }
  }
  return _asBytes(
    await AesGcm.with256bits().decrypt(box, secretKey: request.key),
  );
}

Future<Uint8List> _openBinaryEnvelope(
  ({
    TransferableTypedData bytes,
    SecretKey key,
    int? limit,
    RootIsolateToken? androidToken,
  })
  request,
) async {
  final bytes = request.bytes.materialize().asUint8List();
  final box = _decodeBinaryEnvelope(bytes, request.limit);
  if (box == null) return Uint8List(0);
  return _decryptBinary((
    box: box,
    key: request.key,
    androidToken: request.androidToken,
  ));
}

Uint8List _asBytes(List<int> bytes) =>
    bytes is Uint8List ? bytes : Uint8List.fromList(bytes);

Uint8List _encodeBinaryEnvelope(SecretBox box) {
  final payload = {
    'n': base64Encode(box.nonce),
    'm': base64Encode(box.mac.bytes),
    'c': base64Encode(box.cipherText),
  };
  // The fixed JSON keys and Base64 fields are ASCII. An exact-size encoding
  // avoids the UTF-8 encoder's large scratch buffer before each Base64 pass.
  final encoded = base64Encode(ascii.encode(jsonEncode(payload)));
  return ascii.encode('${DataProtectionService.encryptedBytesPrefix}$encoded');
}

SecretBox? _decodeLargeBinaryEnvelope(
  ({TransferableTypedData bytes, int? limit}) request,
) => _decodeBinaryEnvelope(
  request.bytes.materialize().asUint8List(),
  request.limit,
);

SecretBox? _decodeBinaryEnvelope(Uint8List bytes, int? limit) {
  final body = utf8.decode(
    Uint8List.sublistView(
      bytes,
      DataProtectionService.encryptedBytesPrefix.length,
    ),
  );
  if (body == '.') return null;
  final payload =
      jsonDecode(utf8.decode(base64Decode(body))) as Map<String, dynamic>;
  final cipherText = base64Decode(payload['c'] as String);
  _checkPlaintextLength(cipherText.length, limit);
  return SecretBox(
    cipherText,
    nonce: base64Decode(payload['n'] as String),
    mac: Mac(base64Decode(payload['m'] as String)),
  );
}

void _checkPlaintextLength(int length, int? limit) {
  if (limit != null && length > limit) {
    throw const FormatException('Encrypted payload exceeds the size limit.');
  }
}
