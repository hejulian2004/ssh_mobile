import 'dart:async';

import 'package:connection_core/connection_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 上次凭据能力结论的落盘缓存端口。
///
/// 只承载一个布尔结论，不含密钥、密钥别名、认证提示文案或任何私有能力细节；
/// 读不到就当作首启（`null`），由调用方按 fail-closed 处理。存在的唯一理由：
/// 原生 `capability` 往返在低端或繁忙设备上可达 1.5s 以上，而 App 移交前需要
/// `supportsProtection` 这个同步判定立刻有可用值。
abstract interface class CredentialCapabilityCache {
  /// 上一次原生真正回话给出的结论；`null` 表示从未成功查询过。
  Future<bool?> read();

  /// 只在原生真正回话后写入；传输失败或超时不得写入，避免一次抖动把
  /// “不支持”固化到下次启动。
  Future<void> write(bool supported);
}

/// 用 App 现有偏好设置存储承载 [CredentialCapabilityCache]。
///
/// 偏好设置不可用或卡住时按首启处理（读 `null`、写丢弃），启动不被存储拖住。
final class SharedPreferencesCredentialCapabilityCache
    implements CredentialCapabilityCache {
  const SharedPreferencesCredentialCapabilityCache();

  static const _key = 'credential_protection.supports_capability';
  static const _storageTimeout = Duration(seconds: 2);

  @override
  Future<bool?> read() async => (await SharedPreferences.getInstance().timeout(
    _storageTimeout,
  )).getBool(_key);

  @override
  Future<void> write(bool supported) async {
    final prefs = await SharedPreferences.getInstance().timeout(
      _storageTimeout,
    );
    await prefs.setBool(_key, supported);
  }
}

/// App 的原生认证加密适配器；密钥、提示框和取消归当前 Android Activity。
/// 这里只传递一次操作的数据，不缓存解密凭据，也不创建第二个安全存储。
final class AndroidCredentialCrypto implements CredentialCryptoPort {
  AndroidCredentialCrypto({
    MethodChannel? channel,
    CredentialCapabilityCache? capabilityCache,
  }) : _channel =
           channel ?? const MethodChannel('ssh_mobile/credential_protection'),
       _capabilityCache =
           capabilityCache ??
           const SharedPreferencesCredentialCapabilityCache();

  final MethodChannel _channel;
  final CredentialCapabilityCache _capabilityCache;
  Future<void>? _initialization;
  Future<void>? _capabilitySeed;
  bool _supported = false;

  /// 原生是否已真正回话；定值后任何缓存播种都不得回退覆盖它。
  bool _capabilityAuthoritative = false;
  static int _sequence = 0;
  static const _maxBytes = 512 * 1024;

  /// 初始化只查询平台能力；录入状态与锁定状态由原生每次操作动态核验。
  ///
  /// 这是权威结论，但耗时是一次原生往返，因此调用方在移交前只 await
  /// [seedCapabilityFromCache]，让本 Future 在后台收敛并回写缓存。
  Future<void> initialize() => _initialization ??= _initialize();

  /// 用上次的落盘结论播种 [supportsProtection]：一次偏好设置读取，毫秒级。
  ///
  /// 首屏期间的同步判定由此拿到上次已知值，而不是等到原生探测定值；本次启动
  /// 的权威结论仍由 [initialize] 覆盖。缓存缺失或读取失败时保持 `false`。
  Future<void> seedCapabilityFromCache() =>
      _capabilitySeed ??= _seedCapabilityFromCache();

  Future<void> _seedCapabilityFromCache() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    bool? cached;
    try {
      cached = await _capabilityCache.read();
    } catch (_) {
      // 存储不可用等同首启：保持不支持，凭据操作路径依旧 fail-closed。
      return;
    }
    if (!_capabilityAuthoritative && cached != null) _supported = cached;
  }

  Future<void> _initialize() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    var settled = false;
    Object? response;
    try {
      response = await _channel
          .invokeMethod<Object?>('capability')
          .timeout(const Duration(seconds: 2));
      settled = true;
    } on PlatformException {
      _supported = false;
    } on MissingPluginException {
      _supported = false;
    } on TimeoutException {
      _supported = false;
    }
    _capabilityAuthoritative = true;
    if (!settled) {
      // 传输失败只在本次进程内降级；缓存保留上次结论，下次启动继续复校。
      return;
    }
    _supported = response == true;
    try {
      await _capabilityCache.write(_supported);
    } catch (_) {
      /* 回写失败不影响本次权威结论与凭据操作路径。 */
    }
  }

  @override
  bool get supportsProtection => _supported;

  @override
  Future<CredentialCiphertext> seal({
    required String connectionId,
    required String revision,
    required Uint8List plaintext,
  }) async {
    if (plaintext.length > _maxBytes) throw _corrupt;
    final raw = await _invoke('seal', {
      'connectionId': connectionId,
      'revision': revision,
      'plaintext': plaintext,
    });
    if (raw is! Map) throw _corrupt;
    final iv = raw['iv'];
    final ciphertext = raw['ciphertext'];
    if (iv is! Uint8List ||
        iv.length != 12 ||
        ciphertext is! Uint8List ||
        ciphertext.length != plaintext.length + 16) {
      throw _corrupt;
    }
    return CredentialCiphertext(iv: iv, ciphertext: ciphertext);
  }

  @override
  Future<Uint8List> open({
    required String connectionId,
    required String revision,
    required CredentialCiphertext ciphertext,
  }) async {
    if (ciphertext.iv.length != 12 ||
        ciphertext.ciphertext.length < 16 ||
        ciphertext.ciphertext.length > _maxBytes + 16) {
      throw _corrupt;
    }
    final raw = await _invoke('open', {
      'connectionId': connectionId,
      'revision': revision,
      'iv': ciphertext.iv,
      'ciphertext': ciphertext.ciphertext,
    });
    if (raw is! Uint8List || raw.length != ciphertext.ciphertext.length - 16) {
      throw _corrupt;
    }
    return raw;
  }

  @override
  Future<void> removeKey({
    required String connectionId,
    required String revision,
  }) async {
    final removed = await _invoke('removeKey', {
      'connectionId': connectionId,
      'revision': revision,
    });
    if (removed != true) {
      throw const CredentialProtectionException(
        CredentialProtectionError.authenticationFailed,
      );
    }
  }

  Future<Object?> _invoke(String method, Map<String, Object?> arguments) async {
    if (!_supported) {
      throw const CredentialProtectionException(
        CredentialProtectionError.unsupported,
      );
    }
    try {
      return await _channel.invokeMethod<Object?>(method, {
        ...arguments,
        'operationId':
            '${DateTime.now().microsecondsSinceEpoch}-${_sequence++}',
      });
    } on MissingPluginException {
      throw const CredentialProtectionException(
        CredentialProtectionError.unsupported,
      );
    } on PlatformException catch (error) {
      throw CredentialProtectionException(switch (error.code) {
        'CREDENTIAL_CANCELLED' => CredentialProtectionError.cancelled,
        'CREDENTIAL_UNAVAILABLE' => CredentialProtectionError.unsupported,
        'CREDENTIAL_INVALIDATED' ||
        'CREDENTIAL_MISSING' => CredentialProtectionError.keyInvalidated,
        'CREDENTIAL_BUSY' => CredentialProtectionError.locked,
        'CREDENTIAL_INVALID_ARGUMENT' => CredentialProtectionError.corrupt,
        _ => CredentialProtectionError.authenticationFailed,
      });
    }
  }

  static const _corrupt = CredentialProtectionException(
    CredentialProtectionError.corrupt,
  );
}
