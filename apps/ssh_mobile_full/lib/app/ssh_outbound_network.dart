// Client support for SSH outbound network.
import 'dart:async';
import 'dart:io';

import 'package:app_core/app_core.dart' show OperationCancellation;
import 'package:connection_core/connection_core.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:ssh_core/ssh_core.dart';

import '../services/ssh/ssh_connection_attempt.dart';

/// 本机可用的物理网卡信息。
final class OutboundNetworkInterface {
  const OutboundNetworkInterface({
    required this.name,
    required this.type,
    required this.addresses,
  });

  factory OutboundNetworkInterface.fromPlatform(Map<Object?, Object?> raw) {
    final name = raw['name'] as String? ?? '';
    final type = raw['type'] as String? ?? 'other';
    final rawAddrs = raw['addresses'] as List<Object?>? ?? const [];
    return OutboundNetworkInterface(
      name: name,
      type: type,
      addresses: [
        for (final item in rawAddrs)
          if (item is String && item.isNotEmpty) item,
      ],
    );
  }

  final String name;
  final String type;
  final List<String> addresses;

  /// Present the physical interface name for selection.
  String displayLabel({required bool isEnglish}) {
    final typeLabel = switch (type) {
      'wifi' => 'Wi-Fi',
      'wired' => isEnglish ? 'Ethernet' : '有线网络',
      'cellular' => isEnglish ? 'Cellular' : '蜂窝网络',
      _ => isEnglish ? 'Interface' : '网卡',
    };
    final addr = addresses.isNotEmpty ? ' · ${addresses.first}' : '';
    return '$name ($typeLabel$addr)';
  }
}

/// 生效后的单次 SSH 出站网络策略。
final class ResolvedOutboundPolicy {
  const ResolvedOutboundPolicy({required this.mode, this.interfaceName});

  final SshOutboundNetworkMode mode;
  final String? interfaceName;
}

/// Full App 持有的 SSH 出站网络直连与指定网卡服务。
///
/// macOS 走原生 `Network.framework` (`NWConnection`) 绕过 `utun*` 代理路由表；
/// Windows/Linux 通过 `Socket.connect(sourceAddress: ...)` 绑定物理网卡。
final class SshOutboundNetworkService {
  SshOutboundNetworkService({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel = methodChannel ?? defaultMethodChannel,
       _eventChannel = eventChannel ?? defaultEventChannel;

  static const defaultMethodChannel = MethodChannel(
    'ssh_mobile/macos_direct_socket',
  );
  static const defaultEventChannel = EventChannel(
    'ssh_mobile/macos_direct_socket_events',
  );

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  final Map<String, _MacosDirectSshStream> _activeStreams = {};
  StreamSubscription<Object?>? _eventSubscription;

  /// Check whether desktop route selection is available.
  static bool get isDesktopSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  /// Select the native macOS socket implementation.
  static bool get isMacOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  /// Identify virtual adapters excluded from physical route choices.
  static bool isVirtualInterfaceName(String name) {
    final lower = name.toLowerCase();
    const prefixes = [
      'lo',
      'utun',
      'tun',
      'tap',
      'wg',
      'ppp',
      'awdl',
      'llw',
      'bridge',
      'anpi',
      'ap',
      'gif',
      'stf',
      'docker',
      'veth',
      'br-',
      'virbr',
      'vmnet',
      'tailscale',
      'zt',
    ];
    return prefixes.any(lower.startsWith);
  }

  /// 合并连接级覆盖与全局设置，得到最终生效策略。
  static ResolvedOutboundPolicy resolvePolicy({
    required ConnectionConfig config,
    required SshOutboundNetworkMode globalMode,
    String? globalInterfaceName,
  }) {
    final effectiveMode =
        config.outboundNetworkMode == SshOutboundNetworkMode.followGlobal
        ? (globalMode == SshOutboundNetworkMode.followGlobal
              ? SshOutboundNetworkMode.system
              : globalMode)
        : config.outboundNetworkMode;
    final rawIface =
        config.outboundNetworkMode == SshOutboundNetworkMode.followGlobal
        ? globalInterfaceName
        : config.outboundInterfaceName;
    final trimmed = rawIface?.trim();
    return ResolvedOutboundPolicy(
      mode: effectiveMode,
      interfaceName: (trimmed == null || trimmed.isEmpty) ? null : trimmed,
    );
  }

  /// 枚举当前活跃的物理网卡。
  Future<List<OutboundNetworkInterface>> listPhysicalInterfaces() async {
    if (!isDesktopSupported) return const [];
    if (isMacOS) {
      try {
        final raw = await _methodChannel.invokeListMethod<Object?>(
          'listInterfaces',
        );
        if (raw != null) {
          return [
            for (final item in raw)
              if (item is Map<Object?, Object?>)
                OutboundNetworkInterface.fromPlatform(item),
          ].where((e) => e.name.isNotEmpty).toList();
        }
      } on PlatformException {
        // 回退到 Dart NetworkInterface.list。
      } on MissingPluginException {
        // 测试或无原生桥接时回退。
      }
    }
    return _listDartPhysicalInterfaces();
  }

  /// 按策略建立 TCP [SSHSocket]。
  Future<SSHSocket> connectSocket(
    ConnectionConfig config, {
    required Duration timeout,
    required SshOutboundNetworkMode globalMode,
    String? globalInterfaceName,
  }) async {
    final policy = resolvePolicy(
      config: config,
      globalMode: globalMode,
      globalInterfaceName: globalInterfaceName,
    );
    if (policy.mode == SshOutboundNetworkMode.system || !isDesktopSupported) {
      if (OperationCancellation.current != null) {
        return _dialTcp(config, timeout);
      }
      return SSHSocket.connect(config.host, config.port, timeout: timeout);
    }
    if (isMacOS) {
      return _connectMacosDirect(config, policy: policy, timeout: timeout);
    }
    return _connectBoundDartSocket(config, policy: policy, timeout: timeout);
  }

  /// Open an interface-bound socket through the native bridge.
  Future<SSHSocket> _connectMacosDirect(
    ConnectionConfig config, {
    required ResolvedOutboundPolicy policy,
    required Duration timeout,
  }) async {
    _ensureEventListening();
    final socketId = await _methodChannel
        .invokeMethod<String>('open', <String, Object?>{
          'host': config.host,
          'port': config.port,
          'mode': policy.mode.name,
          'interfaceName': policy.interfaceName,
          'timeoutMs': timeout.inMilliseconds,
        });
    if (socketId == null || socketId.isEmpty) {
      throw const SocketException('macOS direct socket open returned empty id');
    }
    final stream = _MacosDirectSshStream(
      id: socketId,
      methodChannel: _methodChannel,
      onRemoved: () => _activeStreams.remove(socketId),
    );
    _activeStreams[socketId] = stream;
    return SshNativeSocket(stream: stream);
  }

  /// Bind the Dart socket to the selected source address.
  Future<SSHSocket> _connectBoundDartSocket(
    ConnectionConfig config, {
    required ResolvedOutboundPolicy policy,
    required Duration timeout,
  }) async {
    final interfaces = await NetworkInterface.list(
      includeLinkLocal: false,
      includeLoopback: false,
      type: InternetAddressType.any,
    );
    final candidates = interfaces
        .where((iface) => !isVirtualInterfaceName(iface.name))
        .toList();
    NetworkInterface? chosen;
    if (policy.mode == SshOutboundNetworkMode.specificInterface) {
      for (final iface in candidates) {
        if (iface.name == policy.interfaceName) {
          chosen = iface;
          break;
        }
      }
      if (chosen == null) {
        throw SocketException(
          'Selected network interface "${policy.interfaceName ?? ''}" is unavailable',
        );
      }
    } else if (candidates.isNotEmpty) {
      chosen = candidates.first;
    }
    if (chosen == null || chosen.addresses.isEmpty) {
      throw const SocketException('No active physical network interface found');
    }
    final sourceAddress = chosen.addresses.firstWhere(
      (addr) => addr.type == InternetAddressType.IPv4,
      orElse: () => chosen!.addresses.first,
    );
    if (OperationCancellation.current != null) {
      return _dialTcp(config, timeout, sourceAddress);
    }
    final socket = await Socket.connect(
      config.host,
      config.port,
      sourceAddress: sourceAddress,
      timeout: timeout,
    );
    return PendingSshSocket(socket);
  }

  /// 连接建立前由任务取消 TCP 拨号，建立后由 SSH 工厂接管套接字。
  Future<SSHSocket> _dialTcp(
    ConnectionConfig config,
    Duration timeout, [
    InternetAddress? sourceAddress,
  ]) async {
    final attempt = OperationCancellation.current;
    if (attempt?.isCancelled == true) throw const SocketException('Cancelled');
    return PendingSshSocket.connect(
      (host: config.host, port: config.port),
      timeout,
      attempt!.onCancel,
      sourceAddress: sourceAddress,
    );
  }

  /// Enumerate physical adapters usable as source addresses.
  Future<List<OutboundNetworkInterface>> _listDartPhysicalInterfaces() async {
    final interfaces = await NetworkInterface.list(
      includeLinkLocal: false,
      includeLoopback: false,
      type: InternetAddressType.any,
    );
    final result = <OutboundNetworkInterface>[];
    for (final iface in interfaces) {
      if (isVirtualInterfaceName(iface.name)) continue;
      result.add(
        OutboundNetworkInterface(
          name: iface.name,
          type: 'other',
          addresses: [for (final addr in iface.addresses) addr.address],
        ),
      );
    }
    result.sort((a, b) => a.name.compareTo(b.name));
    return result;
  }

  /// Share a single native event subscription across sockets.
  void _ensureEventListening() {
    if (_eventSubscription != null) return;
    _eventSubscription = _eventChannel.receiveBroadcastStream().listen(
      _onNativeEvent,
      onError: (_) {},
    );
  }

  /// Dispatch native events only to the matching socket.
  void _onNativeEvent(Object? raw) {
    if (raw is! Map<Object?, Object?>) return;
    final id = raw['id'];
    final event = raw['event'];
    if (id is! String || event is! String) return;
    final stream = _activeStreams[id];
    if (stream == null) return;
    switch (event) {
      case 'data':
        final bytes = raw['bytes'];
        if (bytes is Uint8List) {
          stream.deliverData(bytes);
        }
      case 'closed':
        _activeStreams.remove(id);
        stream.deliverClosed();
      case 'error':
        _activeStreams.remove(id);
        final code = raw['code'] as String? ?? 'IO_ERROR';
        stream.deliverError(SocketException('Direct socket error: $code'));
    }
  }

  /// Release owned resources when the owner is removed.
  Future<void> dispose() async {
    await _eventSubscription?.cancel();
    _eventSubscription = null;
    final streams = List<_MacosDirectSshStream>.from(_activeStreams.values);
    _activeStreams.clear();
    for (final stream in streams) {
      stream.destroy();
    }
  }
}

final class _MacosDirectSshStream implements SshNativeStream {
  _MacosDirectSshStream({
    required this.id,
    required this.methodChannel,
    required this.onRemoved,
  });

  final String id;
  final MethodChannel methodChannel;
  final VoidCallback onRemoved;
  final StreamController<Uint8List> _incoming = StreamController<Uint8List>();
  final Completer<void> _done = Completer<void>();
  bool _closed = false;

  /// Expose received bytes to the SSH transport.
  @override
  Stream<Uint8List> get incoming => _incoming.stream;

  /// Complete when the socket closes.
  @override
  Future<void> get done => _done.future;

  /// Forward outgoing SSH bytes to the native socket.
  @override
  Future<void> send(Uint8List data) async {
    if (_closed) throw const SocketException('Socket is closed');
    await methodChannel.invokeMethod<void>('send', <String, Object?>{
      'id': id,
      'bytes': data,
    });
  }

  /// Request an orderly transport shutdown.
  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    onRemoved();
    try {
      await methodChannel.invokeMethod<void>('close', id);
    } on PlatformException {
      // 关闭失败不阻断清理。
    } on MissingPluginException {
      // 宿主退出。
    }
    deliverClosed();
  }

  /// Abort the socket and release its native resources.
  @override
  void destroy() {
    if (_closed) return;
    _closed = true;
    onRemoved();
    unawaited(
      methodChannel
          .invokeMethod<void>('destroy', id)
          .then<void>((_) {}, onError: (_, _) {}),
    );
    deliverClosed();
  }

  /// Forward received bytes to the socket consumer.
  void deliverData(Uint8List bytes) {
    if (!_incoming.isClosed) _incoming.add(bytes);
  }

  /// Notify the consumer of a remote close.
  void deliverClosed() {
    if (!_incoming.isClosed) unawaited(_incoming.close());
    if (!_done.isCompleted) _done.complete();
  }

  /// Forward the native transport failure to the stream.
  void deliverError(Object error) {
    if (!_incoming.isClosed) {
      _incoming.addError(error);
      unawaited(_incoming.close());
    }
    if (!_done.isCompleted) _done.completeError(error);
  }
}
