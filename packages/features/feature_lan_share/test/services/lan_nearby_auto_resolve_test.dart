// Verifies automatic BLE resolution for trusted cross-subnet peers over pinned
// HTTPS while keeping untrusted nearby observations isolated.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/lan_share_test_fakes.dart';

/// Deterministic BLE radio stub emitting raw nearby descriptors.
final class _StubRadio implements LanShareNearbyDiscoveryPort {
  final StreamController<Uint8List> _events =
      StreamController<Uint8List>.broadcast(sync: true);

  /// Emits [descriptor] as if observed over GATT.
  void emit(NearbyDescriptor descriptor) => _events.add(descriptor.encode());

  /// Exposes the raw GATT event stream.
  @override
  Stream<Uint8List> get events => _events.stream;

  /// Accepts start without touching platform Bluetooth APIs.
  @override
  Future<void> start(Uint8List descriptor) async {}

  /// Accepts stop without side effects.
  @override
  Future<void> stop() async {}

  /// Closes the simulated radio stream.
  @override
  Future<void> close() => _events.close();
}

/// Deterministic X509 certificate stub for pinned HTTPS verification.
final class _PeerCert extends Fake implements X509Certificate {
  /// Returns fixed DER bytes whose SHA-256 matches the trusted record.
  @override
  Uint8List get der => Uint8List.fromList(utf8.encode('win-peer-cert'));
}

/// Simulated HTTPS response for `/api/lan/nearby`.
final class _NearbyResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _NearbyResponse(this._peerId);

  final String _peerId;

  /// Returns HTTP 200 OK.
  @override
  int get statusCode => HttpStatus.ok;

  /// Returns the simulated peer certificate.
  @override
  X509Certificate? get certificate => _PeerCert();

  /// Streams the JSON identity body.
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.value(
      utf8.encode(jsonEncode({'deviceId': _peerId})),
    ).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  /// Unused response members throw if unexpectedly called.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Simulated HTTPS request recording headers and returning [_NearbyResponse].
final class _NearbyRequest extends Fake implements HttpClientRequest {
  _NearbyRequest(this._peerId);

  final String _peerId;
  final Map<String, String> _headers = <String, String>{};

  /// Tracks redirect policy.
  @override
  bool followRedirects = true;

  /// Exposes a minimal header writer for `x-nearby-nonce`.
  @override
  HttpHeaders get headers => _MapHeaders(_headers);

  /// Completes with the simulated HTTPS response.
  @override
  Future<HttpClientResponse> close() async => _NearbyResponse(_peerId);
}

/// Minimal [HttpHeaders] adapter storing header values in a map.
final class _MapHeaders extends Fake implements HttpHeaders {
  _MapHeaders(this._map);

  final Map<String, String> _map;

  /// Stores [value] under [name].
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _map[name] = value.toString();
  }
}

/// Simulated [HttpClient] recording probed hosts and optionally failing.
final class _StubHttpClient extends Fake implements HttpClient {
  _StubHttpClient({required this.peerId, this.fail = false});

  final String peerId;
  final bool fail;

  /// Hosts probed via `/api/lan/nearby`.
  final List<String> probedHosts = <String>[];

  /// Connection timeout configured by `LanTransferService`.
  @override
  Duration? connectionTimeout;

  /// Idle timeout configured by `LanTransferService`.
  @override
  Duration idleTimeout = Duration.zero;

  /// Proxy resolver configured by `LanTransferService`.
  @override
  String Function(Uri)? findProxy;

  /// Records certificate callback without failing.
  @override
  set badCertificateCallback(
    bool Function(X509Certificate cert, String host, int port)? callback,
  ) {}

  /// Records [uri.host] and returns a simulated request or throws [SocketException].
  @override
  Future<HttpClientRequest> getUrl(Uri uri) async {
    probedHosts.add(uri.host);
    if (fail) throw const SocketException('unreachable');
    return _NearbyRequest(peerId);
  }

  /// No-op close.
  @override
  void close({bool force = false}) {}
}

/// Security service with deterministic local fingerprint and real trust store.
final class _TestSecurity extends LanSecurityService {
  _TestSecurity() : super(appOwnedX25519PrivateSeed: Uint8List(32));

  /// Returns a deterministic local certificate fingerprint.
  @override
  Future<String> getLocalCertificateFingerprint(String deviceId) async =>
      '0' * 64;
}

/// Transfer service reporting active listener state without binding real ports.
final class _TestTransfer extends LanTransferService {
  _TestTransfer(_TestSecurity security)
    : super(
        currentDeviceId: 'test-device',
        securityService: security,
        storageService: FakeLanStorageService(),
      );

  /// Reports the listener as active so BLE advertising can start.
  @override
  bool get isListening => true;

  /// Returns the default control port.
  @override
  int get activePort => LanTransferService.defaultHttpPort;
}

/// ViewModel subclass supplying deterministic local IPv4 interfaces.
final class _TestViewModel extends LanShareViewModel {
  _TestViewModel({
    required super.discoveryService,
    required super.securityService,
    required super.storageService,
    required super.transferService,
    required super.historyDao,
    required super.appSettings,
    required super.dataProtection,
    required super.logger,
  }) : super(ownsRuntime: false);

  /// Returns one fixed campus Wi-Fi IPv4 address for the local Mac.
  @override
  Future<Map<String, String>> localIpInterfaces() async => {'10.1.1.5': 'en0'};
}

/// Discovery stub that stores and emits registered peers.
final class _TestDiscovery extends LanDiscoveryService {
  _TestDiscovery()
    : super(
        currentDeviceId: 'test-device',
        currentDeviceAlias: 'Test Device',
        localAddressSelectionPort:
            const LanShareSingleCandidateLocalAddressSelection(),
      );
}

/// Builds a deterministic trusted local-direct peer record for tests.
LanPeerTrustRecord _trustedRecord(String id, String fingerprint) {
  return LanPeerTrustRecord(
    deviceId: id,
    certificateFingerprint: fingerprint,
    inboundAccessToken: 'in-token',
    outboundAccessToken: 'out-token',
    x25519PublicKey: Uint8List(32),
    networkIdentityPublicKey: Uint8List(32),
    createdAt: DateTime.utc(2026, 12, 16),
    origin: PeerTrustOrigin.localPin,
    authorization: const PeerRouteAuthorization(
      localDirect: true,
      relay: false,
    ),
  );
}

/// Builds a deterministic BLE nearby descriptor for [id] and [ip].
NearbyDescriptor _descriptor({
  required String id,
  required String fingerprint,
  required String ip,
  int port = 53317,
}) {
  return NearbyDescriptor.create(
    identity: (deviceId: id, fingerprint: fingerprint),
    profile: (alias: 'Windows PC', os: 'windows'),
    addresses: [ip],
    port: port,
  );
}

/// Runs BLE auto-resolution tests for trusted and untrusted nearby peers.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  test(
    'auto-resolves trusted BLE hints, updates moved IP, and ignores untrusted hints',
    () async {
      final fingerprint = sha256.convert(_PeerCert().der).toString();
      final radio = _StubRadio();
      final nearby = LanNearbyCoordinator(radio);
      final security = _TestSecurity();
      await security.peerTrustStore.save(
        _trustedRecord('win-peer', fingerprint),
      );
      final discovery = _TestDiscovery();
      final transfer = _TestTransfer(security);
      final settings = FakeLanShareSettings();
      final vm = _TestViewModel(
        discoveryService: discovery,
        securityService: security,
        storageService: FakeLanStorageService(),
        transferService: transfer,
        historyDao: FakeLanHistoryDao(),
        appSettings: settings,
        dataProtection: FakeLanShareDataProtection(),
        logger: FakeLanShareLogger(),
      );
      vm.bindNearby(nearby);
      addTearDown(() async {
        await vm.shutdown();
        vm.dispose();
        await nearby.close();
        await discovery.close();
        await transfer.close();
        security.peerTrustStore.dispose();
        settings.dispose();
      });

      final client = _StubHttpClient(peerId: 'win-peer');
      await HttpOverrides.runZoned(() async {
        await vm.initialize();
        await vm.startNearby();

        // Untrusted BLE hint must not trigger automatic HTTPS resolution.
        radio.emit(
          _descriptor(
            id: 'stranger-peer',
            fingerprint: 'b' * 64,
            ip: '10.9.9.9',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(client.probedHosts, isEmpty);
        expect(vm.devices, isEmpty);

        // Trusted cross-subnet BLE hint auto-resolves and registers online.
        radio.emit(
          _descriptor(id: 'win-peer', fingerprint: fingerprint, ip: '10.2.3.8'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(client.probedHosts, ['10.2.3.8']);
        expect(vm.devices.single.deviceId, 'win-peer');
        expect(vm.devices.single.ip, '10.2.3.8');

        // When the trusted peer moves to another subnet/IP, auto-resolve updates it.
        radio.emit(
          _descriptor(id: 'win-peer', fingerprint: fingerprint, ip: '10.4.5.6'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(client.probedHosts, ['10.2.3.8', '10.4.5.6']);
        expect(vm.devices.single.ip, '10.4.5.6');
      }, createHttpClient: (_) => client);
    },
  );

  test(
    'ignores unreachable trusted BLE hints without marking peer online',
    () async {
      final fingerprint = sha256.convert(_PeerCert().der).toString();
      final radio = _StubRadio();
      final nearby = LanNearbyCoordinator(radio);
      final security = _TestSecurity();
      await security.peerTrustStore.save(
        _trustedRecord('win-peer', fingerprint),
      );
      final discovery = _TestDiscovery();
      final transfer = _TestTransfer(security);
      final settings = FakeLanShareSettings();
      final vm = _TestViewModel(
        discoveryService: discovery,
        securityService: security,
        storageService: FakeLanStorageService(),
        transferService: transfer,
        historyDao: FakeLanHistoryDao(),
        appSettings: settings,
        dataProtection: FakeLanShareDataProtection(),
        logger: FakeLanShareLogger(),
      );
      vm.bindNearby(nearby);
      addTearDown(() async {
        await vm.shutdown();
        vm.dispose();
        await nearby.close();
        await discovery.close();
        await transfer.close();
        security.peerTrustStore.dispose();
        settings.dispose();
      });

      final client = _StubHttpClient(peerId: 'win-peer', fail: true);
      await HttpOverrides.runZoned(() async {
        await vm.initialize();
        await vm.startNearby();

        radio.emit(
          _descriptor(id: 'win-peer', fingerprint: fingerprint, ip: '10.2.3.8'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(client.probedHosts, ['10.2.3.8']);
        expect(vm.devices, isEmpty);
      }, createHttpClient: (_) => client);
    },
  );
}
