// Bridges LAN trust and the shared runtime to desktop input channels.
import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_lan_share/feature_lan_share.dart' as lan;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:network_transport/network_transport.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_settings.dart';
import 'app_runtime.dart';
import 'input_sharing_coordinator.dart';

/// Persists the desktop input-sharing grant behind a non-secret presence hint
/// so cold starts with no saved grant avoid unlocking platform keychains.
final class DesktopInputSharingGrantStore {
  const DesktopInputSharingGrantStore({
    this._storage = const FlutterSecureStorage(),
  });

  static const _storageKey = 'desktop_input_sharing_grant_v1';
  static const _hasGrantPrefKey = 'desktop_input_sharing.has_grant';

  final FlutterSecureStorage _storage;

  /// Reads the saved grant, skipping secure storage when absence is cached.
  Future<String?> load() async {
    final prefs = await _readPreferences();
    if (prefs?.getBool(_hasGrantPrefKey) == false) return null;
    final value = await _storage.read(key: _storageKey);
    if (value == null || value.isEmpty) {
      await _writePresenceHint(prefs, false);
    }
    return value;
  }

  /// Saves or deletes the grant and updates the non-secret presence hint.
  Future<void> save(String? value) async {
    final prefs = await _readPreferences();
    if (value == null) {
      if (prefs?.getBool(_hasGrantPrefKey) == false) return;
      await _storage.delete(key: _storageKey);
      await _writePresenceHint(prefs, false);
      return;
    }
    await _storage.write(key: _storageKey, value: value);
    await _writePresenceHint(prefs, true);
  }

  /// Returns shared preferences when available, or `null` on failure.
  Future<SharedPreferences?> _readPreferences() async {
    try {
      return await SharedPreferences.getInstance();
    } on Object {
      return null;
    }
  }

  /// Records the non-secret presence hint without failing grant operations.
  Future<void> _writePresenceHint(
    SharedPreferences? prefs,
    bool present,
  ) async {
    if (prefs == null) return;
    try {
      await prefs.setBool(_hasGrantPrefKey, present);
    } on Object {
      // Presence hint is best-effort; secure storage remains authoritative.
    }
  }
}

/// Use the authenticated radio as a discovery source only. HTTPS determines
/// the native port, certificate and capabilities for the already known peer.
extension InputLanDiscovery on InputLanCandidate {
  /// Project only the advertised IP and HTTPS port for the authorized peer.
  lan.LanDiscoveredPeer observation(String peerId) => lan.LanDiscoveredPeer(
    deviceId: peerId,
    alias: peerId,
    ip: ip,
    controlPort: port,
    os: 'unknown',
    lastSeen: DateTime.now().toUtc(),
  );
}

final class AppInputSharingDesktop implements AppInputSharingBackend {
  AppInputSharingDesktop(AppRuntime runtime)
    : _settings = runtime.appSettings,
      _lan = runtime.lanShareModule.coordinator,
      _runtime = runtime.networkRuntime;

  /// Limits input sharing to native Windows and macOS runners.
  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows);

  final AppSettings _settings;

  /// Read at connection time, including connections started from the tray.
  @override
  InputSharingRoute get priority => _settings.inputSharingRoute;

  /// Read continuously so runtime setting toggles apply without restart.
  @override
  bool get autoConnect => _settings.inputSharingAutoConnect;

  final lan.LanReceiverCoordinator _lan;
  final NetworkRuntime _runtime;
  static const _grantStore = DesktopInputSharingGrantStore();

  /// Shared desktop MethodChannel for input sharing and clipboard callbacks.
  static const channel = MethodChannel('ssh_mobile/input_sharing');
  static const _channel = channel;

  /// Forwards changes from the LAN trust store.
  @override
  Stream<void> get pairingChanges => _lan.inputSharingTrustChanges;

  /// Forwards peer IDs whose LAN discovery endpoint newly appeared or changed.
  @override
  Stream<String> get peerDiscoveries => _lan.inputSharingPeerDiscovered;

  /// Triggers one lightweight background LAN discovery probe.
  @override
  Future<void> probeDiscovery() => _lan.probeInputSharingPeers();

  /// Synchronizes keep-alive and reconnecting state with the desktop tray.
  @override
  Future<void> setKeepAliveState({
    required bool active,
    required bool reconnecting,
  }) async {
    try {
      await _channel.invokeMethod<void>('setKeepAliveState', {
        'active': active,
        'reconnecting': reconnecting,
      });
    } on MissingPluginException {
      // Non-desktop targets do not implement tray keep-alive state.
    } on PlatformException {
      // Ignore transient tray update errors.
    }
  }

  /// Reads the saved desktop grant through the secure store.
  @override
  Future<String?> load() => _grantStore.load();

  /// Persists the grant or deletes it on revocation.
  @override
  Future<void> save(String? value) => _grantStore.save(value);

  /// Optionally activates the receiver before reading the pairing fingerprint.
  @override
  Future<String?> pairing(String peerId, {required bool activate}) async {
    if (activate) await _lan.activateReceiver();
    return (await _lan.nativeTransferCoordinator?.inputSharingGrant(
      peerId,
    ))?.pairing;
  }

  /// Refreshes the discovered endpoint only for the expected pairing.
  @override
  Future<bool> prepareDirect(
    String peerId,
    String pairing, {
    InputLanCandidate? candidate,
    bool Function()? isCurrent,
  }) async {
    final coordinator = _lan.nativeTransferCoordinator;
    if (isCurrent?.call() == false || coordinator == null) return false;
    final grant = await coordinator.inputSharingGrant(peerId);
    if (grant == null || grant.pairing != pairing) {
      return false;
    }
    final discovery = candidate == null
        ? _lan.viewModel?.peerStateFor(peerId)?.discovery
        : candidate.observation(peerId);
    return coordinator.prepareInputSharing(
      grant,
      discovery,
      isCurrent: isCurrent,
    );
  }

  /// Checks desktop input access through the platform channel.
  @override
  Future<bool> permitted() => _flag('permitted');

  /// Kinds still closed on this desktop. An empty list means none are missing.
  @override
  Future<List<String>> missingPermissions() async {
    try {
      return await _channel.invokeListMethod<String>('missingPermissions') ??
          const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  /// Requests one permission and reports unavailable platform calls as false.
  @override
  Future<bool> requestPermission(String kind) async {
    try {
      return await _channel.invokeMethod<bool>('requestPermission', kind) ==
          true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Requires an explicit positive response from the platform.
  Future<bool> _flag(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Filters malformed display records and preserves optional physical sizes.
  @override
  Future<List<CollaborationDisplay>> displays({String? preferred}) async {
    try {
      final values = await _channel.invokeListMethod<Object?>(
        'displays',
        defaultTargetPlatform == TargetPlatform.macOS ? preferred : null,
      );
      return [
        for (final value in values ?? const [])
          if (value case {
            'id': final String id,
            'label': final String label,
            'x': final int x,
            'y': final int y,
            'width': final int width,
            'height': final int height,
          } when id.isNotEmpty && width > 0 && height > 0)
            (
              id: id,
              label: label,
              x: x,
              y: y,
              width: width,
              height: height,
              widthMm: value['widthMm'] is int ? value['widthMm'] as int : 0,
              heightMm: value['heightMm'] is int ? value['heightMm'] as int : 0,
            ),
      ];
    } on MissingPluginException {
      return [];
    } on PlatformException {
      return [];
    }
  }

  /// Rechecks trust and releases the lease if native attachment fails.
  @override
  Future<AppInputSharingSlot?> attach(
    String peerId,
    String pairing,
    CollaborationLayout layout,
  ) async {
    final sender = await _runtime.openCommandGateway();
    if (sender is! NetworkInputSharingGateway) return null;
    final grant = await _lan.nativeTransferCoordinator?.inputSharingGrant(
      peerId,
    );
    if (grant == null || grant.pairing != pairing) return null;
    final lease = (sender as NetworkInputSharingGateway).createInputLease(
      peerId,
      grant.pinnedKeys,
    );
    if (lease == null) return null;
    final service = _lan.transferService;
    return DesktopInputSharingSlot.attach(
      lease,
      layout,
      _lan.appSettings,
      controlPort: service != null && service.isListening
          ? service.activePort
          : 0,
    );
  }
}

/// Owns a verified network lease from attachment until the runner closes.
final class DesktopInputSharingSlot implements AppInputSharingSlot {
  DesktopInputSharingSlot._(this._lease, this._port);

  final int _port;

  /// Keep the radio generation opaque while projecting the IPv4 endpoint.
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

  /// Rust discards late preflight completions after a radio replacement.
  @override
  void verified(int ticket) => _lease.lanVerified(ticket);

  final NetworkInputLease _lease;
  static const _channel = AppInputSharingDesktop.channel;

  /// Transfers the lease to the desktop slot, releasing it on any failure.
  static Future<DesktopInputSharingSlot?> attach(
    NetworkInputLease lease,
    CollaborationLayout layout,
    lan.LanShareSettingsPort settings, {
    int controlPort = 0,
  }) async {
    var attached = false;
    try {
      attached =
          await _channel.invokeMethod<bool>('attach', {
            ...layout.toJson(),
            if (layout.edgeMapping ==
                CollaborationEdgeMapping.proportional) ...{
              'low': 0,
              'high': 65535,
            },
            'owner': lease.token,
            'keys': _physicalKeyMap(),
            'allowedNetworks': [
              for (final network in settings.allowedNetworks) network.cidr,
            ],
          }) ==
          true;
      if (!attached) return null;
      // Supply the port before incoming radio sessions can authenticate.
      if (controlPort > 0) lease.lanCandidate(controlPort);
      return DesktopInputSharingSlot._(lease, controlPort);
    } on PlatformException {
      return null;
    } finally {
      if (!attached) lease.close();
    }
  }

  /// Pairs platform key codes with supported USB keyboard usages.
  static List<int> _physicalKeyMap() {
    final map = defaultTargetPlatform == TargetPlatform.macOS
        ? kMacOsToPhysicalKey
        : kWindowsToPhysicalKey;
    final words = <int>[];
    for (final entry in map.entries) {
      final hid = entry.value.usbHidUsage;
      final usage = hid & 0xffff;
      if (hid >> 16 == 7 &&
          ((usage >= 4 && usage <= 0x73) || (usage >= 0xe0 && usage <= 0xe7))) {
        words.addAll([entry.key, usage]);
      }
    }
    return words;
  }

  /// Older runners and missing radios leave LAN available.
  Future<bool> _bluetooth(String method, [bool? enabled]) async {
    try {
      return await _channel.invokeMethod<bool>(method, enabled) == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Enable the RFCOMM service only for an explicitly opted-in desktop.
  @override
  Future<void> enableBluetooth(bool enabled) async {
    await _bluetooth('enableBluetooth', enabled);
  }

  /// Never forward a Bluetooth name, address or confirmation code to Flutter.
  @override
  Future<BluetoothPreparation> prepareBluetooth({required bool choose}) async {
    try {
      final value = await _channel.invokeMethod<Object?>(
        'prepareBluetooth',
        choose,
      );
      return BluetoothPreparation.values.asNameMap()[value] ??
          BluetoothPreparation.failed;
    } on MissingPluginException {
      return BluetoothPreparation.failed;
    } on PlatformException {
      return BluetoothPreparation.failed;
    }
  }

  /// Consume an explicit selection only for its own connection attempt.
  @override
  Future<bool> startBluetooth({bool selected = false}) =>
      _bluetooth('startBluetooth', selected);

  /// Asks the attached desktop to initiate sharing.
  @override
  Future<bool> start() async =>
      await _channel.invokeMethod<bool>('start') == true;

  /// Ends the connection while preserving the attached slot.
  @override
  Future<void> end() => _channel.invokeMethod<void>('end');

  /// Releases the native lease before closing the platform adapter.
  @override
  Future<void> close() async {
    _lease.close();
    await _channel.invokeMethod<void>('close');
  }

  /// Only a Mac display transition can request automatic reconnection.
  @override
  bool get displayChanged => _displayChanged;
  bool _displayChanged = false;

  /// Maps platform status codes to phases, treating unknown values as off.
  @override
  Future<CollaborationPhase> phase() async {
    final status = await _channel.invokeMethod<int>('status');
    _displayChanged =
        status == -3 && defaultTargetPlatform == TargetPlatform.macOS;
    return switch (status) {
      1 => CollaborationPhase.ready,
      2 => CollaborationPhase.connecting,
      3 => CollaborationPhase.local,
      4 => CollaborationPhase.crossing,
      5 => CollaborationPhase.controlling,
      6 => CollaborationPhase.receiving,
      7 => CollaborationPhase.standby,
      -2 => CollaborationPhase.disconnected,
      _ => CollaborationPhase.off,
    };
  }
}
