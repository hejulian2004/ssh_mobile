// Binds desktop input owner creation and release to the native runtime.
part of '../ssh_mobile_network_native.dart';

/// Passes a live runtime, UTF-8 peer bytes and two pinned keys to Rust.
@Native<Uint64 Function(Pointer<Void>, Pointer<Uint8>, Size, Pointer<Uint8>)>(
  symbol: 'ssh_net_input_create',
)
external int _createDesktopInput(
  Pointer<Void> handle,
  Pointer<Uint8> peer,
  int length,
  Pointer<Uint8> keys,
);

/// Releases the opaque input owner identified by the native token.
@Native<Void Function(Uint64)>(symbol: 'ssh_net_input_close')
external void _closeDesktopInput(int token);

/// Supplies the current LAN control port and returns one packed IPv4 ticket.
@Native<Uint64 Function(Uint64, Uint16)>(symbol: 'ssh_net_input_lan_candidate')
external int _lanCandidate(int token, int port);

/// Report successful pinned preflight without accepting a replacement address.
@Native<Bool Function(Uint64, Uint64)>(symbol: 'ssh_net_input_lan_verified')
external bool _lanVerified(int token, int ticket);

/// Low-frequency lifecycle control only. Desktop runners own input bytes.
extension NativeDesktopInputLifecycle on NativeNetworkRuntime {
  /// Validates the peer and key lengths before borrowing temporary FFI buffers.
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

  /// Only a live input lease may exchange ephemeral endpoint metadata.
  int inputLanCandidate(int token, int port) {
    if (_lifecycle != _NativeRuntimeLifecycle.running ||
        token <= 0 ||
        port < 1 ||
        port > 65535) {
      return 0;
    }
    return _lanCandidate(token, port);
  }

  /// Rust validates the ticket and owns the actual direct connection attempt.
  bool inputLanVerified(int token, int ticket) =>
      _lifecycle == _NativeRuntimeLifecycle.running &&
      token > 0 &&
      ticket > 0 &&
      _lanVerified(token, ticket);

  /// Releases a valid token without stopping the shared network runtime.
  void closeDesktopInput(int token) {
    if (token > 0) _closeDesktopInput(token);
  }
}
