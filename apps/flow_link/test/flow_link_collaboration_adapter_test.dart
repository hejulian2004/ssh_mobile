// Tests for Flow Link's collaboration adapter conversions, backend, clipboard
// transport, and controller lifecycle.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_core/app_core.dart';
import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:drift/native.dart';
import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_lan_share/feature_lan_share.dart' as lan;
import 'package:flow_link/app/input_app_collaboration_adapter.dart';
import 'package:flow_link/app/input_app_identity.dart';
import 'package:flow_link/app/input_app_runtime.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_sdk/network_sdk.dart';
import 'package:network_transport/network_transport.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'flow_link_settings_test.dart';

final class _FakeStorage implements FlutterSecureStorage {
  final Map<String, String> values = <String, String>{};

  /// Handles unstubbed members on this test double.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    final key = invocation.namedArguments[#key] as String?;
    return switch (invocation.memberName) {
      #read => Future<String?>.value(key == null ? null : values[key]),
      #write => Future<void>.sync(() {
        final value = invocation.namedArguments[#value] as String?;
        if (key != null && value != null) values[key] = value;
      }),
      #delete => Future<void>.sync(() {
        if (key != null) values.remove(key);
      }),
      _ => throw UnimplementedError('Unexpected call: $invocation'),
    };
  }
}

final class _FakeInputGateway
    implements NetworkCommandGateway, NetworkInputSharingGateway {
  final _events = StreamController<Uint8List>.broadcast();

  /// Test helper for `events`.
  @override
  Stream<Uint8List> get events => _events.stream;

  /// Test helper for `sendCommand`.
  @override
  TransportOperationStatus sendCommand(Uint8List command) =>
      TransportOperationStatus.success;

  /// Test helper for `createInputLease`.
  @override
  NetworkInputLease? createInputLease(String peerId, Uint8List pinnedKeys) =>
      null;

  /// Test helper for `close`.
  Future<void> close() => _events.close();
}

final class _FakeRuntime implements NetworkRuntime {
  final gateway = _FakeInputGateway();

  /// Test helper for `ensureCapability`.
  @override
  Future<void> ensureCapability(NetworkCapability capability) async {}

  /// Test helper for `openCommandGateway`.
  @override
  Future<NetworkCommandGateway> openCommandGateway() async => gateway;

  /// Test helper for `dispose`.
  @override
  Future<void> dispose() => gateway.close();

  /// Test helper for `diagnostics`.
  @override
  NetworkRuntimeDiagnostics get diagnostics => NetworkRuntimeDiagnostics(
    state: NetworkRuntimeState.ready,
    activeConnections: 0,
    nativeHandles: 0,
    readyCapabilities: const [NetworkCapability.runtime],
  );

  /// Handles unstubbed members on this test double.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _NoopExecutor implements SdkRequestExecutor {
  /// Test helper for `execute`.
  @override
  Future<SdkResponse> execute(SdkRequest request) async =>
      SdkResponse(statusCode: 503, headers: const {}, body: Uint8List(0));
}

/// Runs the test suite.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(
      dis.DesktopInputSharingChannel.channel,
      null,
    );
  });

  test('converts every layout, phase, and result variant explicitly', () {
    for (final edge in CollaborationEdge.values) {
      for (final shortcuts in CollaborationShortcuts.values) {
        for (final mapping in CollaborationEdgeMapping.values) {
          final ui = CollaborationLayout(
            displayId: 'd1',
            edge: edge,
            span: (low: 0, high: 65535),
            options: (
              shortcuts: shortcuts,
              syncClipboard: true,
              pollingRateHz: 250,
              edgeMapping: mapping,
            ),
          );
          final roundTripped = toUiLayout(toPluginLayout(ui));
          expect(roundTripped.edge, edge);
          expect(roundTripped.shortcuts, shortcuts);
          expect(roundTripped.edgeMapping, mapping);
          expect(roundTripped.pollingRateHz, 250);
        }
      }
    }

    expect(
      dis.InputSharingPhase.values.map(toUiPhase).toList(),
      CollaborationPhase.values,
    );
    expect(
      dis.InputSharingResult.values.map(toUiResult).toList(),
      CollaborationResult.values,
    );
  });

  test(
    'backend, clipboard transport, and controller handle full lifecycle',
    () async {
      SharedPreferences.setMockInitialValues({'flow_link.has_grant': false});
      final dir = await Directory.systemTemp.createTemp('flow-link-collab-');
      addTearDown(() => dir.delete(recursive: true));
      messenger.setMockMethodCallHandler(
        dis.DesktopInputSharingChannel.channel,
        (call) async => switch (call.method) {
          'permitted' => true,
          'missingPermissions' => <String>[],
          'requestPermission' => true,
          'displays' => [
            {'id': 'main', 'label': 'Main', 'primary': true},
          ],
          _ => null,
        },
      );

      final storage = _FakeStorage();
      final netRuntime = _FakeRuntime();
      final runtime = await InputAppRuntime.open(
        core: InputAppCoreDeps(
          logger: AppLoggerImpl(),
          networkRuntime: netRuntime,
          module: lan.LanShareModule(
            receiverEnabled: false,
            databaseFactory: () =>
                lan.LanShareDatabase.forTesting(NativeDatabase.memory()),
          ),
        ),
        storage: InputAppStorageDeps(
          secrets: MemoryInputSecretStore(),
          identity: InputAppIdentity(secureStorage: storage),
          receiveDirectory: dir.path,
          grantStore: dis.DesktopInputSharingGrantStore(
            storageKey: flowLinkAppIdentity.grantStorageKey,
            presencePrefKey: flowLinkAppIdentity.grantPresencePrefKey,
            storage: storage,
          ),
        ),
        options: InputAppOpenOptions(
          executor: _NoopExecutor(),
          configureFacade: false,
        ),
      );
      addTearDown(runtime.dispose);

      final coordinator = runtime.module.coordinator;
      final grantStore = dis.DesktopInputSharingGrantStore(
        storageKey: flowLinkAppIdentity.grantStorageKey,
        presencePrefKey: flowLinkAppIdentity.grantPresencePrefKey,
        storage: storage,
      );
      final backend = FlowLinkInputBackend(
        settings: runtime.settings,
        lanCoordinator: coordinator,
        networkRuntime: netRuntime,
        grantStore: grantStore,
      );
      expect(backend.priority, dis.InputSharingRoute.lanFirst);
      expect(backend.autoConnect, isTrue);
      expect(backend.pairingChanges.isBroadcast, isTrue);
      expect(backend.peerDiscoveries.isBroadcast, isTrue);
      await backend.probeDiscovery();
      await backend.setKeepAliveState(active: true, reconnecting: false);
      expect(await backend.load(), isNull);
      await backend.save('grant-json');
      expect(await backend.load(), 'grant-json');
      expect(await backend.pairing('peer', activate: false), isNull);
      expect(await backend.prepareDirect('peer', 'p'), isFalse);
      expect(await backend.permitted(), isTrue);
      expect(await backend.missingPermissions(), isEmpty);
      expect(await backend.requestPermission('listen'), isTrue);
      expect(await backend.displays(), hasLength(1));
      expect(
        await backend.attach(
          'peer',
          'p',
          const dis.InputSharingLayout(
            displayId: 'main',
            edge: dis.InputSharingEdge.right,
          ),
        ),
        isNull,
      );

      final transport = FlowLinkClipboardTransport(coordinator);
      expect(transport.incomingText.isBroadcast, isTrue);
      expect(transport.incomingMedia.isBroadcast, isTrue);
      expect(transport.incomingDragOffers.isBroadcast, isTrue);
      expect(await transport.sendText('p', 'hi'), isFalse);
      expect(await transport.sendImage('p', Uint8List.fromList([1])), isFalse);
      expect(await transport.sendFiles('p', const ['/tmp/a']), isFalse);
      expect(await transport.sendDragOffer('p', const ['/tmp/a']), isFalse);
      expect(
        await transport.fetchDragOfferFile(
          offerId: 'o',
          fileIndex: 0,
          targetPath: '/tmp/b',
        ),
        isFalse,
      );

      final controller = runtime.collaboration;
      await controller.restore();
      expect(controller.phaseFor('peer'), CollaborationPhase.off);
      expect(controller.reconnectingFor('peer'), isFalse);
      expect(controller.bluetoothEnabled, isFalse);
      final snapshot = await controller.settings('peer');
      expect(snapshot.authorized, isFalse);
      expect(await controller.requestPermission('listen'), isTrue);

      const layout = CollaborationLayout(
        displayId: 'main',
        edge: CollaborationEdge.right,
      );
      expect(
        await controller.authorize('peer', layout),
        CollaborationResult.trust,
      );
      expect(await controller.start('peer', layout), CollaborationResult.trust);
      expect(
        await controller.pairAndStart('peer', layout),
        CollaborationResult.trust,
      );
      await controller.stop('peer');
      await controller.revoke('peer');

      await runtime.settings.setAutoConnect(false);
      await runtime.settings.setRoutePriority(dis.InputSharingRoute.lanOnly);
      await controller.close();
      await controller.close();
      expect(coordinator.onInputLayout, isNull);
    },
  );
}
