import 'dart:async';
import 'dart:typed_data';

import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_sdk/network_sdk.dart';
import 'package:provider/provider.dart';
import 'package:app_ui/app_ui.dart';

import '../fakes/lan_share_test_fakes.dart';

/// Exercises the LAN page with and without a platform radio.
void main() {
  testWidgets(
    'nearby requires explicit opt-in and leaves ordinary cards usable',
    (tester) async {
      final vm = _ViewModel();
      final settings = _Settings();
      addTearDown(vm.dispose);
      addTearDown(settings.dispose);
      await _pump(tester, vm, settings);
      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Bluetooth'), findsNothing);
      expect(find.byIcon(Icons.sync_rounded), findsOneWidget);
      vm.nearby = LanNearbyCoordinator(_IdleRadio());
      vm.startConnecting('other');
      await tester.pump();
      expect(find.byIcon(Icons.sync_rounded), findsNothing);
      expect(find.text('Bluetooth'), findsOneWidget);
      expect(find.text('Hotspot'), findsOneWidget);
      expect(find.byType(AppSectionCard), findsNothing);
      expect(find.text('Wi-Fi / LAN'), findsOneWidget);
      expect(find.textContaining('2 min'), findsOneWidget);
      await tester.tap(find.text('Wi-Fi / LAN'));
      await tester.pump();
      expect(vm.isScanning, isFalse);
      expect(vm.nearby!.remaining, 0);
      await tester.tap(find.text('Wi-Fi / LAN'));
      await tester.pump();
      expect(vm.isScanning, isTrue);
      expect(find.text('New phone'), findsOneWidget);
      expect(vm.nearby!.remaining, 0);
      await tester.tap(find.byTooltip('Temporary hotspot'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Join it on the other device'),
        findsOneWidget,
      );
      expect(find.text('Create hotspot'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await vm.nearby!.close();
    },
  );
  testWidgets('discovery controls stay together on a narrow screen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 650);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final owner = LanNearbyCoordinator(_IdleRadio());
    final vm = _ViewModel()..nearby = owner;
    final settings = _Settings();
    addTearDown(vm.dispose);
    addTearDown(settings.dispose);
    await _pump(tester, vm, settings);
    final wifi = tester.getCenter(find.text('Wi-Fi / LAN'));
    final bluetooth = tester.getCenter(find.text('Bluetooth'));
    expect(wifi.dy, closeTo(bluetooth.dy, 1));
    expect(find.byTooltip('Temporary hotspot').hitTestable(), findsOneWidget);
    expect(find.text('Hotspot'), findsNothing);
    expect(find.text('Phone').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await owner.close();
  });

  testWidgets('nearby indicators keep trust separate and stop on app hide', (
    tester,
  ) async {
    final vm = _ViewModel();
    final settings = _Settings();
    vm.pendingAddressRefresh = Future.value({});
    final radio = _PanelRadio();
    final owner = LanNearbyCoordinator(radio);
    vm.nearby = owner;
    addTearDown(vm.dispose);
    addTearDown(settings.dispose);
    await _pump(tester, vm, settings);

    /// Provide bounded GATT values without valid LAN endpoints.
    NearbyDescriptor hint(String id) => NearbyDescriptor.create(
      identity: (deviceId: id, fingerprint: 'a' * 64),
      profile: (alias: 'Visitor', os: 'android'),
      addresses: [],
      port: 53317,
    );
    await owner.start(() async => hint('self'));
    radio.eventsController.add(hint('paired').encode());
    radio.eventsController.add(hint('unknown').encode());
    await tester.pump();
    expect(find.text('Visitor'), findsOneWidget);
    expect(find.text('Nearby via Bluetooth'), findsOneWidget);
    expect(find.textContaining('2:00'), findsOneWidget);
    final list = find.ancestor(
      of: find.text('Visitor'),
      matching: find.byType(ListView),
    );
    expect(list, findsOneWidget);
    expect(
      find.descendant(of: list, matching: find.text('Phone')),
      findsOneWidget,
    );
    await tester.tap(find.text('Visitor'));
    await tester.pump();
    expect(find.textContaining('Nearby but unreachable'), findsOneWidget);
    await tester.tap(find.text('Bluetooth'));
    expect(vm.isScanning, isTrue);
    await tester.pump();
    expect(find.text('Visitor'), findsNothing);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    vm.peers.clear();
    await vm.stopScanning();
    await owner.start(() async => hint('self'));
    await tester.pump();
    expect(find.text('Looking for nearby devices'), findsOneWidget);
    expect(find.text('Radar stopped'), findsNothing);
    radio.eventsController.add(hint('unknown').encode());
    await tester.pump();
    expect(find.text('Visitor'), findsOneWidget);
    expect(find.text('No devices'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(owner.activeNonce, isNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox.shrink());
    await owner.close();
  });
  testWidgets(
    'hotspot is opt-in and credentials are hidden after leaving the foreground',
    (tester) async {
      final vm = _ViewModel();
      final settings = _Settings();
      final network = LanNearbyNetworkCoordinator(_Hotspot());
      final owner = LanNearbyCoordinator(_IdleRadio(), network: network);
      vm.nearby = owner;
      addTearDown(vm.dispose);
      addTearDown(settings.dispose);
      await _pump(tester, vm, settings);
      await tester.tap(find.byTooltip('Temporary hotspot'));
      await tester.pumpAndSettle();
      expect(network.lease, isNull);
      await tester.tap(find.text('Create hotspot'));
      await tester.pumpAndSettle();
      expect(find.text('Test network'), findsOneWidget);
      expect(find.text('fixture-only'), findsNothing);
      await tester.tap(find.text('Show password'));
      await tester.pump();
      expect(find.text('fixture-only'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.text('fixture-only'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Hotspot on'), findsOneWidget);
      expect(find.text('Test network'), findsNothing);
      await tester.tap(find.text('Hotspot on'));
      await tester.pumpAndSettle();
      expect(find.text('fixture-only'), findsNothing);
      vm.messages.add(
        _message('paired').copyWith(status: LanTransferStatus.transferring),
      );
      await tester.pump(const Duration(minutes: 10));
      expect(network.lease, isNotNull);
      vm.messages.clear();
      await tester.pump(const Duration(minutes: 10));
      expect(network.lease, isNull);
      await tester.tap(find.text('Create hotspot'));
      await tester.pumpAndSettle();
      expect(network.lease, isNotNull);
      await tester.tap(find.text('Stop hotspot'));
      await tester.pumpAndSettle();
      expect(network.lease, isNull);
      await tester.tap(find.text('Create hotspot'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Hotspot unavailable'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      // Stream.empty cancellation schedules completion on the root zone.
      final closed = owner.close();
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      await closed;
    },
  );
  testWidgets(
    'device page offers termination while its invitation is connecting',
    (tester) async {
      final vm = _ViewModel();
      final settings = _Settings();
      addTearDown(vm.dispose);
      addTearDown(settings.dispose);
      await _pump(tester, vm, settings);
      vm.startConnecting('new');
      await tester.pump();
      await tester.tap(find.text('New phone'));
      expect(vm.pairingRequests, isEmpty);
      expect(find.text('Connecting…'), findsOneWidget);
      await tester.tap(find.text('Terminate'));
      await tester.pump();
      expect(vm.cancelled, ['new']);
      expect(find.text('Connecting…'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'history keeps existing sessions and deletion separate from unpair',
    (tester) async {
      final vm = _ViewModel();
      final settings = _Settings();
      addTearDown(vm.dispose);
      addTearDown(settings.dispose);
      vm.messages.addAll([
        _message('paired', route: NetworkRouteType.quicDirect),
        _message(
          'archived',
          incoming: true,
          alias: 'Archived phone',
          route: NetworkRouteType.relay,
        ),
        _message('outgoing', alias: 'Test Device'),
        _message('named', alias: 'Named peer'),
        _message('new'),
        _message(''),
      ]);
      await _pump(tester, vm, settings);
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Archived phone'), findsOneWidget);
      expect(find.text('Device'), findsOneWidget);
      expect(find.text('Named peer'), findsOneWidget);
      expect(find.textContaining('Direct'), findsOneWidget);
      await tester.tap(find.text('Archived phone'));
      await tester.pump();
      expect(find.text('Offline'), findsWidgets);
      await tester.tap(find.text('New phone'));
      await tester.pump();
      expect(vm.pairingRequests, ['new']);
      final phoneCard = find.ancestor(
        of: find.text('Phone'),
        matching: find.byType(AppSectionCard),
      );
      await tester.tap(
        find.descendant(
          of: phoneCard,
          matching: find.byIcon(Icons.expand_more_rounded),
        ),
      );
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: phoneCard,
          matching: find.byIcon(Icons.close_rounded),
        ),
      );
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: phoneCard,
          matching: find.byIcon(Icons.expand_more_rounded),
        ),
      );
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: phoneCard,
          matching: find.byIcon(Icons.delete_forever_rounded),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(vm.clearedChats, isEmpty);
      await tester.tap(
        find.descendant(
          of: phoneCard,
          matching: find.byIcon(Icons.delete_forever_rounded),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(vm.clearedChats, ['paired']);
      expect(vm.forgotten, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'page long press confirms unpair and removes the selected device only',
    (tester) async {
      final vm = _ViewModel();
      final settings = _Settings();
      addTearDown(vm.dispose);
      addTearDown(settings.dispose);
      await _pump(tester, vm, settings);
      expect(find.text('Phone'), findsOneWidget);
      expect(find.text('Offline'), findsOneWidget);
      await tester.longPress(find.text('Phone'));
      await tester.pumpAndSettle();
      expect(find.text('Unpair this device?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(vm.forgotten, isEmpty);
      await tester.longPress(find.text('Phone'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unpair'));
      await tester.pumpAndSettle();
      expect(vm.forgotten, ['paired']);
      expect(find.text('Phone'), findsNothing);
      expect(find.text('New phone'), findsOneWidget);
      await tester.tap(find.text('New phone'));
      await tester.pump();
      expect(vm.pairingRequests, ['new']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'failed unpair preserves the card and displays a recoverable message',
    (tester) async {
      final vm = _ViewModel()..failUnpair = true;
      final settings = _Settings();
      addTearDown(vm.dispose);
      addTearDown(settings.dispose);
      await _pump(tester, vm, settings);
      await tester.tap(find.byIcon(Icons.more_horiz_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unpair'));
      await tester.pumpAndSettle();
      expect(find.text('Phone'), findsOneWidget);
      expect(find.text('Unable to unpair. Try again.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('empty list scanning and stopped layouts remain usable', (
    tester,
  ) async {
    final vm = _ViewModel()
      ..peers.clear()
      ..isScanning = false
      ..failScan = true
      ..lastScanError = const NetworkError(
        code: NetworkErrorCode.ioError,
        message: 'Scan unavailable',
        operation: NetworkOperation.startDiscovery,
      );
    final settings = _Settings();
    addTearDown(vm.dispose);
    addTearDown(settings.dispose);
    await _pump(tester, vm, settings);
    expect(find.text('Rescan'), findsOneWidget);
    vm.failScan = false;
    await tester.tap(find.text('Rescan'));
    await tester.pump();
    expect(vm.startCalls, 2);
    await tester.tap(find.byIcon(Icons.sync_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Radar stopped'), findsWidgets);
    await tester.tap(find.byIcon(Icons.refresh_rounded));
    await tester.pump();
    expect(find.byType(AppLoadingIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'address refresh keeps the current choices on failure and allows retry',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(540, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final vm = _ViewModel()..ambiguousWebShare = true;
      final settings = _Settings();
      addTearDown(vm.dispose);
      addTearDown(settings.dispose);
      await _pump(tester, vm, settings);
      await tester.tap(find.byIcon(Icons.qr_code_outlined));
      await tester.pumpAndSettle();

      final refreshButton = find
          .byWidgetPredicate(
            (widget) => widget is IconButton && widget.tooltip == 'Refresh',
          )
          .hitTestable();
      final failedRefresh = Completer<Map<String, String>>();
      vm.pendingAddressRefresh = failedRefresh.future;
      await tester.tap(refreshButton);
      await tester.pump();
      expect(tester.widget<IconButton>(refreshButton).onPressed, isNull);
      failedRefresh.completeError(StateError('fixture refresh failure'));
      await tester.pumpAndSettle();
      expect(find.text('192.0.2.8'), findsOneWidget);
      expect(tester.widget<IconButton>(refreshButton).onPressed, isNotNull);

      vm.pendingAddressRefresh = Future.value({'192.0.2.10': 'wlan1'});
      await tester.tap(refreshButton);
      await tester.pumpAndSettle();
      expect(find.text('192.0.2.8'), findsNothing);
      expect(find.text('192.0.2.10'), findsOneWidget);
      await tester.tap(find.text('192.0.2.10'));
      await tester.pumpAndSettle();
      expect(vm.addressOverrides, ['192.0.2.10']);
      expect(vm.webShareStarts, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );

  testWidgets(
    'web share opens the address picker when several LAN addresses match',
    (tester) async {
      final vm = _ViewModel()..ambiguousWebShare = true;
      final settings = _Settings();
      addTearDown(vm.dispose);
      addTearDown(settings.dispose);
      await _pump(tester, vm, settings);

      await tester.tap(find.byIcon(Icons.qr_code_outlined));
      await tester.pumpAndSettle();

      expect(find.text('Select LAN IP Address'), findsOneWidget);
      expect(find.text('192.0.2.8'), findsOneWidget);
      expect(find.text('192.0.2.9'), findsOneWidget);
      expect(
        find.text('Multiple LAN addresses detected. Select one manually.'),
        findsNothing,
      );

      await tester.tap(find.text('Automatic'));
      await tester.pumpAndSettle();
      expect(find.text('Select LAN IP Address'), findsOneWidget);
      expect(vm.addressOverrides, [null]);
      expect(vm.webShareStarts, 1);

      await tester.tap(find.text('192.0.2.9'));
      await tester.pump();
      await tester.pump();

      expect(vm.addressOverrides, [null, '192.0.2.9']);
      expect(vm.webShareStarts, 2);
      expect(
        find.textContaining('https://192.0.2.9:53319/share'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

Future<void> _pump(
  WidgetTester tester,
  _ViewModel vm,
  _Settings settings,
) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<LanShareViewModel>.value(value: vm),
        ListenableProvider<LanShareSettingsPort>.value(value: settings),
      ],
      child: const MaterialApp(home: LanShareScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

final class _Strings extends Fake implements LanShareStrings {
  @override
  bool get isEnglish => true;
  @override
  String get cancel => 'Cancel';
  @override
  String get delete => 'Delete';
  @override
  String get lanShareClearChatHistory => 'Clear chat history';
  @override
  String get lanRouteDirect => 'Direct';
  @override
  String get lanRouteRelay => 'Relay';
  @override
  String get lanShare => 'Share';
  @override
  String get lanShareDeviceList => 'Devices';
  @override
  String get lanShareTransferHistory => 'History';
  @override
  String get lanShareOnline => 'Online';
  @override
  String get lanShareOffline => 'Offline';
  @override
  String get lanShareNoDevices => 'No devices';
  @override
  String get lanShareRadarStoppedHint => 'Radar stopped';
  @override
  dynamic noSuchMethod(Invocation invocation) => '';
}

final class _Settings extends ChangeNotifier implements LanShareSettingsPort {
  @override
  final LanShareStrings strings = _Strings();
  @override
  bool get isEnglish => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// In-memory foreground radio.
class _PanelRadio implements LanShareNearbyDiscoveryPort {
  final eventsController = StreamController<Uint8List>.broadcast(sync: true);

  /// Provide synthetic discoveries.
  @override
  Stream<Uint8List> get events => eventsController.stream;

  /// No system permissions in widget tests.
  @override
  Future<void> start(Uint8List descriptor) async {}

  /// No retained handles.
  @override
  Future<void> stop() async {}

  /// Shutdown after the last screen unmounts.
  @override
  Future<void> close() => eventsController.close();
}

/// Isolated hotspot reservation.
class _Hotspot implements LanShareNearbyNetworkPort {
  /// Simulate the system returning a temporary network.
  @override
  Future<NearbyNetworkLease> create(int id) async {
    if (id > 2) throw NearbyIssue.unavailable;
    return NearbyNetworkLease(id, 'Test network', 'fixture-only');
  }

  /// No external network to dispose.
  @override
  Future<void> release(int id) async {}

  /// No platform interruptions for this user action test.
  @override
  Stream<int> get interruptions => const Stream.empty();
}

/// Unused platform calls must fail this test.
class _IdleRadio extends Fake implements LanShareNearbyDiscoveryPort {
  /// No hardware was acquired.
  @override
  Future<void> close() async {}
}

final class _ViewModel extends ChangeNotifier implements LanShareViewModel {
  @override
  LanNearbyCoordinator? nearby;
  final Set<String> connecting = {};
  final List<String> cancelled = [];
  void startConnecting(String peerId) {
    connecting.add(peerId);
    notifyListeners();
  }

  @override
  bool isPairingConnecting(String peerId) => connecting.contains(peerId);
  @override
  void cancelPairingConnection(String peerId) {
    cancelled.add(peerId);
    connecting.remove(peerId);
    notifyListeners();
  }

  final List<LanPeerViewState> peers = [
    LanPeerViewState(
      trust: LanPeerTrustRecord(
        deviceId: 'paired',
        certificateFingerprint: 'a' * 64,
        inboundAccessToken: 'inbound',
        outboundAccessToken: 'outbound',
        x25519PublicKey: Uint8List(32),
        networkIdentityPublicKey: Uint8List(32),
        origin: PeerTrustOrigin.localPin,
        authorization: const PeerRouteAuthorization(
          localDirect: true,
          relay: false,
        ),
        createdAt: DateTime.utc(2026),
      ),
      savedAlias: 'Phone',
      lastOnlineAt: DateTime.utc(2026),
    ),
    LanPeerViewState(
      discovery: LanDiscoveredPeer(
        deviceId: 'new',
        alias: 'New phone',
        ip: '192.0.2.5',
        controlPort: 53317,
        os: 'android',
        lastSeen: DateTime.utc(2026),
      ),
    ),
  ];
  final List<String> forgotten = [];
  final List<String> pairingRequests = [];
  final List<String> clearedChats = [];
  final List<LanMessage> messages = [];
  bool failUnpair = false;
  bool failScan = false;
  @override
  NetworkError? lastScanError;
  int startCalls = 0;
  @override
  bool isScanning = true;
  @override
  List<LanPeerViewState> get peerStates => peers;
  @override
  List<LanMessage> get history => messages;
  @override
  LanPeerViewState? peerStateFor(String id) {
    for (final peer in peers) {
      if (peer.peerId == id) return peer;
    }
    return null;
  }

  @override
  bool isDeviceConnected(String id) => peerStateFor(id)?.isOnline == true;
  @override
  Future<bool> isDevicePaired(String id) async =>
      peerStateFor(id)?.isTrusted == true;
  @override
  Future<void> clearChatHistory(String id) async {
    clearedChats.add(id);
    messages.removeWhere(
      (message) =>
          (message.isIncoming ? message.senderId : message.receiverId) == id,
    );
    notifyListeners();
  }

  @override
  LanDiscoveryService get discoveryService => _discovery;
  final _discovery = FakeLanDiscoveryService();
  bool ambiguousWebShare = false;
  bool webShareActive = false;
  String? shareUrl;
  int webShareStarts = 0;
  final List<String?> addressOverrides = [];
  LanShareLocalAddressSelectionResult? selectionResult;
  final _pendingInterfaces = Completer<Map<String, String>>();
  Future<Map<String, String>>? pendingAddressRefresh;

  @override
  bool get isWebShareActive => webShareActive;
  @override
  String? get webShareUrl => shareUrl;
  @override
  String? get customIp =>
      addressOverrides.isEmpty ? null : addressOverrides.last;
  @override
  LanShareLocalAddressSelectionResult? get webShareAddressSelectionResult =>
      selectionResult;
  @override
  String? get webShareAddressSelectionMessage =>
      selectionResult is LanShareLocalAddressAmbiguous
      ? 'Multiple LAN addresses detected. Select one manually.'
      : null;
  @override
  Future<Map<String, String>> localIpInterfaces() =>
      pendingAddressRefresh ?? _pendingInterfaces.future;
  @override
  LanSecurityService get securityService => FakeLanSecurityService();
  @override
  Future<NetworkResult<void>> toggleWebShare() async {
    webShareStarts++;
    if (ambiguousWebShare && customIp == null) {
      selectionResult = LanShareLocalAddressAmbiguous(const [
        LanShareLocalIpv4Candidate(
          address: '192.0.2.8',
          interfaceName: 'wlan0',
          interfaceIndex: 1,
        ),
        LanShareLocalIpv4Candidate(
          address: '192.0.2.9',
          interfaceName: 'rmnet0',
          interfaceIndex: 2,
        ),
      ]);
      notifyListeners();
      return const NetworkFailure(
        NetworkError(
          code: NetworkErrorCode.configuration,
          message: 'ambiguous',
          operation: NetworkOperation.startWebShare,
        ),
      );
    }
    webShareActive = true;
    shareUrl = 'https://${customIp ?? '192.0.2.8'}:53319/share';
    selectionResult = null;
    notifyListeners();
    return const NetworkSuccess(null);
  }

  @override
  Future<NetworkResult<void>> updateWebShareAddressOverride(String? ip) async {
    addressOverrides.add(ip);
    notifyListeners();
    if (ip == null) {
      return const NetworkFailure(
        NetworkError(
          code: NetworkErrorCode.configuration,
          message: 'ambiguous',
          operation: NetworkOperation.startWebShare,
        ),
      );
    }
    return const NetworkSuccess(null);
  }

  @override
  LanShareSettingsPort get appSettings => _Settings();
  @override
  Future<NetworkResult<void>> startScanning() async {
    startCalls++;
    if (failScan) return NetworkFailure(lastScanError!);
    lastScanError = null;
    isScanning = true;
    notifyListeners();
    return const NetworkSuccess(null);
  }

  @override
  Future<NetworkResult<void>> stopScanning() async {
    isScanning = false;
    notifyListeners();
    return const NetworkSuccess(null);
  }

  @override
  Future<NetworkResult<void>> requestPairing(LanDiscoveredPeer peer) async {
    pairingRequests.add(peer.deviceId);
    return const NetworkSuccess(null);
  }

  @override
  Future<NetworkResult<void>> forgetDevice(String id) async {
    if (failUnpair) {
      return const NetworkFailure(
        NetworkError(
          code: NetworkErrorCode.ioError,
          message: 'Unpair failed',
          operation: NetworkOperation.removePeer,
        ),
      );
    }
    forgotten.add(id);
    peers.removeWhere((peer) => peer.peerId == id);
    notifyListeners();
    return const NetworkSuccess(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LanMessage _message(
  String otherId, {
  bool incoming = false,
  String alias = 'Local',
  NetworkRouteType? route,
}) => LanMessage(
  id: 'message-$otherId',
  senderId: incoming ? otherId : 'test-device',
  senderAlias: alias,
  receiverId: incoming ? 'test-device' : otherId,
  payloadType: LanPayloadType.text,
  textContent: 'hello',
  routeType: route,
  createdAt: DateTime.utc(2026, 10, 12),
  isIncoming: incoming,
);
