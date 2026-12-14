// Bridges opaque GATT observations into the optional LAN feature port.
import 'dart:async';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:flutter/services.dart';
import 'package:nearby_bluetooth/nearby_bluetooth.dart';

/// Register only the optional ports the target platform can provide.
/// Constructing the adapters does not start discovery or request permissions.
Map<Type, Object> createLanNearbyPorts({
  required String operatingSystem,
  required bool enabled,
  required bool hotspotEnabled,
}) {
  if (!enabled) return const {};
  final canHost = operatingSystem == 'android' || operatingSystem == 'windows';
  if (!canHost && operatingSystem != 'ios' && operatingSystem != 'macos') {
    return const {};
  }
  return {
    LanShareNearbyDiscoveryPort: AppLanNearbyAdapter(),
    if (hotspotEnabled && canHost)
      LanShareNearbyNetworkPort: AppNearbyNetwork(),
  };
}

/// Keeps native channel details and permission codes out of LAN Share.
final class AppLanNearbyAdapter implements LanShareNearbyDiscoveryPort {
  final _radio = NearbyBluetooth();

  /// Strip platform error details before reporting an availability failure.
  NearbyIssue _issue(Object error) => switch (error) {
    PlatformException(code: 'disabled') => NearbyIssue.disabled,
    PlatformException(code: 'denied') => NearbyIssue.denied,
    PlatformException(code: 'unsupported') ||
    MissingPluginException() => NearbyIssue.unsupported,
    _ => NearbyIssue.unavailable,
  };

  /// Convert asynchronous adapter failures as well as method failures.
  @override
  Stream<Uint8List> get events => _radio.events.handleError((Object error) {
    throw _issue(error);
  });

  /// Request permissions only on an explicit foreground action.
  @override
  Future<void> start(Uint8List descriptor) async {
    try {
      await _radio.start(descriptor);
    } on Object catch (error) {
      throw _issue(error);
    }
  }

  /// Release this visibility window.
  @override
  Future<void> stop() => _radio.stop();

  /// Release final engine bindings after LAN deactivation.
  @override
  Future<void> close() => _radio.close();
}

/// Maps native hotspot reservations without retaining network credentials.
final class AppNearbyNetwork implements LanShareNearbyNetworkPort {
  static const _channel = MethodChannel('ssh_mobile/nearby_network');

  /// Only listen during the module lifetime.
  late final _events = StreamController<int>.broadcast(
    onListen: () {
      _channel.setMethodCallHandler(_onEvent);
    },
    onCancel: () {
      _channel.setMethodCallHandler(null);
    },
  );

  /// Forward exact interruption IDs only.
  Future<void> _onEvent(MethodCall call) async {
    if (call.method == 'lost' && call.arguments is int) {
      _events.add(call.arguments as int);
    }
  }

  /// The platform never returns an existing user-owned network.
  @override
  Future<NearbyNetworkLease> create(int id) async {
    final data = await _channel.invokeMapMethod<String, String>('create', id);
    if (data case {'ssid': String ssid, 'password': String password}) {
      return NearbyNetworkLease(id, ssid, password);
    }
    throw NearbyIssue.unavailable;
  }

  /// Cancel only the requested lease.
  @override
  Future<void> release(int id) => _channel.invokeMethod<void>('release', id);

  /// Unexpected platform loss is separate from a voluntary stop.
  @override
  Stream<int> get interruptions => _events.stream;
}
