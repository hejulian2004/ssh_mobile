part of 'lan_receiver_coordinator_test.dart';

void _registerReceiverObservationTests() {
  test('incoming offer stream survives facade recreation', () async {
    final trustStore = LanPeerTrustStore();
    await trustStore.save(_trustRecord('peer-a'));
    final database = LanShareDatabase.forTesting(NativeDatabase.memory());
    final settings = FakeLanShareSettings();
    final firstFacade = FakeLanShareNetworkService();
    final secondFacade = FakeLanShareNetworkService();
    final coordinator = LanReceiverCoordinator(
      appSettings: settings,
      logger: FakeLanShareLogger(),
      dataProtection: FakeLanShareDataProtection(),
      networkIdentity: FakeLanShareIdentity(),
      networkAccess: FakeLanShareNetworkAccessPort(
        networkFacades: <NetworkFacade>[firstFacade, secondFacade],
      ),
      bootstrapClient: FakeLanShareBootstrapClient(),
      historyRepository: LanShareHistoryRepository(database),
      networkRuntime: FakeLanShareNetworkRuntime(),
      peerTrustStore: trustStore,
      transferServiceOverride: FakeLanTransferService(),
      discoveryServiceOverride: FakeLanDiscoveryService(),
    );
    final offers = <IncomingTransferOffer>[];
    final subscription = coordinator.nativeIncomingTransferOffers.listen(
      offers.add,
    );

    await coordinator.ensureInitialized();
    firstFacade.emitEvent(_offer('first'));
    await Future<void>.delayed(Duration.zero);
    await coordinator.deactivateReceiver();
    await coordinator.activateReceiver();
    secondFacade.emitEvent(_offer('second'));
    await Future<void>.delayed(Duration.zero);

    expect(offers.map((offer) => offer.transferId), <String>[
      'first',
      'second',
    ]);

    await subscription.cancel();
    await coordinator.close();
    await trustStore.dispose();
    settings.dispose();
    await database.dispose();
  });

  test(
    'inputSharingPeerDiscovered emits on new, changed, and returning peers',
    () async {
      final database = LanShareDatabase.forTesting(NativeDatabase.memory());
      final settings = FakeLanShareSettings();
      final discovery = FakeLanDiscoveryService();
      final coordinator = LanReceiverCoordinator(
        appSettings: settings,
        logger: FakeLanShareLogger(),
        dataProtection: FakeLanShareDataProtection(),
        networkIdentity: FakeLanShareIdentity(),
        networkAccess: FakeLanShareNetworkAccessPort(
          networkFacades: <NetworkFacade>[FakeLanShareNetworkService()],
        ),
        bootstrapClient: FakeLanShareBootstrapClient(),
        historyRepository: LanShareHistoryRepository(database),
        networkRuntime: FakeLanShareNetworkRuntime(),
        transferServiceOverride: FakeLanTransferService(),
        discoveryServiceOverride: discovery,
      );
      final discovered = <String>[];
      var streamDone = false;
      final sub = coordinator.inputSharingPeerDiscovered.listen(
        discovered.add,
        onDone: () => streamDone = true,
      );

      await coordinator.ensureInitialized();
      final peerA = LanDiscoveredPeer(
        deviceId: 'peer-a',
        alias: 'Desktop',
        ip: '192.168.1.10',
        controlPort: 53317,
        advertisedNativePort: 41000,
        os: 'windows',
        lastSeen: DateTime.utc(2026),
      );
      discovery.emitDiscoveredPeers([peerA]);
      await Future<void>.delayed(Duration.zero);
      // Duplicate heartbeat with identical endpoint must not re-emit.
      discovery.emitDiscoveredPeers([
        peerA.copyWith(lastSeen: DateTime.utc(2026, 1, 2)),
      ]);
      await Future<void>.delayed(Duration.zero);
      // Endpoint change emits again.
      discovery.emitDiscoveredPeers([peerA.copyWith(ip: '192.168.1.25')]);
      await Future<void>.delayed(Duration.zero);
      // Peer going away clears cache so returning with the same IP emits again.
      discovery.emitDiscoveredPeers(const []);
      await Future<void>.delayed(Duration.zero);
      discovery.emitDiscoveredPeers([peerA.copyWith(ip: '192.168.1.25')]);
      await Future<void>.delayed(Duration.zero);

      expect(discovered, ['peer-a', 'peer-a', 'peer-a']);
      await coordinator.probeInputSharingPeers();
      expect(discovery.probeCalls, 1);
      await coordinator.close();
      expect(streamDone, isTrue);

      await sub.cancel();
      settings.dispose();
      await database.dispose();
    },
  );
}
