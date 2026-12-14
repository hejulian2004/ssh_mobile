// Simulate HTTPS correlation without using real LAN addresses or certificates.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_sdk/network_sdk.dart';
import '../fakes/lan_share_test_fakes.dart';

/// Controls the radio observation stream.
class _Radio implements LanShareNearbyDiscoveryPort {
  final stream = StreamController<Uint8List>.broadcast(sync: true);

  /// Listen for synthetic descriptors.
  @override
  Stream<Uint8List> get events => stream.stream;

  /// The descriptor is bounded and contains no permanent identifier.
  @override
  Future<void> start(Uint8List descriptor) async {
    expect(descriptor.length, lessThanOrEqualTo(512));
  }

  /// No device resources are used.
  @override
  Future<void> stop() async {}

  /// End the synthetic stream.
  @override
  Future<void> close() => stream.close();
}

/// Use the public trust store, with an in-memory fake TLS fingerprint.
class _Security extends LanSecurityService {
  _Security() : super(appOwnedX25519PrivateSeed: Uint8List(32));

  /// No platform TLS key is needed for a simulated listener.
  @override
  Future<String> getLocalCertificateFingerprint(String deviceId) async =>
      '0' * 64;
}

/// Keep TLS resolution on the real service, substituting only listener status.
class _Listener extends LanTransferService {
  _Listener()
    : super(
        currentDeviceId: 'local',
        securityService: _Security(),
        storageService: FakeLanStorageService(),
      );
  @override
  bool isListening = true;
}

/// Supply a deterministic local network and record observed peers.
class _Vm extends LanShareViewModel {
  _Vm(_Listener service, FakeLanShareSettings settings)
    : super(
        discoveryService: FakeLanDiscoveryService(),
        securityService: service.securityService,
        storageService: service.storageService,
        transferService: service,
        historyDao: FakeLanHistoryDao(),
        appSettings: settings,
        logger: FakeLanShareLogger(),
        dataProtection: FakeLanShareDataProtection(),
        ownsRuntime: false,
      );
  final registered = <LanDiscoveredPeer>[];

  /// No real interface enumeration.
  @override
  Future<Map<String, String>> localIpInterfaces() async => {'10.2.3.4': 'wlan'};

  /// Observe only what the production resolver actually hands off.
  @override
  void registerDiscoveredPeer(LanDiscoveredPeer peer) => registered.add(peer);
}

/// Public synthetic certificate material.
class _Cert extends Fake implements X509Certificate {
  @override
  final Uint8List der;
  _Cert([int last = 3]) : der = Uint8List.fromList([1, 2, last]);
}

/// Only HTTPS responses from the correlated device can resolve.
class _Response extends Fake implements HttpClientResponse {
  _Response(this.id);
  final String id;
  @override
  final certificate = _Cert();

  /// The certificate must be checked even on a successful response.
  @override
  int get statusCode => 200;

  /// Deliver a bounded identity body.
  @override
  Future<void> forEach(void Function(List<int>) action) async {
    action(utf8.encode(jsonEncode({'deviceId': id, 'port': 53317})));
  }
}

class _Headers extends Fake implements HttpHeaders {
  String? nonce;
  @override
  ContentType? contentType;

  /// Probe must never send auth headers.
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    expect(name, 'x-nearby-nonce');
    nonce = value.toString();
  }
}

class _Request extends Fake implements HttpClientRequest {
  _Request(this.id);
  final String id;
  @override
  final _Headers headers = _Headers();
  @override
  bool followRedirects = true;

  /// Discard the invitation without sending it.
  @override
  void write(Object? value) {}

  /// Probes must be direct and scoped to the active nonce.
  @override
  Future<HttpClientResponse> close() async {
    expect(followRedirects, isFalse);
    if (headers.contentType == null) expect(headers.nonce, isNotEmpty);
    return _Response(id);
  }
}

class _Client extends Fake implements HttpClient {
  _Client(this.id);
  final String id;
  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = Duration.zero;
  @override
  String Function(Uri)? findProxy;
  @override
  bool Function(X509Certificate, String, int)? badCertificateCallback;
  int closed = 0;

  /// Only the selected non-self address is used.
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    expect(url.toString(), 'https://10.2.3.5:53317/api/lan/nearby');
    expect(findProxy!(url), 'DIRECT');
    return _Request(id);
  }

  bool? acceptsReplacement;

  /// Simulate an address swap after a successful HTTPS resolution.
  @override
  Future<HttpClientRequest> postUrl(Uri url) async {
    acceptsReplacement = badCertificateCallback!(_Cert(4), url.host, url.port);
    return _Request('differentPeer');
  }

  /// Release the connection on every outcome.
  @override
  void close({bool force = false}) {
    expect(force, isTrue);
    closed++;
  }
}

/// Assert that endpoint association never creates a trust record.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'only the selected live BLE and TLS observation is handed to LAN',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final settings = FakeLanShareSettings();
      final service = _Listener();
      final radio = _Radio();
      final owner = LanNearbyCoordinator(radio);
      final vm = _Vm(service, settings)..bindNearby(owner);
      addTearDown(() async {
        await owner.close();
        await vm.shutdown();
        vm.dispose();
        await service.close();
        await service.securityService.peerTrustStore.dispose();
        settings.dispose();
      });
      service.isListening = false;
      await vm.startNearby();
      expect(owner.issue, NearbyIssue.unavailable);
      service.isListening = true;
      await vm.startNearby();
      final hint = NearbyDescriptor.create(
        identity: (
          deviceId: 'peer',
          fingerprint: sha256.convert(_Cert().der).toString(),
        ),
        profile: (alias: 'Tablet', os: 'android'),
        addresses: ['10.2.3.4', '10.2.3.5'],
        port: 53317,
      );
      radio.stream.add(hint.encode());
      final observed = owner.observations.single;
      final mismatch = _Client('other');
      await expectLater(
        HttpOverrides.runZoned(
          () => vm.resolveNearby(observed),
          createHttpClient: (_) => mismatch,
        ),
        throwsA(NearbyIssue.conflict),
      );
      expect(mismatch.closed, 1);
      expect(vm.registered, isEmpty);
      final client = _Client('peer');
      final resolved = await HttpOverrides.runZoned(
        () => vm.resolveNearby(observed),
        createHttpClient: (_) => client,
      );
      expect(resolved.deviceId, 'peer');
      expect(client.closed, 1);
      expect(vm.registered.single.ip, '10.2.3.5');
      expect(await service.securityService.peerTrustStore.read('peer'), isNull);
      final invite = await HttpOverrides.runZoned(
        () => service.sendPairingInvite(
          resolved,
          'Local',
          sessionId: 'example',
          expiresAt: DateTime.now().add(const Duration(minutes: 1)),
        ),
        createHttpClient: (_) => client,
      );
      expect(client.acceptsReplacement, isFalse);
      expect(invite, isA<NetworkFailure<LanPairingEndpoint>>());
      final store = service.securityService.peerTrustStore;
      for (final changed in [true, false]) {
        await store.save(
          LanPeerTrustRecord(
            deviceId: 'peer',
            certificateFingerprint: changed
                ? '1' * 64
                : sha256.convert(_Cert().der).toString(),
            inboundAccessToken: 'fixture-in',
            outboundAccessToken: 'fixture-out',
            x25519PublicKey: Uint8List(32),
            networkIdentityPublicKey: Uint8List(32),
            origin: PeerTrustOrigin.localPin,
            authorization: const PeerRouteAuthorization(
              localDirect: true,
              relay: false,
            ),
            createdAt: DateTime.utc(2026),
          ),
        );
        final attempt = HttpOverrides.runZoned(
          () => vm.resolveNearby(observed),
          createHttpClient: (_) => client,
        );
        if (changed) {
          await expectLater(attempt, throwsA(NearbyIssue.conflict));
          expect(vm.registered, hasLength(1));
        } else {
          expect((await attempt).deviceId, 'peer');
        }
        await store.delete('peer');
      }
      await owner.stop();
      await expectLater(
        vm.resolveNearby(observed),
        throwsA(NearbyIssue.unreachable),
      );
      await expectLater(
        service.resolveNearby(hint, active: () => false, local: {}),
        throwsA(NearbyIssue.unreachable),
      );
    },
  );
}
