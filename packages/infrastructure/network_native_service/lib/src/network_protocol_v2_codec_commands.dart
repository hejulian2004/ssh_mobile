// Network Protocol V2 命令载荷与信封编码器 part。

part of 'network_protocol_v2_codec.dart';

/// 独占 Network V2 命令载荷与信封编码，不参与事件解释。
final class _NetworkCommandEncoder {
  const _NetworkCommandEncoder();

  /// 编码运行时初始化命令（tag 13）。
  Uint8List configureRuntime({
    required String commandId,
    required NetworkRuntimeConfig config,
  }) {
    final payload = _ProtoWriter()
      ..string(1, config.deviceId)
      ..bytesField(2, config.identityPrivateKey)
      ..bytesField(3, config.e2ePrivateKey)
      ..string(4, config.listenAddress)
      ..string(5, config.receiveDirectory);
    return _command(commandId, 13, payload.takeBytes());
  }

  /// 编码对端新增或替换命令（tag 28），固定启用必填 E2EE 策略。
  Uint8List upsertPeer({required String commandId, required PeerConfig peer}) {
    final config = _ProtoWriter()
      ..string(1, peer.peerId)
      ..string(2, peer.endpointAddress)
      ..bytesField(3, peer.identityPublicKey)
      ..bytesField(4, peer.e2ePublicKey)
      // SdkPeerConfig exposes only the required application E2EE contract;
      // E2EE_POLICY_REQUIRED is the zero-valued wire enum.
      ..varint(5, 0)
      ..varint(6, peer.allowDirect ? 1 : 0)
      ..varint(7, peer.allowRelay ? 1 : 0);
    final payload = _ProtoWriter()..message(1, config.takeBytes());
    return _command(commandId, 28, payload.takeBytes());
  }

  /// 编码删除对端配置命令（tag 29）。
  Uint8List removePeer({required String commandId, required String peerId}) =>
      _command(commandId, 29, (_ProtoWriter()..string(1, peerId)).takeBytes());

  /// 编码对端连接命令（tag 10），写入通信类别 wire 值。
  Uint8List connectPeer({
    required String commandId,
    required String peerId,
    required CommunicationClass communicationClass,
  }) {
    final payload = _ProtoWriter()
      ..string(1, peerId)
      ..varint(2, 0)
      ..varint(3, communicationClass.wireValue);
    return _command(commandId, 10, payload.takeBytes());
  }

  /// 编码对端断开命令（tag 17）。
  Uint8List disconnectPeer({
    required String commandId,
    required String peerId,
  }) =>
      _command(commandId, 17, (_ProtoWriter()..string(1, peerId)).takeBytes());

  /// 编码源文件传输注册命令（tag 11）。
  Uint8List sendFile({
    required String commandId,
    required String transferId,
    required String peerId,
    required String filePath,
  }) {
    final payload = _ProtoWriter()
      ..string(1, transferId)
      ..string(2, peerId)
      ..string(3, filePath);
    return _command(commandId, 11, payload.takeBytes());
  }

  /// 编码传输取消命令（tag 12）。
  Uint8List cancelTransfer({
    required String commandId,
    required String transferId,
  }) => _command(
    commandId,
    12,
    (_ProtoWriter()..string(1, transferId)).takeBytes(),
  );

  /// 编码传入文件传输审批或拒绝命令（tag 15）。
  Uint8List respondIncomingTransfer({
    required String commandId,
    required String transferId,
    required bool accept,
  }) => _command(
    commandId,
    15,
    ((_ProtoWriter()
          ..string(1, transferId)
          ..varint(2, accept ? 1 : 0))
        .takeBytes()),
  );

  /// 编码原生 Relay 凭据与签名种子配置命令（tag 16）。
  Uint8List configureRelay({
    required String commandId,
    required RelayConfig config,
  }) {
    final payload = _ProtoWriter()
      ..string(1, config.relayUrl)
      ..string(2, config.relayCredential)
      ..bytesField(3, config.relaySigningSeed);
    return _command(commandId, 16, payload.takeBytes());
  }

  /// 编码原生 Relay 断开命令（tag 18）。
  Uint8List disconnectRelay({required String commandId}) =>
      _command(commandId, 18, Uint8List(0));

  /// 编码打开 ReliableStream 命令（tag 25）。
  Uint8List openSshStream({
    required String commandId,
    required String peerId,
    required NativeStreamHandle handle,
    required String service,
  }) {
    final payload = _ProtoWriter()
      ..string(1, peerId)
      ..message(2, _encodeSshStreamHandle(handle))
      ..string(3, service);
    return _command(commandId, 25, payload.takeBytes());
  }

  /// 编码向 ReliableStream 追加字节命令（tag 26）。
  Uint8List sendSshStreamData({
    required String commandId,
    required String peerId,
    required NativeStreamHandle handle,
    required Uint8List data,
  }) {
    final payload = _ProtoWriter()
      ..string(1, peerId)
      ..message(2, _encodeSshStreamHandle(handle))
      ..bytesField(3, data);
    return _command(commandId, 26, payload.takeBytes());
  }

  /// 编码关闭 ReliableStream 命令（tag 27）。
  Uint8List closeSshStream({
    required String commandId,
    required String peerId,
    required NativeStreamHandle handle,
  }) {
    final payload = _ProtoWriter()
      ..string(1, peerId)
      ..message(2, _encodeSshStreamHandle(handle));
    return _command(commandId, 27, payload.takeBytes());
  }

  /// 提取命令信封 field 1 的 `commandId`，缺失时抛出 [FormatException]。
  String commandId(Uint8List command) {
    final reader = _ProtoReader(command);
    while (!reader.isDone) {
      final field = reader.field();
      if (field.number == 1) return utf8.decode(reader.bytes(field.wireType));
      reader.skip(field.wireType);
    }
    throw const FormatException('Network command has no command ID.');
  }

  /// 将逻辑流句柄编码为 nested protobuf 消息。
  Uint8List _encodeSshStreamHandle(NativeStreamHandle handle) =>
      (_ProtoWriter()
            ..string(1, handle.openerDeviceId)
            ..varint(2, handle.streamId))
          .takeBytes();

  /// 包装公共命令信封头部（`commandId`、协议版本及命令载荷 tag）。
  Uint8List _command(String commandId, int field, Uint8List payload) =>
      (_ProtoWriter()
            ..string(1, commandId)
            ..varint(2, NetworkProtocolV2Codec.protocolVersion)
            ..message(field, payload))
          .takeBytes();
}
