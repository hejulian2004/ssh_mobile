// Client support for macOS finder service.
import 'package:connection_core/connection_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 无法在访达中显示服务器时的首版限制原因。
enum MacosFinderIneligibility { jumpHost, unsupportedAuth, missingHostKey }

/// 已在 macOS 访达中注册的只读 SFTP 目录授权元数据。
final class MacosFinderLocation {
  const MacosFinderLocation({
    required this.domainId,
    required this.serverId,
    required this.displayName,
    required this.rootPath,
  });

  factory MacosFinderLocation.fromPlatform(Map<Object?, Object?> raw) {
    final domainId = raw['domainId'];
    final serverId = raw['serverId'];
    final displayName = raw['displayName'];
    final rootPath = raw['rootPath'];
    if (domainId is! String ||
        domainId.isEmpty ||
        serverId is! String ||
        serverId.isEmpty ||
        displayName is! String ||
        rootPath is! String ||
        rootPath.isEmpty) {
      throw PlatformException(code: 'INVALID_RESPONSE');
    }
    return MacosFinderLocation(
      domainId: domainId,
      serverId: serverId,
      displayName: displayName,
      rootPath: rootPath,
    );
  }

  final String domainId;
  final String serverId;
  final String displayName;
  final String rootPath;
}

/// 向原生 File Provider 桥接提交的新增授权请求。
final class MacosFinderEnableRequest {
  const MacosFinderEnableRequest({
    required this.config,
    required this.rootPath,
    this.password,
    this.privateKey,
  });

  final ConnectionConfig config;
  final String rootPath;
  final String? password;
  final String? privateKey;
}

/// Full App 持有的 macOS 访达 SFTP 入口桥接服务。
final class MacosFinderService {
  const MacosFinderService({MethodChannel? channel})
    : _channel = channel ?? defaultChannel;

  static const defaultChannel = MethodChannel('ssh_mobile/macos_finder');

  final MethodChannel _channel;

  /// Check whether the host supports Finder integration.
  static bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  /// 检查连接是否满足访达首版直连只读 SFTP 要求。
  static MacosFinderIneligibility? checkEligibility(ConnectionConfig config) {
    if (config.jumpHost != null && config.jumpHost!.trim().isNotEmpty) {
      return MacosFinderIneligibility.jumpHost;
    }
    if (config.authMethod != AuthMethod.password &&
        config.authMethod != AuthMethod.privateKey) {
      return MacosFinderIneligibility.unsupportedAuth;
    }
    final fingerprint = config.hostKeyFingerprint?.trim() ?? '';
    if (fingerprint.isEmpty) {
      return MacosFinderIneligibility.missingHostKey;
    }
    return null;
  }

  /// 校验用户输入的远程根目录路径。
  static bool isValidRootPath(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        !trimmed.startsWith('/') ||
        trimmed.contains('\x00')) {
      return false;
    }
    final segments = trimmed.split('/').where((part) => part.isNotEmpty);
    return !segments.any((part) => part == '.' || part == '..');
  }

  /// Read the current read-only Finder registrations.
  Future<List<MacosFinderLocation>> listLocations() async {
    final raw = await _channel.invokeListMethod<Object?>('listLocations');
    if (raw == null) return const [];
    return [
      for (final item in raw)
        if (item is Map<Object?, Object?>)
          MacosFinderLocation.fromPlatform(item),
    ];
  }

  /// Look up a registration by stable server ID.
  Future<MacosFinderLocation?> locationForServer(String serverId) async {
    final all = await listLocations();
    for (final item in all) {
      if (item.serverId == serverId) return item;
    }
    return null;
  }

  /// Register the approved read-only server location with Finder.
  Future<MacosFinderLocation> enable(MacosFinderEnableRequest request) async {
    final config = request.config;
    final authMethod = config.authMethod == AuthMethod.password
        ? 'password'
        : 'ed25519';
    final raw = await _channel
        .invokeMapMethod<Object?, Object?>('addLocation', <String, Object?>{
          'serverId': config.id,
          'displayName': config.name.isEmpty ? config.host : config.name,
          'host': config.host,
          'port': config.port,
          'username': config.username,
          'authMethod': authMethod,
          'rootPath': request.rootPath.trim(),
          'hostKeyAlgorithm': config.hostKeyAlgorithm ?? 'ssh-ed25519',
          'hostKeyFingerprint': config.hostKeyFingerprint ?? '',
          'password': request.password,
          'privateKey': request.privateKey,
        });
    if (raw == null) {
      throw PlatformException(code: 'UNAVAILABLE');
    }
    return MacosFinderLocation.fromPlatform(raw);
  }

  /// Reveal the registered location in Finder.
  Future<bool> openInFinder(String serverId) async {
    final ok = await _channel.invokeMethod<bool>('openInFinder', serverId);
    return ok == true;
  }

  /// Ask Finder to reload the registered directory.
  Future<bool> refresh(String serverId) async {
    final ok = await _channel.invokeMethod<bool>('refreshLocation', serverId);
    return ok == true;
  }

  /// Revoke the selected Finder registration.
  Future<bool> remove(String serverId) async {
    final ok = await _channel.invokeMethod<bool>('removeLocation', serverId);
    return ok == true;
  }

  /// 在连接删除或身份变更时撤销该服务器的访达授权；非 macOS 或插件不可用时静默跳过。
  Future<void> revokeServerQuietly(String serverId) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<bool>('revokeServer', serverId);
    } on PlatformException {
      // 撤销失败不阻断连接清理流程。
    } on MissingPluginException {
      // 测试或非 macOS 宿主无原生桥接。
    }
  }
}
