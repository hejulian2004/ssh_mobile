import 'dart:async';

import 'package:app_core/app_core.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_sdk/network_sdk.dart';
import 'package:realtime_media/realtime_media.dart';
import 'package:realtime_media_windows/realtime_media_windows.dart';
import 'package:ssh_mobile/app/navigation/app_route_contributions.dart';
import 'package:ssh_mobile/app/realtime_media_feature_adapters.dart';
import 'package:ssh_mobile/app/screen_share_codec_mode_picker.dart';
import 'package:ssh_mobile/app/screen_share_outgoing_adapter.dart';
import 'package:ssh_mobile/app/screen_share_peer_arbitration.dart';
import 'package:ssh_mobile/app/screen_share_route_scope.dart';

import '../../../../test/support/await_widget_shutdown.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const sourceChannel = MethodChannel('ssh_mobile/realtime_media/windows');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _OutgoingShare share;

  setUp(() {
    share = _OutgoingShare();
    messenger.setMockMethodCallHandler(sourceChannel, (call) async {
      expect(call.method, 'listSources');
      return [
        {'id': 'display:1', 'kind': 'display', 'width': 16384, 'height': 1080},
        {'id': 'window:2', 'kind': 'window', 'label': ' ${'a' * 125} '},
        {'id': 'window:3', 'kind': 'window', 'label': ' Console '},
      ];
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(sourceChannel, null);
  });

  void widgetCase(String description, WidgetTesterCallback body) {
    testWidgets(description, (tester) async {
      try {
        await body(tester);
      } finally {
        await awaitWidgetShutdown(tester, share.entry.close());
      }
    });
  }

  test(
    'requires platform support and permits only a trusted online sender target',
    () async {
      final platform = debugDefaultTargetPlatformOverride;
      try {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        expect(share.entry.canShareWith(_peer), isFalse);
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        expect(share.entry.canShareWith(_peer), isTrue);
        expect(share.entry.canShareWith(_local), isFalse);
        expect(share.entry.canReceiveScreenShareFrom(_local), isFalse);
        expect(share.entry.canShareWith('offline'), isFalse);
        expect(share.entry.canReceiveScreenShareFrom('offline'), isTrue);
        expect(share.entry.canReceiveScreenShareFrom('untrusted'), isFalse);
        await expectLater(
          share.entry.startScreenShare('offline'),
          throwsStateError,
        );
        await expectLater(
          share.entry.startScreenShare(_peer),
          throwsStateError,
        );
        await share.entry.close();
        expect(share.entry.canShareWith(_peer), isFalse);
        expect(share.entry.canReceiveScreenShareFrom(_peer), isFalse);
      } finally {
        debugDefaultTargetPlatformOverride = platform;
      }
    },
  );

  widgetCase(
    'source selection sanitizes metadata and hands the session to App ownership',
    (tester) async {
      await share.mount(tester);
      final start = share.entry.startScreenShare(_peer);
      await tester.pumpAndSettle();
      final picker = tester.widget<AppScreenShareSourcePicker>(
        find.byType(AppScreenShareSourcePicker),
      );
      expect(picker.options.map((source) => source.label), [
        'Display',
        '${'a' * 117}...',
        'Console',
      ]);
      expect(picker.options.first.width, 16384);
      expect(picker.options.first.height, 1080);
      expect(picker.options.last.width, 0);
      expect(
        picker.options.map((source) => source.opaqueId).toSet(),
        hasLength(3),
      );
      await share.entry.startScreenShare(_peer);
      await share.select(tester, 'Display');

      expect(share.appRouteArguments?.source?.id.value, 'display:1');
      expect(share.appRouteArguments?.localPeerId, _local);
      expect(share.appRouteArguments?.session, same(share.client.session));
      expect(share.appRouteArguments?.mode, AppScreenShareRouteMode.send);
      expect(
        share.appRouteArguments?.codecMode,
        RealtimeMediaCodecMode.automatic,
      );
      expect(share.appRouteArguments?.startOutgoing, isTrue);
      expect(share.prepared, [_peer]);
      expect(share.client.session.started, 1);
      final operation = share.entry.sessions.current;
      expect(operation, isNotNull);

      share.key.currentState!.pop();
      await tester.pumpAndSettle();
      await start;
      expect(share.entry.sessions.current, same(operation));
      expect(share.client.session.stopped, 0);
      expect(share.client.released, isEmpty);

      await awaitWidgetShutdown(tester, share.entry.close());
      expect(share.client.session.stopped, 1);
      expect(share.client.released, [share.client.session]);
    },
  );

  widgetCase('cancelling the picker leaves the borrowed owners usable', (
    tester,
  ) async {
    final sessions = AppScreenShareSessions();
    final arbitration = AppScreenSharePeerArbitrationRegistry();
    final entry = share.makeEntry(arbitration: arbitration, sessions: sessions);
    await share.mount(tester);
    final start = entry.startScreenShare(_peer);
    await tester.pumpAndSettle();
    share.key.currentState!.pop();
    await tester.pumpAndSettle();
    await start;
    expect(share.prepared, isEmpty);
    expect(share.client.created, isEmpty);
    expect(sessions.current, isNull);
    entry.dispose();
    await entry.close();
    expect(
      arbitration.acquire(
        remotePeerId: _peer,
        initiatorPeerId: 'zz-fixture',
        operationId: 'next',
      ),
      isTrue,
    );
    await sessions.close();
    sessions.dispose();
    arbitration.dispose();
  });

  for (final failure in [
    'network not ready',
    'connection rejected',
    'session start rejected',
    'route missing',
    'owner closed',
  ]) {
    widgetCase('releases abandoned operations when $failure', (tester) async {
      await share.mount(tester, registerRoute: failure != 'route missing');
      if (failure == 'network not ready') share.prepare = (_) => null;
      if (failure == 'connection rejected') {
        share.prepare = (_) async => _failure('fixture connection rejection');
      }
      if (failure == 'session start rejected') {
        share.client.startResult = _failure('fixture session rejection');
      }
      if (failure == 'owner closed') await share.entry.sessions.close();
      final failureExpected = expectLater(
        share.entry.startScreenShare(_peer),
        throwsStateError,
      );
      await tester.pumpAndSettle();
      await share.select(tester, 'Display');
      await awaitWidgetShutdown(tester, failureExpected);
      final started =
          failure != 'network not ready' && failure != 'connection rejected';
      expect(share.client.created, hasLength(started ? 1 : 0));
      expect(share.client.released, share.client.created);
      if (started) expect(share.client.session.stopped, 1);
      expect(
        share.entry.arbitration.acquire(
          remotePeerId: _peer,
          initiatorPeerId: 'zz-fixture',
          operationId: 'retry',
        ),
        isTrue,
      );
    });
  }

  widgetCase('a superseded picker cannot start a session', (tester) async {
    await share.mount(tester);
    final failureExpected = expectLater(
      share.entry.startScreenShare(_peer),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('superseded'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      share.entry.arbitration.acquire(
        remotePeerId: _peer,
        initiatorPeerId: 'aa-fixture',
        operationId: 'incoming',
      ),
      isTrue,
    );
    await share.select(tester, 'Display');
    await failureExpected;
    expect(share.prepared, isEmpty);
    expect(share.client.created, isEmpty);
  });

  widgetCase('initial admission cannot displace a winning peer intent', (
    tester,
  ) async {
    await share.mount(tester);
    expect(
      share.entry.arbitration.acquire(
        remotePeerId: _peer,
        initiatorPeerId: 'aa-fixture',
        operationId: 'existing',
      ),
      isTrue,
    );
    await expectLater(
      share.entry.startScreenShare(_peer),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'Another screen-share operation is already active.',
        ),
      ),
    );
    expect(find.byType(AppScreenShareSourcePicker), findsNothing);
    expect(share.prepared, isEmpty);
  });

  widgetCase('unmounting during source enumeration abandons the picker', (
    tester,
  ) async {
    await share.mount(tester);
    final sources = Completer<List<Map<String, Object>>>();
    messenger.setMockMethodCallHandler(sourceChannel, (_) => sources.future);
    final start = share.entry.startScreenShare(_peer);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    sources.complete([
      {'id': 'display:1', 'kind': 'display'},
    ]);
    await awaitWidgetShutdown(tester, start);
    expect(find.byType(AppScreenShareSourcePicker), findsNothing);
    expect(share.prepared, isEmpty);
    expect(share.client.created, isEmpty);
  });

  widgetCase(
    'no capture sources and a missing navigator fail before preparing network',
    (tester) async {
      await expectLater(share.entry.startScreenShare(_peer), throwsStateError);
      await share.mount(tester);
      messenger.setMockMethodCallHandler(sourceChannel, (_) async => []);
      await expectLater(share.entry.startScreenShare(_peer), throwsStateError);
      expect(share.prepared, isEmpty);
      expect(share.client.created, isEmpty);
    },
  );
}

const _peer = 'peer-remote';
const _local = 'local-fixture';
const _success = SdkSuccess<void>(null);

SdkFailure<void> _failure(String message) => SdkFailure(
  NetworkError(
    code: NetworkErrorCode.ioError,
    message: message,
    operation: NetworkOperation.connect,
  ),
);

final class _OutgoingShare {
  _OutgoingShare() {
    entry = makeEntry();
  }

  final key = GlobalKey<NavigatorState>();
  final client = _RealtimeClient();
  final prepared = <String>[];
  Future<SdkResult<void>>? Function(String) prepare = (_) async => _success;
  late final ScreenShareEntryCoordinator entry;
  AppScreenShareRouteArguments? appRouteArguments;

  ScreenShareEntryCoordinator makeEntry({
    AppScreenSharePeerArbitrationRegistry? arbitration,
    AppScreenShareSessions? sessions,
  }) {
    final backend = WindowsRealtimeMediaBackend(
      endpointBackend: const _UnusedEndpoint(),
      platform: const MethodChannelWindowsRealtimeMediaPlatform(),
    );
    return ScreenShareEntryCoordinator.withDependencies(
      navigatorKey: key,
      dependencies: (
        localPeerId: () => _local,
        peerState: (id) =>
            (trusted: id != 'untrusted', online: id != 'offline'),
        preparePeer: (id) {
          prepared.add(id);
          return prepare(id);
        },
        client: client,
        resources: AppRealtimeMediaResources(
          backend: backend,
          sessionFactory: AppRealtimeMediaSessionFactory(backend: backend),
        ),
        logger: _TestLogger(),
      ),
      arbitration: arbitration,
      sessions: sessions,
    );
  }

  Future<void> mount(WidgetTester tester, {bool registerRoute = true}) =>
      tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          home: const Scaffold(body: Text('Home')),
          onGenerateRoute: registerRoute
              ? null
              : (_) => throw StateError('fixture route missing'),
          routes: {
            if (registerRoute)
              AppShellRouteNames.screenShare: (context) {
                appRouteArguments =
                    ModalRoute.of(context)!.settings.arguments
                        as AppScreenShareRouteArguments;
                return const Scaffold(body: Text('Consent'));
              },
          },
        ),
      );

  Future<void> select(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }
}

final class _RealtimeClient implements RealtimeClient {
  final created = <_RealtimeSession>[];
  final released = <RealtimeSession>[];
  _RealtimeSession get session => created.single;
  SdkResult<void> startResult = _success;

  @override
  RealtimeSession createSession({
    required String realtimeId,
    required String peerId,
  }) {
    final session = _RealtimeSession(
      RealtimeSessionToken(
        realtimeId: realtimeId,
        peerId: peerId,
        generation: 1,
      ),
      startResult,
    );
    created.add(session);
    return session;
  }

  @override
  Future<void> releaseSession(RealtimeSession session) async {
    released.add(session);
    await (session as _RealtimeSession).close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _RealtimeSession implements RealtimeSession {
  _RealtimeSession(this.mediaToken, this.startResult);

  @override
  final RealtimeSessionToken mediaToken;
  final SdkResult<void> startResult;
  Future<void> close() async {
    await Future.wait([
      _consentEvents.close(),
      _snapshots.close(),
      _applicationData.close(),
      _applicationChannelEvents.close(),
    ]);
  }

  int started = 0;
  int stopped = 0;
  final _consentEvents = StreamController<RealtimeConsent>.broadcast();
  final _snapshots = StreamController<RealtimeSnapshot>.broadcast();
  final _applicationData = StreamController<Uint8List>.broadcast();
  final _applicationChannelEvents = StreamController<bool>.broadcast();

  @override
  String get peerId => mediaToken.peerId;
  @override
  String get realtimeId => mediaToken.realtimeId;
  @override
  String get sharedSessionInstanceId => realtimeId;
  @override
  int get generation => mediaToken.generation;
  @override
  int get revision => 1;
  @override
  RealtimeSnapshot? get currentSnapshot => null;
  @override
  RealtimeSessionState get state => stopped > 0
      ? RealtimeSessionState.stopped
      : RealtimeSessionState.connected;
  @override
  Stream<RealtimeConsent> get consentEvents => _consentEvents.stream;
  @override
  Stream<RealtimeSnapshot> get snapshots => _snapshots.stream;
  @override
  Stream<Uint8List> get applicationData => _applicationData.stream;
  @override
  bool get applicationChannelOpen => false;
  @override
  Stream<bool> get applicationChannelEvents => _applicationChannelEvents.stream;
  @override
  Future<SdkResult<void>> sendConsent(RealtimeConsent consent) async =>
      _success;

  @override
  Future<SdkResult<void>> start() async {
    started++;
    return startResult;
  }

  @override
  Future<SdkResult<void>> stop() async {
    stopped++;
    return _success;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _UnusedEndpoint implements RealtimeMediaBackend {
  const _UnusedEndpoint();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _TestLogger implements AppLogger {
  @override
  AppLogger scope(String name) => this;

  @override
  void log(LogRecord record) {}
}
