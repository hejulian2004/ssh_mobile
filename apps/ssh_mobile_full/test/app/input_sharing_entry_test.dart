// Exercises LAN trust, route ownership and tray callback lifetime.
import 'dart:async';

import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_lan_share/feature_lan_share.dart' as lan;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ssh_mobile/app/app_runtime.dart';
import 'package:ssh_mobile/app/input_sharing_entry.dart';
import 'package:ssh_mobile/services/app_settings.dart';

import 'support/app_runtime_test_support.dart';

/// Simulates a tray method call, including the absence of an installed handler.
Future<Object?> _trayCall(String method) async {
  const channel = dis.DesktopInputSharingChannel.channel;
  final reply = Completer<Object?>();
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method)),
        (data) {
          reply.complete(
            data == null ? null : channel.codec.decodeEnvelope(data),
          );
        },
      );
  return reply.future;
}

/// Checks desktop route visibility and cleanup with a local-only trust store.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('tray stops dispatching after the sharing entry closes', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final harness = await newRuntimeHarness(
      networkRuntime: FakeNetworkRuntime(),
      startPendingInitialization: false,
      disposeLogger: false,
    );
    addTearDown(harness.close);
    final runtime = await harness.createFuture;
    addTearDown(runtime.dispose);
    final entry = AppInputSharingEntry(runtime, GlobalKey<NavigatorState>());
    await entry.restore();
    expect(await _trayCall('trayToggleSharing'), isFalse);
    expect(await _trayCall('trayRetrySharing'), isFalse);
    await _trayCall('trayStopSharing');
    await runtime.appSettings.setInputSharingAutoConnect(false);
    await runtime.appSettings.setInputSharingRoute(InputSharingRoute.lanFirst);
    await entry.close();
    expect(await _trayCall('trayToggleSharing'), isNull);
    expect(await _trayCall('trayRetrySharing'), isNull);
    expect(await _trayCall('trayStopSharing'), isNull);
  });

  group('paired desktop', () {
    late AppRuntime runtime;
    setUp(() async {
      final harness = await newRuntimeHarness(
        networkRuntime: FakeNetworkRuntime(),
        startPendingInitialization: false,
        disposeLogger: false,
      );
      addTearDown(harness.close);
      runtime = await harness.createFuture;
      addTearDown(() async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          await runtime.dispose();
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
      final receiver = runtime.lanReceiverCoordinator;
      await receiver.peerTrustStore.save(
        lan.LanPeerTrustRecord(
          deviceId: 'paired',
          certificateFingerprint: 'ab' * 32,
          inboundAccessToken: 'inbound',
          outboundAccessToken: 'outbound',
          x25519PublicKey: Uint8List(32),
          networkIdentityPublicKey: Uint8List(32),
          origin: lan.PeerTrustOrigin.localPin,
          authorization: const lan.PeerRouteAuthorization(
            localDirect: true,
            relay: false,
          ),
          createdAt: DateTime.utc(2026),
        ),
      );
      final model = await receiver.ensureViewModel();
      await model.initialize();
    });
    testWidgets(
      'only trusted peers open a single route and warnings survive pop',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        // Resolve the desktop preference Future on the widget's own clock.
        SharedPreferences.setMockInitialValues({
          'desktop_input_sharing.has_grant': false,
        });
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          dis.DesktopInputSharingChannel.channel,
          (call) async => switch (call.method) {
            'displays' || 'missingPermissions' => [],
            'permitted' => false,
            _ => null,
          },
        );
        addTearDown(
          () => messenger.setMockMethodCallHandler(
            dis.DesktopInputSharingChannel.channel,
            null,
          ),
        );
        final key = GlobalKey<NavigatorState>();
        final entry = AppInputSharingEntry(runtime, key);
        try {
          await tester.pumpWidget(
            MaterialApp(navigatorKey: key, home: const Scaffold()),
          );
          expect(entry.canConfigureInputSharing('unknown'), isFalse);
          expect(entry.canConfigureInputSharing('paired'), isTrue);
          final route = entry.openInputSharing('paired', 'Desktop');
          await entry.openInputSharing('paired', 'Desktop');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.byType(CollaborationPage), findsOneWidget);
          key.currentState!.pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await route;
          expect(find.byType(CollaborationPage), findsNothing);
          final strings = AppStrings(runtime.appSettings.language);
          unawaited(
            showInputSharingFailure(
              key.currentContext!,
              strings,
              dis.InputSharingFailure.desktop,
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text(strings.inputSharingDesktopLost), findsOneWidget);
          await tester.pump(const Duration(seconds: 4));
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.byType(SnackBar), findsNothing);
          unawaited(
            showInputSharingFailure(
              key.currentContext!,
              strings,
              dis.InputSharingFailure.status,
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text(strings.inputSharingStatusLost), findsOneWidget);
          await tester.tap(find.byIcon(Icons.close));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text(strings.inputSharingStatusLost), findsNothing);
          unawaited(
            showInputSharingFailure(
              key.currentContext!,
              strings,
              dis.InputSharingFailure.connection,
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text(strings.inputSharingConnectionLost), findsOneWidget);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          // LAN subscriptions live on the runtime clock, while the route and
          // its settings reads run under the widget binding's fake clock.
          var closed = false;
          final closing = entry.close().then((_) {
            closed = true;
          });
          for (var i = 0; !closed && i < 20; i++) {
            await tester.runAsync(() => Future<void>.delayed(Duration.zero));
            await tester.pump();
          }
          debugDefaultTargetPlatformOverride = null;
          debugPrint = debugPrintSynchronously;
          expect(closed, isTrue);
          await closing;
          expect(runtime.lanReceiverCoordinator.onInputLayout, isNull);
        }
      },
    );
  });
}
