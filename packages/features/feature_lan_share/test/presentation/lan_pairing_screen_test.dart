import 'package:flutter/services.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_sdk/network_sdk.dart';

import '../fakes/lan_pairing_test_harness.dart';

void main() {
  testWidgets('desktop Enter checks the PIN, pairs, then sends in chat', (
    tester,
  ) async {
    final harness = LanPairingTestHarness();
    addTearDown(harness.dispose);
    harness.viewModel.nextResult = const NetworkSuccess(
      LanPairingHandshakeProgress.paired,
    );
    await harness.pump(tester);
    final input = find.byType(TextField);
    await tester.enterText(input, '123');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(tester.widget<TextField>(input).decoration!.errorText, isNotEmpty);
    expect(harness.viewModel.authCalls, 0);

    await tester.enterText(input, '123456');
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(harness.viewModel.authCalls, 1);
    expect(find.byType(LanChatScreen), findsOneWidget);

    await tester.pumpAndSettle();
    final chatInput = find.descendant(
      of: find.byType(LanChatScreen),
      matching: find.byType(TextField),
    );
    await tester.enterText(chatInput, '  ');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(harness.viewModel.sent, isEmpty);
    await tester.enterText(chatInput, ' First');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    final controller = tester.widget<TextField>(chatInput).controller!;
    expect(controller.text, ' First\n');
    expect(harness.viewModel.sent, isEmpty);
    await tester.enterText(chatInput, '${controller.text}Second ');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(harness.viewModel.sent, [('peer-1', 'First\nSecond')]);
    expect(controller.text, isEmpty);

    harness.viewModel.sendResult = const NetworkFailure(
      NetworkError(
        code: NetworkErrorCode.authenticationFailed,
        message: 'Denied',
        operation: NetworkOperation.send,
      ),
    );
    await tester.enterText(chatInput, 'Blocked');
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'The peer does not support end-to-end encryption. The message was blocked.',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('one verified PIN stays on the pairing page', (tester) async {
    final harness = LanPairingTestHarness();
    addTearDown(harness.dispose);

    await harness.pump(tester);
    harness.transfer.emitDirection(
      const LanPairingDirectionNotice(
        peerId: 'peer-1',
        outboundVerified: false,
        inboundVerified: true,
      ),
    );
    await tester.pump();

    expect(find.byType(LanPairingScreen), findsOneWidget);
    expect(find.byType(LanChatScreen), findsNothing);
    expect(
      find.text(
        'The other device entered this PIN. Enter the PIN shown on that device.',
      ),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), '123456');
    await tester.ensureVisible(find.text('确认配对'));
    await tester.tap(find.text('确认配对'));
    await tester.pump();

    expect(harness.viewModel.authCalls, 1);
    expect(find.byType(LanChatScreen), findsNothing);
    expect(
      find.text(
        'Your entry is confirmed. Waiting for the other device to enter this PIN.',
      ),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('123456'), findsOneWidget);
  });

  testWidgets('chat opens after both PIN directions are verified', (
    tester,
  ) async {
    final harness = LanPairingTestHarness();
    addTearDown(harness.dispose);
    await harness.pump(tester);

    harness.viewModel.nextResult = const NetworkSuccess(
      LanPairingHandshakeProgress.paired,
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), '123456');
    final button = find.widgetWithText(ElevatedButton, '确认配对');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    // Predictive-back keeps the outgoing route mounted for 450ms.
    await tester.pump(const Duration(milliseconds: 500));

    expect(harness.viewModel.authCalls, 1);
    expect(find.byType(LanChatScreen), findsOneWidget);
    expect(find.byType(LanPairingScreen), findsNothing);
  });

  testWidgets('network timeout is not shown as an incorrect PIN', (
    tester,
  ) async {
    final harness = LanPairingTestHarness();
    harness.viewModel.nextResult = const NetworkFailure(
      NetworkError(
        code: NetworkErrorCode.timeout,
        message: 'LAN operation timed out.',
        operation: NetworkOperation.sendHandshake,
      ),
    );
    addTearDown(harness.dispose);
    await harness.pump(tester);

    await tester.enterText(find.byType(TextField), '123456');
    final button = find.widgetWithText(ElevatedButton, '确认配对');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();

    expect(
      find.text(
        'Pairing timed out. Check that both devices are on the same Wi-Fi.',
      ),
      findsOneWidget,
    );
    expect(find.text('Incorrect PIN code'), findsNothing);
  });

  testWidgets(
    'pairing uses the active invitation endpoint before discovery catches up',
    (tester) async {
      final harness = LanPairingTestHarness();
      harness.viewModel.exposePeerState = false;
      addTearDown(harness.dispose);

      await harness.pump(tester, initialPeer: pairingTestPeer);
      await tester.enterText(find.byType(TextField), '123456');
      final button = find.widgetWithText(ElevatedButton, '确认配对');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();

      expect(harness.viewModel.authCalls, 1);
      expect(find.byType(LanPairingScreen), findsOneWidget);
    },
  );

  testWidgets('handshake success opens chat for the waiting device', (
    tester,
  ) async {
    final harness = LanPairingTestHarness();
    addTearDown(harness.dispose);
    await harness.pump(tester);

    harness.transfer.emitHandshake(pairingTestPeer);
    await tester.pump();
    // Predictive-back keeps the outgoing route mounted for 450ms.
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(LanChatScreen), findsOneWidget);
    expect(find.byType(LanPairingScreen), findsNothing);
  });
}
