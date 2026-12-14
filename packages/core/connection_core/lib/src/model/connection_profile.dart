import 'connection_enums.dart';

/// 校验并返回可用于数据库与安全存储绑定的规范 Connection ID。
///
/// ID 不做静默 trim：不同结构记录不能在安全存储层被折叠为同一个目标。
String requireCanonicalConnectionId(String connectionId) {
  if (connectionId.isEmpty || connectionId != connectionId.trim()) {
    throw ArgumentError.value(
      connectionId,
      'connectionId',
      'must be non-empty and have no leading or trailing whitespace',
    );
  }
  return connectionId;
}

/// Sparse edits for one copy operation. Null fields retain the source value.
/// Credential edits apply only to runtime configs and are never serialized.
final class ConnectionEdits {
  int? port;
  String? username;
  String? password;
  String? privateKey;
  AuthMethod? authMethod;
  int? terminalWidth;
  int? terminalHeight;
  bool? keepAlive;
  int? keepAliveInterval;
  TerminalLaunchMode? launchMode;
  ServerPlatform? serverPlatform;
  int? tmuxAutoDeleteSeconds;
  String? hostKeyFingerprint;
  String? hostKeyAlgorithm;
  DateTime? hostKeyTrustedAt;
  String? jumpHost;
  int? jumpPort;
  String? jumpUsername;
  String? group;
  SshOutboundNetworkMode? outboundNetworkMode;
  String? outboundInterfaceName;
}

/// 不含密码和私钥的 Connection 结构模型。
///
/// 它是 Connection 数据库和跨模块契约的基础类型。字段保持可变是为了兼容
/// 当前应用在 Host Key 信任后就地更新对象的行为；持久化仍由 Repository
/// 负责，不应把这个对象当作数据库句柄或全局状态。
class ConnectionProfile {
  String id;
  String name;
  String host;
  int port;
  String username;
  AuthMethod authMethod;
  int terminalWidth;
  int terminalHeight;
  bool keepAlive;
  int keepAliveInterval;
  TerminalLaunchMode launchMode;
  ServerPlatform serverPlatform;
  int tmuxAutoDeleteSeconds;
  DateTime createdAt;
  DateTime updatedAt;
  String? hostKeyFingerprint;
  String? hostKeyAlgorithm;
  DateTime? hostKeyTrustedAt;
  String? jumpHost;
  int? jumpPort;
  String? jumpUsername;
  String? group;
  SshOutboundNetworkMode outboundNetworkMode;
  String? outboundInterfaceName;

  /// 创建一个只包含非敏感连接结构的模型。
  ConnectionProfile({
    required String id,
    required this.name,
    required this.host,
    required this.username,
  }) : id = requireCanonicalConnectionId(id),
       port = 22,
       authMethod = AuthMethod.password,
       terminalWidth = 80,
       terminalHeight = 24,
       keepAlive = true,
       keepAliveInterval = 3,
       launchMode = TerminalLaunchMode.ssh,
       serverPlatform = ServerPlatform.linux,
       tmuxAutoDeleteSeconds = 600,
       createdAt = DateTime.now(),
       updatedAt = DateTime.now(),
       outboundNetworkMode = SshOutboundNetworkMode.followGlobal;

  /// 将非敏感字段编码为稳定结构；刻意不包含凭据字段。
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'host': host,
      'port': port,
      'username': username,
      'authMethod': authMethod.name,
      'terminalWidth': terminalWidth,
      'terminalHeight': terminalHeight,
      'keepAlive': keepAlive,
      'keepAliveInterval': keepAliveInterval,
      'launchMode': launchMode.name,
      'serverPlatform': serverPlatform.name,
      'tmuxAutoDeleteSeconds': tmuxAutoDeleteSeconds,
      'hostKeyFingerprint': hostKeyFingerprint,
      'hostKeyAlgorithm': hostKeyAlgorithm,
      'hostKeyTrustedAt': hostKeyTrustedAt?.toIso8601String(),
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'jumpHost': jumpHost,
      'jumpPort': jumpPort,
      'jumpUsername': jumpUsername,
      'group': group,
      'outboundNetworkMode': outboundNetworkMode.name,
      'outboundInterfaceName': outboundInterfaceName,
    };
  }

  /// 从非敏感 JSON 恢复配置；未知枚举和缺失字段使用安全默认值。
  factory ConnectionProfile.fromJson(Map<String, dynamic> json) {
    final serverPlatform = ServerPlatform.fromName(
      json['serverPlatform'] as String? ?? json['platform'] as String?,
    );
    final launchMode = TerminalLaunchMode.fromName(
      json['launchMode'] as String?,
    );
    return ConnectionProfile(
        id: json['id'] as String,
        name: json['name'] as String,
        host: json['host'] as String,
        username: json['username'] as String,
      )
      ..port = (json['port'] as num?)?.toInt() ?? 22
      ..authMethod = AuthMethod.fromName(json['authMethod'] as String?)
      ..terminalWidth = (json['terminalWidth'] as num?)?.toInt() ?? 80
      ..terminalHeight = (json['terminalHeight'] as num?)?.toInt() ?? 24
      ..keepAlive = json['keepAlive'] as bool? ?? true
      ..keepAliveInterval = (json['keepAliveInterval'] as num?)?.toInt() ?? 3
      ..launchMode = _supportedMode(serverPlatform, launchMode)
      ..serverPlatform = serverPlatform
      ..tmuxAutoDeleteSeconds =
          (json['tmuxAutoDeleteSeconds'] as num?)?.toInt() ?? 600
      ..hostKeyFingerprint = json['hostKeyFingerprint'] as String?
      ..hostKeyAlgorithm = json['hostKeyAlgorithm'] as String?
      ..hostKeyTrustedAt = DateTime.tryParse(
        json['hostKeyTrustedAt'] as String? ?? '',
      )
      ..createdAt =
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now()
      ..updatedAt =
          DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now()
      ..jumpHost = json['jumpHost'] as String?
      ..jumpPort = (json['jumpPort'] as num?)?.toInt()
      ..jumpUsername = json['jumpUsername'] as String?
      ..group = json['group'] as String?
      ..outboundNetworkMode = SshOutboundNetworkMode.fromName(
        json['outboundNetworkMode'] as String?,
      )
      ..outboundInterfaceName = json['outboundInterfaceName'] as String?;
  }

  /// 按当前应用的兼容规则创建结构副本，并在端点变化时清除 Host Key。
  ConnectionProfile copyWith({
    String? id,
    String? name,
    String? host,
    void Function(ConnectionEdits changes)? edit,
  }) {
    final changes = ConnectionEdits();
    edit?.call(changes);
    return _copyProfile(id, name, host, changes);
  }

  /// Normalize launch mode and clear trust on endpoint changes for both model types.
  ConnectionProfile _copyProfile(
    String? id,
    String? name,
    String? host,
    ConnectionEdits changes,
  ) {
    final nextPlatform = changes.serverPlatform ?? serverPlatform;
    final nextLaunchMode = changes.launchMode ?? launchMode;
    final nextHost = host ?? this.host;
    final nextPort = changes.port ?? port;
    final result =
        ConnectionProfile(
            id: id ?? this.id,
            name: name ?? this.name,
            host: nextHost,
            username: changes.username ?? username,
          )
          ..port = nextPort
          ..authMethod = changes.authMethod ?? authMethod
          ..terminalWidth = changes.terminalWidth ?? terminalWidth
          ..terminalHeight = changes.terminalHeight ?? terminalHeight
          ..keepAlive = changes.keepAlive ?? keepAlive
          ..keepAliveInterval = changes.keepAliveInterval ?? keepAliveInterval
          ..launchMode = _supportedMode(nextPlatform, nextLaunchMode)
          ..serverPlatform = nextPlatform
          ..tmuxAutoDeleteSeconds =
              changes.tmuxAutoDeleteSeconds ?? tmuxAutoDeleteSeconds
          ..createdAt = createdAt
          ..updatedAt = DateTime.now();
    _copyTrust(result, changes);
    _copyRoute(result, changes);
    return result;
  }

  /// Windows servers do not support the tmux launch path.
  static TerminalLaunchMode _supportedMode(
    ServerPlatform platform,
    TerminalLaunchMode mode,
  ) => platform == ServerPlatform.windows && mode == TerminalLaunchMode.tmux
      ? TerminalLaunchMode.ssh
      : mode;

  /// Never transfer a remembered host key to a different SSH endpoint.
  void _copyTrust(ConnectionProfile target, ConnectionEdits changes) {
    final endpointUnchanged = target.host == host && target.port == port;
    target
      ..hostKeyFingerprint =
          changes.hostKeyFingerprint ??
          (endpointUnchanged ? hostKeyFingerprint : null)
      ..hostKeyAlgorithm =
          changes.hostKeyAlgorithm ??
          (endpointUnchanged ? hostKeyAlgorithm : null)
      ..hostKeyTrustedAt =
          changes.hostKeyTrustedAt ??
          (endpointUnchanged ? hostKeyTrustedAt : null);
  }

  /// Keep jump host and network binding independent of terminal changes.
  void _copyRoute(ConnectionProfile target, ConnectionEdits changes) {
    target
      ..jumpHost = changes.jumpHost ?? jumpHost
      ..jumpPort = changes.jumpPort ?? jumpPort
      ..jumpUsername = changes.jumpUsername ?? jumpUsername
      ..group = changes.group ?? group
      ..outboundNetworkMode = changes.outboundNetworkMode ?? outboundNetworkMode
      ..outboundInterfaceName =
          changes.outboundInterfaceName ?? outboundInterfaceName;
  }
}

/// 兼容当前应用调用面的运行时连接配置。
///
/// 密码和私钥只存在于内存中的短生命周期对象；[toJson]、Drift 映射和
/// ConnectionTarget 都会排除它们。后续 Feature 迁移完成后，调用方应优先
/// 使用 [ConnectionProfile] 与 [CredentialRepository] 的组合。
class ConnectionConfig extends ConnectionProfile {
  String? password;
  String? privateKey;

  /// 创建带有可选运行时凭据的连接配置。
  ConnectionConfig({
    required super.id,
    required super.name,
    required super.host,
    required super.username,
  });

  /// 从非敏感 JSON 恢复配置；凭据字段始终保持为空。
  factory ConnectionConfig.fromJson(Map<String, dynamic> json) {
    return ConnectionConfig.fromProfile(ConnectionProfile.fromJson(json));
  }

  /// Copy only non-sensitive fields from a persisted profile.
  factory ConnectionConfig.fromProfile(ConnectionProfile profile) {
    return ConnectionConfig(
        id: profile.id,
        name: profile.name,
        host: profile.host,
        username: profile.username,
      )
      ..port = profile.port
      ..authMethod = profile.authMethod
      ..terminalWidth = profile.terminalWidth
      ..terminalHeight = profile.terminalHeight
      ..keepAlive = profile.keepAlive
      ..keepAliveInterval = profile.keepAliveInterval
      ..launchMode = profile.launchMode
      ..serverPlatform = profile.serverPlatform
      ..tmuxAutoDeleteSeconds = profile.tmuxAutoDeleteSeconds
      ..createdAt = profile.createdAt
      ..updatedAt = profile.updatedAt
      ..hostKeyFingerprint = profile.hostKeyFingerprint
      ..hostKeyAlgorithm = profile.hostKeyAlgorithm
      ..hostKeyTrustedAt = profile.hostKeyTrustedAt
      ..jumpHost = profile.jumpHost
      ..jumpPort = profile.jumpPort
      ..jumpUsername = profile.jumpUsername
      ..group = profile.group
      ..outboundNetworkMode = profile.outboundNetworkMode
      ..outboundInterfaceName = profile.outboundInterfaceName;
  }

  /// 创建兼容旧调用面的配置副本，同时保留原有凭据回退语义。
  @override
  ConnectionConfig copyWith({
    String? id,
    String? name,
    String? host,
    void Function(ConnectionEdits changes)? edit,
  }) {
    final changes = ConnectionEdits();
    edit?.call(changes);
    return ConnectionConfig.fromProfile(_copyProfile(id, name, host, changes))
      ..password = changes.password ?? password
      ..privateKey = changes.privateKey ?? privateKey;
  }
}
