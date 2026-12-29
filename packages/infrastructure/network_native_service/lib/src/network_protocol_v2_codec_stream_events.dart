// Network Protocol V2 ReliableStream（SSH/SFTP）事件解码器 part。

part of 'network_protocol_v2_codec.dart';

/// 独占 SSH ReliableStream handle 与事件载荷解码。
final class _SshStreamEventDecoder {
  const _SshStreamEventDecoder();

  /// 解码 ReliableStream 数据到达事件（tag 26），缺失句柄时抛出 [FormatException]。
  SshStreamDataReceivedEvent decodeData(
    String eventId,
    int timestampMs,
    Uint8List bytes,
  ) {
    final reader = _ProtoReader(bytes);
    var peerId = '';
    NativeStreamHandle? handle;
    var data = Uint8List(0);
    while (!reader.isDone) {
      final field = reader.field();
      switch (field.number) {
        case 1:
          peerId = utf8.decode(reader.bytes(field.wireType));
        case 2:
          handle = _decodeHandle(reader.bytes(field.wireType));
        case 3:
          data = Uint8List.fromList(reader.bytes(field.wireType));
        default:
          reader.skip(field.wireType);
      }
    }
    final streamHandle = handle;
    if (streamHandle == null) {
      throw const FormatException('SSH stream event has no stream handle.');
    }
    return SshStreamDataReceivedEvent((
      eventId: eventId,
      timestamp: _eventTimestamp(timestampMs),
      peerId: peerId,
      handle: streamHandle,
      data: data,
    ));
  }

  /// 解码 ReliableStream 关闭事件（tag 27），缺失句柄时抛出 [FormatException]。
  SshStreamClosedEvent decodeClosed(
    String eventId,
    int timestampMs,
    Uint8List bytes,
  ) {
    final reader = _ProtoReader(bytes);
    var peerId = '';
    NativeStreamHandle? handle;
    while (!reader.isDone) {
      final field = reader.field();
      switch (field.number) {
        case 1:
          peerId = utf8.decode(reader.bytes(field.wireType));
        case 2:
          handle = _decodeHandle(reader.bytes(field.wireType));
        default:
          reader.skip(field.wireType);
      }
    }
    final streamHandle = handle;
    if (streamHandle == null) {
      throw const FormatException('SSH stream event has no stream handle.');
    }
    return SshStreamClosedEvent(
      eventId: eventId,
      timestamp: _eventTimestamp(timestampMs),
      peerId: peerId,
      handle: streamHandle,
    );
  }

  /// 解码并校验逻辑流句柄，拒绝空 `openerDeviceId` 或越界 `streamId`。
  NativeStreamHandle _decodeHandle(Uint8List bytes) {
    final reader = _ProtoReader(bytes);
    var openerDeviceId = '';
    var streamId = 0;
    while (!reader.isDone) {
      final field = reader.field();
      switch (field.number) {
        case 1:
          openerDeviceId = utf8.decode(reader.bytes(field.wireType));
        case 2:
          streamId = reader.varint(field.wireType);
        default:
          reader.skip(field.wireType);
      }
    }
    if (openerDeviceId.isEmpty || streamId < 1 || streamId > 0xffff) {
      throw const FormatException('SSH stream handle is invalid.');
    }
    return NativeStreamHandle(
      openerDeviceId: openerDeviceId,
      streamId: streamId,
    );
  }
}
