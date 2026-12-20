import 'dart:typed_data';

import '../transport/transport_connection.dart';

/// App Scope native runtime 的粗粒度 Command/Event 入口。
///
/// Gateway 只转发已经编码的 Network Protocol V2 frame，不理解 LAN、Relay
/// 或文件业务协议。
/// 它不拥有 native handle；关闭责任仍属于创建它的 [NetworkRuntime]。
abstract interface class NetworkCommandGateway {
  /// Rust helper isolate 发布的原始事件帧。
  Stream<Uint8List> get events;

  /// 向 Rust runtime 提交一个已经编码的 Network Protocol V2 command frame。
  TransportOperationStatus sendCommand(Uint8List command);
}

/// Optional desktop capability of an App-owned command gateway.
abstract interface class NetworkInputSharingGateway {
  /// Requests an exclusive desktop lease bound to the peer's pinned keys.
  NetworkInputLease? createInputLease(String peerId, Uint8List pinnedKeys);
}

/// One desktop adapter lease. Closing it never stops the shared runtime.
abstract interface class NetworkInputLease {
  /// Identifies the native input owner without exposing a runtime pointer.
  int get token;

  /// Poll one volatile ticket containing the peer IPv4 and HTTPS port.
  int lanCandidate(int port);

  /// Acknowledge that pinned HTTPS verified this exact candidate.
  bool lanVerified(int ticket);

  /// Releases only the input owner associated with this lease.
  void close();
}
