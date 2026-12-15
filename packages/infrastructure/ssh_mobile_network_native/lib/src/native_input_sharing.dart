part of '../ssh_mobile_network_native.dart';

@Native<Uint64 Function(Pointer<Void>, Pointer<Uint8>, Size, Pointer<Uint8>)>(
  symbol: 'ssh_net_input_create',
)
external int _createDesktopInput(
  Pointer<Void> handle,
  Pointer<Uint8> peer,
  int length,
  Pointer<Uint8> keys,
);

@Native<Void Function(Uint64)>(symbol: 'ssh_net_input_close')
external void _closeDesktopInput(int token);

/// Low-frequency lifecycle control only. Desktop runners own input bytes.
extension NativeDesktopInputLifecycle on NativeNetworkRuntime {
  int? createDesktopInput({
    required String peerId,
    required Uint8List pinnedKeys,
  }) {
    final peer = utf8.encode(peerId);
    if (_handle == nullptr ||
        _lifecycle != _NativeRuntimeLifecycle.running ||
        peer.isEmpty ||
        peer.length > 128 ||
        pinnedKeys.length != 64) {
      return null;
    }
    final peerBuffer = calloc<Uint8>(peer.length);
    final keysBuffer = calloc<Uint8>(pinnedKeys.length);
    try {
      peerBuffer.asTypedList(peer.length).setAll(0, peer);
      keysBuffer.asTypedList(pinnedKeys.length).setAll(0, pinnedKeys);
      final owner = _createDesktopInput(
        _handle,
        peerBuffer,
        peer.length,
        keysBuffer,
      );
      return owner > 0 ? owner : null;
    } finally {
      calloc.free(peerBuffer);
      calloc.free(keysBuffer);
    }
  }

  void closeDesktopInput(int token) {
    if (token > 0) _closeDesktopInput(token);
  }
}
