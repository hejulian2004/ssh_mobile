// Manages a native desktop input lease bound to the shared MethodChannel.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:network_transport/network_transport.dart';

import 'input_sharing_channel.dart';
import 'input_sharing_models.dart';

/// Owns a verified [NetworkInputLease] from native attachment until close.
final class DesktopInputSharingSlot implements InputSharingSlot {
  DesktopInputSharingSlot._(this._lease, this._port);

  final NetworkInputLease _lease;
  final int _port;
  bool _displayChanged = false;

  /// Transfers [lease] to the native desktop slot, closing it on any failure.
  static Future<DesktopInputSharingSlot?> attach(
    NetworkInputLease lease,
    InputSharingLayout layout, {
    required List<String> allowedNetworks,
    int controlPort = 0,
  }) async {
    var attached = false;
    try {
      attached =
          await DesktopInputSharingChannel.channel.invokeMethod<bool>(
            'attach',
            {
              ...layout.toJson(),
              if (layout.edgeMapping ==
                  InputSharingEdgeMapping.proportional) ...{
                'low': 0,
                'high': 65535,
              },
              'owner': lease.token,
              'keys': DesktopInputSharingChannel.physicalKeyMap(),
              'allowedNetworks': allowedNetworks,
            },
          ) ==
          true;
      if (!attached) return null;
      // Supply the port before incoming radio sessions attempt authentication.
      if (controlPort > 0) lease.lanCandidate(controlPort);
      return DesktopInputSharingSlot._(lease, controlPort);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    } finally {
      if (!attached) lease.close();
    }
  }

  /// Keeps the radio generation opaque while projecting the IPv4 endpoint.
  @override
  InputLanCandidate? nextCandidate() {
    if (_port == 0) return null;
    final ticket = _lease.lanCandidate(_port);
    if (ticket <= 0) return null;
    final ip = [
      for (final shift in [40, 32, 24, 16]) (ticket >> shift) & 255,
    ].join('.');
    return (ticket: ticket, ip: ip, port: ticket & 65535);
  }

  /// Forwards verified HTTPS preflight tickets to Rust.
  @override
  void verified(int ticket) => _lease.lanVerified(ticket);

  /// Enables or disables the Bluetooth RFCOMM listener.
  @override
  Future<void> enableBluetooth(bool enabled) async {
    await _bluetooth('enableBluetooth', enabled);
  }

  /// Requests foreground system Bluetooth pairing without leaking peer data.
  @override
  Future<BluetoothPreparation> prepareBluetooth({required bool choose}) async {
    try {
      final value = await DesktopInputSharingChannel.channel
          .invokeMethod<Object?>('prepareBluetooth', choose);
      return BluetoothPreparation.values.asNameMap()[value] ??
          BluetoothPreparation.failed;
    } on MissingPluginException {
      return BluetoothPreparation.failed;
    } on PlatformException {
      return BluetoothPreparation.failed;
    }
  }

  /// Starts a Bluetooth connection attempt.
  @override
  Future<bool> startBluetooth({bool selected = false}) =>
      _bluetooth('startBluetooth', selected);

  /// Invokes a Bluetooth method, returning `false` when unavailable.
  Future<bool> _bluetooth(String method, [bool? enabled]) async {
    try {
      return await DesktopInputSharingChannel.channel.invokeMethod<bool>(
            method,
            enabled,
          ) ==
          true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Requests a direct connection and reports whether the runner accepted it.
  @override
  Future<bool> start() async =>
      await DesktopInputSharingChannel.channel.invokeMethod<bool>('start') ==
      true;

  /// Ends the active session while keeping the slot attached.
  @override
  Future<void> end() =>
      DesktopInputSharingChannel.channel.invokeMethod<void>('end');

  /// Releases the network lease before closing the native runner slot.
  @override
  Future<void> close() async {
    _lease.close();
    await DesktopInputSharingChannel.channel.invokeMethod<void>('close');
  }

  /// Only macOS display transitions trigger automatic post-hotplug resumption.
  @override
  bool get displayChanged => _displayChanged;

  /// Reads the runner status code and maps it into [InputSharingPhase].
  @override
  Future<InputSharingPhase> phase() async {
    final status = await DesktopInputSharingChannel.channel.invokeMethod<int>(
      'status',
    );
    _displayChanged =
        status == -3 && defaultTargetPlatform == TargetPlatform.macOS;
    return switch (status) {
      1 => InputSharingPhase.ready,
      2 => InputSharingPhase.connecting,
      3 => InputSharingPhase.local,
      4 => InputSharingPhase.crossing,
      5 => InputSharingPhase.controlling,
      6 => InputSharingPhase.receiving,
      7 => InputSharingPhase.standby,
      -2 => InputSharingPhase.disconnected,
      _ => InputSharingPhase.off,
    };
  }
}
